--- tests/unit/shortcuts/engine/text_actions/transform/test_text_continuation_receipts.lua

--- ==============================================================================
--- MODULE: Text Continuation Receipts
--- DESCRIPTION:
--- A delayed text action continues only for a classified destination that is
--- still the current one, and a receipt that once refused never revives.
--- ==============================================================================

local helpers = require("tests.helpers")

local TRACKER = "hotstrings.engine.expander.utils"

--- Runs the callback with a given destination tracker loaded, or none.
local function with_tracker(tracker, callback)
	local previous = package.loaded[TRACKER]
	package.loaded[TRACKER] = tracker
	local ok, detail = xpcall(function()
		callback(require("shortcuts.engine.actions.text_continuation"))
	end, debug.traceback)
	package.loaded[TRACKER] = previous
	if not ok then error(detail, 0) end
end

--- A tracker whose current destination and ownership the test edits.
local function tracker_of(destination)
	local world = { destination = destination, owns = true }
	world.tracker = {
		capture_text_destination = function()
			local current = world.destination
			if type(current) ~= "table" then return current end
			local receipt = {}
			for key, value in pairs(current) do receipt[key] = value end
			return receipt
		end,
		owns_text_destination = function()
			if world.on_owns then world.on_owns() end
			return world.owns
		end,
	}
	return world
end

local function destination(changes)
	local value = { pid = 1, window_id = 1, generation = 0, element = "field" }
	for key, change in pairs(changes or {}) do
		if change == "absent" then value[key] = nil else value[key] = change end
	end
	return value
end

helpers.describe("text continuation: destination capture", function()
	helpers.it("needs a loaded tracker with both probes", function()
		local whole = tracker_of(destination()).tracker
		local cases = {
			{ name = "no tracker" },
			{ name = "not a table", tracker = "loading" },
			{ name = "no capture", tracker = { owns_text_destination = whole.owns_text_destination } },
			{ name = "no ownership", tracker = { capture_text_destination = whole.capture_text_destination } },
		}
		for _, case in ipairs(cases) do
			with_tracker(case.tracker, function(continuation)
				helpers.assert_nil(continuation.capture_destination(), case.name)
			end)
		end
	end)

	helpers.it("gives no receipt for an unclassified destination", function()
		local unclassified = {
			false, "window",
			{ pid = "absent" }, { pid = "1" }, { pid = 1.5 }, { pid = 0 }, { pid = -1 },
			{ window_id = "absent" }, { window_id = "1" }, { window_id = 1.5 },
			{ window_id = 0 }, { window_id = -1 },
			{ generation = "absent" }, { generation = "0" }, { element = "absent" },
		}
		for index, case in ipairs(unclassified) do
			local world = tracker_of(type(case) == "table" and destination(case) or case)
			with_tracker(world.tracker, function(continuation)
				helpers.assert_nil(continuation.capture_destination(), "case " .. index)
			end)
		end
	end)

	helpers.it("revokes on any change of the captured destination", function()
		local changes = {
			{ pid = 2 }, { window_id = 2 }, { generation = 1 }, { element = "other" },
		}
		for index, change in ipairs(changes) do
			local world = tracker_of(destination())
			with_tracker(world.tracker, function(continuation)
				local receipt = continuation.capture_destination()
				helpers.assert_eq(receipt.cached(), true)
				helpers.assert_eq(receipt.current(), true)
				world.destination = destination(change)
				helpers.assert_eq(receipt.cached(), false, "change " .. index)
				helpers.assert_eq(receipt.current(), false, "change " .. index)
			end)
		end
		local world = tracker_of(destination())
		with_tracker(world.tracker, function(continuation)
			local receipt = continuation.capture_destination()
			world.destination = nil
			helpers.assert_eq(receipt.cached(), false)
		end)
	end)

	helpers.it("rechecks the destination around the ownership probe", function()
		local world = tracker_of(destination())
		with_tracker(world.tracker, function(continuation)
			local receipt = continuation.capture_destination()
			world.owns = 1
			helpers.assert_eq(receipt.current(), false, "only a true ownership counts")
			helpers.assert_eq(receipt.cached(), true)
			world.owns = true
			world.on_owns = function() world.destination = destination({ pid = 2 }) end
			helpers.assert_eq(receipt.current(), false, "a move during the probe refuses")
		end)
	end)
end)

helpers.describe("text continuation: latched admission", function()
	helpers.it("admits an unguarded action and offers no cached probe", function()
		with_tracker(nil, function(continuation)
			local current, cached = continuation.new(nil)
			helpers.assert_eq(current(), true)
			helpers.assert_eq(current(), true)
			helpers.assert_nil(cached)
			local guarded, guarded_cached = continuation.new(function() return true end)
			helpers.assert_eq(guarded(), true)
			helpers.assert_nil(guarded_cached)
		end)
	end)

	helpers.it("never revives after a refusal, a raise or a truthy non-boolean", function()
		for _, refusal in ipairs({ "false", "raise", "truthy" }) do
			with_tracker(nil, function(continuation)
				local answer, calls = true, 0
				local current = continuation.new(function()
					calls = calls + 1
					if answer == "raise" then error("guard exploded") end
					if answer == "truthy" then return "yes" end
					return answer == true
				end)
				helpers.assert_eq(current(), true)
				answer = refusal == "false" and false or refusal
				helpers.assert_eq(current(), false, refusal)
				answer = true
				helpers.assert_eq(current(), false, refusal .. " stays revoked")
				helpers.assert_eq(calls, 2, "a revoked guard is not asked again")
			end)
		end
	end)

	helpers.it("shares one latch between the full and cached publication probes", function()
		with_tracker(nil, function(continuation)
			local full, ram = true, true
			local current, cached = continuation.new({
				current = function() return full end,
				cached = function() return ram end,
			})
			helpers.assert_eq(current(), true)
			helpers.assert_eq(cached(), true)
			full = false
			helpers.assert_eq(cached(), true)
			ram, full = false, true
			helpers.assert_eq(current(), true)
			helpers.assert_eq(cached(), false)
			ram = true
			helpers.assert_eq(current(), false)
		end)
	end)

	helpers.it("rejects any other receipt shape", function()
		with_tracker(nil, function(continuation)
			local fn = function() return true end
			local cases = { 1, "guard", true, {}, { current = fn }, { cached = fn },
				{ current = fn, cached = true }, { current = true, cached = fn } }
			for index, case in ipairs(cases) do
				local ok, detail = pcall(continuation.new, case)
				helpers.assert_eq(ok, false, "case " .. index)
				helpers.assert_contains(detail,
					"text continuation requires a function, publication receipt or nil")
			end
		end)
	end)
end)

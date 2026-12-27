--- tests/unit/keyboard/engine/regeneration/test_layout_reentry.lua

--- ==============================================================================
--- MODULE: Layout Change Reentry Tests
--- DESCRIPTION:
--- Pins a layout change whose consequences come back before its own call ends: a
--- fence that settles at once wakes the event it was made for. The event must
--- still wait for the new key map, keep its one budget of retries, and leave each
--- of the requests it caught with the right answer, whichever is seen first.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local acknowledge = Fixture.acknowledge
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local layout_timers = Fixture.layout_timers
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

-- Seconds macOS needs to publish a new key map, in the activation fixture.
local KEY_MAP_DELAY_SEC = 0.5

--- Runs a call while `pairs` gives the caught requests in a chosen order: Lua
--- promises none, so both orders happen to users.
--- @param first function Caller whose request must come first.
--- @param body function Call to run.
local function with_first_request(first, body)
	local native_pairs = pairs
	_G.pairs = function(values)
		local requests = {}
		for key, value in native_pairs(values) do
			if type(key) ~= "table" or type(key.callbacks) ~= "table" then return native_pairs(values) end
			table.insert(requests, key.callbacks[1] == first and 1 or #requests + 1, { key, value })
		end
		local index = 0
		return function()
			index = index + 1
			if requests[index] then return requests[index][1], requests[index][2] end
		end
	end
	local ok, err = xpcall(body, debug.traceback)
	_G.pairs = native_pairs
	if not ok then error(err, 0) end
end





-- ===============================
-- ===============================
-- ======= 1/ Key Map Wait =======
-- ===============================
-- ===============================

helpers.describe("a layout change while a regeneration waits for READY", function()
	helpers.it("waits for the new key map before it builds again", function()
		for _, phase in ipairs({ "starting", "resuming" }) do
			with_remap(nil, function(remap, calls)
				local on_done, answers = recorder()
				remap.regenerate(on_done)
				if phase == "resuming" then calls.deliver_ready(calls.current_token) end
				helpers.assert_eq(calls.phase, phase)
				calls.change_layout("layout-b")
				helpers.assert_eq(#calls.stop_exact_tokens, 1, phase)
				for index, timer in ipairs(calls.hs_timers) do
					helpers.assert_eq(timer.delay, KEY_MAP_DELAY_SEC, phase .. ": timer " .. index)
				end
				helpers.assert_eq(#layout_timers(calls), 1, phase)
				helpers.assert_eq(#calls.builds, 1, phase .. ": nothing is built on the old key map")
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(calls.builds[2].layout, "layout-b", phase)
				acknowledge(calls)
				assert_answered(answers, true, "resumed", phase)
			end)
		end
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Requests Joined =======
-- ==================================
-- ==================================

helpers.describe("two regenerations caught while Ergopti's own runtime starts", function()
	--- Catches two requests that wait for the runtime's processes.
	--- @param retained integer Request the layout change sees first and keeps.
	--- @param body function Receives (calls, peers, answers).
	local function with_caught_requests(retained, body)
		with_remap(nil, function(remap, calls, ports)
			local peers, callers, answers = {}, {}, {}
			remap._owned.paths = { RUNTIME_OWNED = "shared" }
			remap._owned.owner = {
				admitted = function() return true end,
				ensure_peers = function(on_ready) peers[#peers + 1] = on_ready; return true end,
			}
			ports.generator.deploy_owned_config = function() return true, "ok" end
			for index = 1, 2 do
				callers[index], answers[index] = recorder()
				helpers.assert_eq(remap.regenerate(callers[index]), true)
			end
			with_first_request(callers[retained], function() calls.change_layout("layout-b") end)
			helpers.assert_eq(calls.log_count("debug", "Joined an equivalent public regeneration"), 1)
			body(calls, peers, answers)
		end)
	end

	helpers.it("drop the joined one and rebuild once for both", function()
		for retained = 1, 2 do
			with_caught_requests(retained, function(calls, peers, answers)
				local label = "request " .. retained .. " kept"
				peers[3 - retained](true)
				helpers.assert_true(calls.deliver_ready(calls.current_token), label)
				helpers.assert_eq(#calls.resume_tokens, 0, label .. ": the old layout's rules never run")
				helpers.assert_eq(calls.log_count("error",
					"layout changed before lease-input preparation: layout-regeneration-cancelled"), 1, label)
				helpers.assert_eq(calls.log_count("error",
					"lease activation failed: layout-regeneration-cancelled"), 1, label)
				peers[retained](true)
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(#calls.builds, 3, label .. ": one build serves both")
				helpers.assert_eq(calls.builds[3].layout, "layout-b", label)
				helpers.assert_eq(#answers[1] + #answers[2], 0, label)
				peers[3](true)
				acknowledge(calls)
				assert_answered(answers[1], true, "resumed", label)
				assert_answered(answers[2], true, "resumed", label)
			end)
		end
	end)
end)





-- ======================================
-- ======================================
-- ======= 3/ Budget And Identity =======
-- ======================================
-- ======================================

helpers.describe("the last retry of a layout change", function()
	helpers.it("ends the event although its own fence replayed it", function()
		with_remap(nil, function(remap, calls, ports)
			activate(remap, calls)
			local is_paused = ports.shortcuts.is_paused
			ports.shortcuts.is_paused = function() error("no pause state") end
			calls.change_layout("layout-b")
			for _ = 1, 3 do layout_timers(calls)[1]:fire() end
			helpers.assert_eq(calls.log_count("warn", "retry 3/3"), 1)
			ports.shortcuts.is_paused = is_paused
			calls.next_build_failure = "false"
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(calls.stop_reasons, { "layout_refresh_failed" })
			helpers.assert_eq(calls.log_count("error", "layout refresh exhausted after 3 retry attempt(s)"), 1)
			helpers.assert_eq(#layout_timers(calls), 0, "a spent budget leaves no timer behind")
		end)
	end)
end)

helpers.describe("the layout event an exhausted refusal names", function()
	--- Runs a scenario whose coordinator has just been woken by its Mac.
	--- @param body function Receives (remap, wake, calls).
	local function with_wake(body)
		with_remap(nil, function(_, calls)
			local caffeinate = package.loaded["hs.caffeinate.watcher"]
			local on_event = nil
			caffeinate.new = function(callback)
				on_event = callback
				return { start = function(self) return self end, stop = function() return true end }
			end
			package.loaded["keyboard.engine"] = nil
			local remap = require("keyboard.engine")
			helpers.assert_true(remap.init({ expand_path = function(path) return path end, read = function() end }))
			body(remap, function() on_event(caffeinate.systemDidWake) end, calls)
		end)
	end

	helpers.it("counts input sources and wakes one by one", function()
		for label, wakes in pairs({ ["an input source"] = false, ["a wake"] = true }) do
			with_wake(function(remap, wake, calls)
				for event = 1, 2 do
					calls.remaining_layout_timer_failures = 4
					if wakes then wake() else calls.change_layout("layout-b") end
					local on_done, answers = recorder()
					helpers.assert_eq(remap.regenerate(on_done), false, label)
					assert_answered(answers, false, "layout-refresh-exhausted", label)
					helpers.assert_eq(calls.log_count("error",
						"layout event " .. event .. " exhausted its settle barrier"), 1, label)
				end
			end)
		end
	end)
end)

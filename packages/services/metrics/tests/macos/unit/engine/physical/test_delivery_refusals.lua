--- tests/unit/metrics/engine/physical/test_delivery_refusals.lua

--- ==============================================================================
--- MODULE: Physical Delivery Refusals
--- DESCRIPTION:
--- A batch, envelope or port answer that is not exactly what was admitted credits
--- nothing and retires the receiver; an accepted one is counted exactly once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Delivery = require("metrics.engine.capture.physical_delivery")
local Frames = require("tests.support.layouts.physical_stream_frames")

local DEVICE = "18446744073709551614"

local function new(overrides)
	local seen = { presses = {}, releases = {} }
	local dependencies = {
		batch_limit = 4,
		admit = function() return "capture" end,
		keycode = Frames.keycode,
		context = function() return { allowed = true, app = "App", timestamp = "now" } end,
		emit = function(press) seen.presses[#seen.presses + 1] = press; return true end,
	}
	for key, value in pairs(overrides or {}) do dependencies[key] = value end
	return Delivery.new(dependencies), seen
end

local function started(overrides)
	local receiver, seen = new(overrides)
	Frames.start(receiver, Frames.new("epoch", "7"))
	return receiver, seen
end

local function row(sequence, usage, value)
	return { sequence = tostring(sequence), device = DEVICE, timestamp = tostring(100 + sequence),
		has_page = true, has_usage = true, page = 7, usage = usage, value = tostring(value or 1),
		has_cookie = true, cookie = usage }
end

local function batch(rows)
	return { version = 1, kind = "batch", incarnation = "epoch", lease = "7",
		coverage = "fixture_only", records = rows }
end

local function refused(receiver, frame, fragment)
	local ok, failure = pcall(receiver.deliver, frame)
	helpers.assert_eq(ok, false, "the batch must be refused: " .. fragment)
	helpers.assert_true(tostring(failure):find(fragment, 1, true) ~= nil, tostring(failure))
	helpers.assert_eq(receiver.active(), false)
	helpers.assert_eq(receiver.ready(), false)
end

helpers.describe("physical delivery refusals", function()
	helpers.it("accepts a batch of exactly the limit and refuses one more", function()
		local receiver, seen = started({ batch_limit = 2 })
		helpers.assert_eq(receiver.deliver(batch({ row(1, 41), row(2, 44) })), "2")
		helpers.assert_eq(#seen.presses, 2)
		refused(receiver, batch({ row(3, 41, 0), row(4, 44, 0), row(5, 41) }), "Invalid physical batch")
		helpers.assert_eq(#seen.presses, 2)
	end)

	helpers.it("acknowledges an empty batch with the last committed sequence", function()
		local receiver = started()
		helpers.assert_eq(receiver.deliver(batch({})), "0")
		receiver.deliver(batch({ row(1, 41) }))
		helpers.assert_eq(receiver.deliver(batch({})), "1")
		helpers.assert_eq(receiver.ready(), true)
	end)

	helpers.it("refuses any foreign envelope field before crediting", function()
		for field, value in pairs({ version = 2, kind = "lost", incarnation = "other",
			lease = "8", coverage = "complete" }) do
			local receiver, seen = started()
			local frame = batch({ row(1, 41) })
			frame[field] = value
			refused(receiver, frame, "ownership changed")
			helpers.assert_eq(#seen.presses, 0, field)
		end
	end)

	helpers.it("refuses a sparse or keyed record list", function()
		for _, key in ipairs({ "extra", 1.5, 0, 9 }) do
			local receiver, seen = started()
			local records = { row(1, 41) }
			records[key] = row(2, 44)
			refused(receiver, batch(records), "dense array")
			helpers.assert_eq(#seen.presses, 0, tostring(key))
		end
	end)
end)

helpers.describe("physical delivery record refusals", function()
	helpers.it("refuses a record with an unqualified identity or usage", function()
		local cases = {
			{ "device", "0", "decimal identifier" }, { "sequence", "0", "decimal identifier" },
			{ "timestamp", "01", "decimal identifier" }, { "has_page", 1, "Invalid physical usage" },
			{ "has_usage", 1, "Invalid physical usage" }, { "page", "7", "Invalid physical usage" },
			{ "usage", "41", "Invalid physical usage" }, { "page", 7.5, "Invalid physical usage" },
			{ "usage", 41.5, "Invalid physical usage" },
		}
		for _, case in ipairs(cases) do
			local receiver, seen = started()
			local bad = row(1, 41)
			bad[case[1]] = case[2]
			refused(receiver, batch({ bad }), case[3])
			helpers.assert_eq(#seen.presses, 0, case[1])
		end
	end)

	helpers.it("accepts keycode zero and refuses negative or fractional keycodes", function()
		local receiver, seen = started({ keycode = function() return 0 end })
		receiver.deliver(batch({ row(1, 41) }))
		helpers.assert_eq(seen.presses[1].keycode, 0)
		for _, code in ipairs({ -1, 1.5, "53" }) do
			local bad, credited = started({ keycode = function() return code end })
			refused(bad, batch({ row(1, 41) }), "Invalid physical keycode")
			helpers.assert_eq(#credited.presses, 0)
		end
		local empty = started({ keycode = function() return nil, "" end })
		refused(empty, batch({ row(1, 41) }), "has no reason")
	end)

	helpers.it("refuses a permitted press without a complete context", function()
		for _, context in ipairs({
			{ allowed = true, timestamp = "now" }, { allowed = true, app = "", timestamp = "now" },
			{ allowed = true, app = "App" }, { allowed = true, app = "App", timestamp = "" },
			{ allowed = true, app = 4, timestamp = "now" },
		}) do
			local receiver, seen = started({ context = function() return context end })
			refused(receiver, batch({ row(1, 41) }), "context is incomplete")
			helpers.assert_eq(#seen.presses, 0)
		end
		for _, context in ipairs({ { app = "App" }, { allowed = 1 }, "allowed" }) do
			local receiver = started({ context = function() return context end })
			refused(receiver, batch({ row(1, 41) }), "context is unavailable")
		end
	end)

	helpers.it("adds each uncounted press of the same identity and orders the report", function()
		local receiver = started({ keycode = function(_, usage) return nil, usage == 53 and "b" or "a" end })
		receiver.deliver(batch({ row(1, 53), row(2, 53, 0), row(3, 53), row(4, 41) }))
		receiver.deliver(batch({ row(5, 53, 0), row(6, 53) }))
		helpers.assert_eq(receiver.uncounted(), {
			{ page = 7, usage = 41, keyboard_type = "ansi", reason = "a", count = 1 },
			{ page = 7, usage = 53, keyboard_type = "ansi", reason = "b", count = 3 },
		})
	end)
end)

helpers.describe("physical delivery opening, baseline and ports", function()
	helpers.it("admits only one well-formed opening", function()
		local cases = { kind = "batch", incarnation = "", coverage = false, lease = "0" }
		for field, value in pairs(cases) do
			local receiver = new()
			local frame = Frames.new("epoch", "7").opened
			frame[field] = value
			helpers.assert_eq(pcall(receiver.open, frame), false, field)
			helpers.assert_eq(receiver.active(), false, field)
		end
		local numeric = new()
		local frame = Frames.new("epoch", "7").opened
		frame.incarnation = 5
		helpers.assert_eq(pcall(numeric.open, frame), false)
		local versioned = new()
		frame = Frames.new("epoch", "7").opened
		frame.version = 2
		local versions_ok, refusal = pcall(versioned.open, frame)
		helpers.assert_eq({ versions_ok, refusal.code }, { false, "unsupported_opening_version" })
		local receiver = new({ admit = function() return "" end })
		helpers.assert_eq(pcall(receiver.open, Frames.new("epoch", "7").opened), false)
		receiver = started()
		helpers.assert_eq(pcall(receiver.open, Frames.new("epoch", "7").opened), false)
		helpers.assert_eq(receiver.active(), true, "a second opening leaves the owner intact")
	end)

	helpers.it("refuses a baseline page from another capture", function()
		for field, value in pairs({ version = 2, incarnation = "other", lease = "8", coverage = "complete" }) do
			local receiver = new()
			local frames = Frames.new("epoch", "7")
			receiver.open(frames.opened)
			frames.page[field] = value
			helpers.assert_eq(pcall(receiver.baseline, frames.page), false, field)
			helpers.assert_eq(receiver.active(), false, field)
		end
	end)

	helpers.it("needs exact acceptance from the baseline observer", function()
		for _, answer in ipairs({ false, "yes", 1 }) do
			local receiver = new({ baseline_ready = function() return answer end })
			local frames = Frames.new("epoch", "7")
			receiver.open(frames.opened)
			receiver.baseline(frames.page)
			helpers.assert_eq(receiver.ready(), false)
			helpers.assert_eq(pcall(receiver.baseline, frames.ready), false)
			helpers.assert_eq(receiver.ready(), false)
		end
		local receiver, observed = nil, {}
		receiver = new({ baseline_ready = function()
			observed.ready, observed.active = receiver.ready(), receiver.active()
			return true
		end })
		Frames.start(receiver, Frames.new("epoch", "7"))
		helpers.assert_eq(observed, { ready = true, active = true })
	end)

	helpers.it("validates its construction limits and ports", function()
		for _, limit in ipairs({ 0, 1.5, "4" }) do
			helpers.assert_eq(pcall(new, { batch_limit = limit }), false, tostring(limit))
		end
		local smallest = started({ batch_limit = 1 })
		helpers.assert_eq(smallest.deliver(batch({ row(1, 41) })), "1")
		for _, name in ipairs({ "admit", "context", "keycode", "emit" }) do
			helpers.assert_eq(pcall(new, { [name] = false }), false, name)
		end
		helpers.assert_eq(pcall(new, { baseline_ready = true }), false)
		for _, name in ipairs({ "convert", "context", "emit" }) do
			local ports = { convert = print, context = print, emit = print }
			ports[name] = nil
			helpers.assert_eq(pcall(new, { holds = ports }), false, name)
		end
	end)
end)

helpers.describe("physical delivery hold clock", function()
	local function held(convert, context)
		local releases = {}
		local receiver, seen = started({ holds = {
			convert = convert,
			context = context or function() return { allowed = true } end,
			emit = function(release) releases[#releases + 1] = release; return true end,
		} })
		return receiver, seen, releases
	end

	helpers.it("records a zero-length hold at clock zero", function()
		local receiver, _, releases = held(function() return 0 end)
		receiver.deliver(batch({ row(1, 41), row(2, 41, 0) }))
		helpers.assert_eq(releases[1].hold_ms, 0)
	end)

	helpers.it("refuses a non-integer, negative or backwards hold clock", function()
		for _, value in ipairs({ -1, 1.0, "1" }) do
			local receiver, seen = held(function() return value end)
			refused(receiver, batch({ row(1, 41) }), "hold clock")
			helpers.assert_eq(#seen.presses, 0)
		end
		local ticks = { 2000000, 1000000 }
		local receiver, _, releases = held(function() return table.remove(ticks, 1) end)
		refused(receiver, batch({ row(1, 41), row(2, 41, 0) }), "hold clock")
		helpers.assert_eq(releases, {})
		ticks = { 5, 5.5 }
		receiver, _, releases = held(function() return table.remove(ticks, 1) end)
		refused(receiver, batch({ row(1, 41), row(2, 41, 0) }), "hold clock")
		helpers.assert_eq(releases, {})
	end)

	helpers.it("refuses an interval without a boolean permission", function()
		local receiver, _, releases = held(function() return 1 end, function() return {} end)
		refused(receiver, batch({ row(1, 41), row(2, 41, 0) }), "interval is unavailable")
		helpers.assert_eq(releases, {})
	end)
end)

helpers.describe("the presses that could not be attributed", function()
	helpers.it("are listed by reason for one key, however many reasons it had", function()
		for count = 1, 12 do
			local asked, reasons = 0, {}
			local receiver = started({ keycode = function()
				asked = asked + 1
				-- The order of arrival mixes the reasons
				return nil, string.format("reason %02d", asked * 5 % 13)
			end })
			for index = 1, count do
				receiver.deliver(batch({ row(2 * index - 1, 53), row(2 * index, 53, 0) }))
				reasons[index] = string.format("reason %02d", index * 5 % 13)
			end
			table.sort(reasons)
			local listed = {}
			for index, tally in ipairs(receiver.uncounted()) do listed[index] = tally.reason end
			helpers.assert_eq(listed, reasons, count .. " reasons")
		end
	end)
end)

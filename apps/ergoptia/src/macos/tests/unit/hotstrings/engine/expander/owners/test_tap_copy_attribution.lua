--- tests/unit/hotstrings/engine/expander/owners/test_tap_copy_attribution.lua

--- ==============================================================================
--- MODULE: Tap-hold copy attribution
--- DESCRIPTION:
--- Which release a Cmd+C answers, which taps are reported as having sent no
--- copy, what the session statistics keep, and what stopping forgets.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapCopy = require("hotstrings.engine.expander.tap_copy")

local LEFT_SHIFT, LEFT_CONTROL, LEFT_OPTION, COMMAND, CAPS = 56, 59, 58, 55, 57
local FLAGS = { [56] = "shift", [60] = "shift", [59] = "ctrl", [58] = "alt", [61] = "alt", [55] = "cmd", [54] = "cmd" }
local C_KEY = { flags = { cmd = true }, chars = "c" }

--- Scripted ports: stamps are milliseconds, deferred work runs on `w.run()`.
local function ports(w)
	return {
		change_count = function() return 41 end,
		duration_ms = function(earlier, later)
			if type(earlier) ~= "number" or type(later) ~= "number" then return nil end
			return later - earlier
		end,
		defer = function(_, fn) w.deferred[#w.deferred + 1] = fn return true end,
		event_flags = function(event) return event.flags end,
		event_chars = function(event) return event.chars end,
		key_config = function() return w.tap, w.threshold end,
		tap_wait_ms = function() return w.wait end,
		log = function(level, fmt, ...) w.lines[#w.lines + 1] = level .. " " .. fmt:format(...) end,
		checker = {
			start = function(_, baseline, key_id, current)
				w.checks[#w.checks + 1] = { baseline = baseline, key_id = key_id, current = current }
			end,
			stop = function() w.stopped = w.stopped + 1 end,
		},
	}
end

local function world(changes)
	local w = { deferred = {}, lines = {}, checks = {}, stopped = 0, tap = "copy", threshold = 200, wait = 0 }
	local set = ports(w)
	for name, port in pairs(changes or {}) do set[name] = port end
	w.watch = TapCopy.new(set)
	function w.run()
		while #w.deferred > 0 do table.remove(w.deferred, 1)() end
	end
	function w.down(code, at) w.watch:modifier_edge(code, { [FLAGS[code]] = true }, at) end
	function w.up(code, at) w.watch:modifier_edge(code, {}, at) end
	--- One clean press and release, its deferred wait read at once.
	function w.tap_key(code, at, held)
		w.down(code, at)
		w.up(code, at + (held or 50))
		w.run()
	end
	function w.copy(at, event) w.watch:key_down(event or C_KEY, at, 2) end
	function w.logged(fragment)
		local count = 0
		for _, line in ipairs(w.lines) do
			if line:find(fragment, 1, true) then count = count + 1 end
		end
		return count
	end
	return w
end

helpers.describe("tap copy: the ports are required", function()
	helpers.it("refuses a missing port or checker", function()
		helpers.assert_throws(function() TapCopy.new(nil) end)
		for _, name in ipairs({ "change_count", "duration_ms", "defer", "event_flags", "event_chars",
			"key_config", "tap_wait_ms", "log" }) do
			helpers.assert_throws(function() world({ [name] = false }) end, name)
		end
		for _, checker in ipairs({ false, {}, { start = 1 } }) do
			helpers.assert_throws(function() world({ checker = checker }) end)
		end
		helpers.assert_throws(function() world({ checker = { stop = print } }) end)
	end)
end)

helpers.describe("tap copy: which release a Cmd+C answers", function()
	for code, id in pairs({ [56] = "left_shift", [60] = "right_shift", [59] = "left_control",
		[58] = "left_option", [61] = "right_option", [55] = "left_command", [54] = "right_command" }) do
		helpers.it("watches the copy of " .. id, function()
			local w = world()
			w.tap_key(code, 1000)
			w.copy(1060)
			w.run()
			helpers.assert_eq(w.checks[1].key_id, id)
			helpers.assert_eq(w.checks[1].baseline, 41)
			helpers.assert_eq(w.logged("debug Tap-hold copy: " .. id .. " held 50 ms (threshold 200 ms); Cmd+C 10 ms after"), 1)
			helpers.assert_eq(w.logged("late; changeCount 41."), 1)
			helpers.assert_eq(w.watch:statistics().sent, 1)
			helpers.assert_eq(w.watch:statistics().held_ms[1], 50)
		end)
	end

	helpers.it("accepts a Cmd+C up to the attribution window plus the key's dance wait", function()
		for _, case in ipairs({ { wait = 0, at = 150, sent = 1 }, { wait = 0, at = 151, sent = 0 },
			{ wait = 30, at = 180, sent = 1 }, { wait = 30, at = 181, sent = 0 }, { wait = 0, at = 50, sent = 1 },
			{ wait = 0, at = 49, sent = 0 }, { wait = 0, at = false, sent = 0 } }) do
			local w = world()
			w.wait = case.wait
			w.tap_key(LEFT_SHIFT, 0)
			w.copy(case.at or nil)
			w.run()
			helpers.assert_eq(w.watch:statistics().sent, case.sent, tostring(case.at))
			helpers.assert_eq(w.logged("the Cmd+C timing did not match the tap"), 1 - case.sent)
		end
	end)

	helpers.it("takes nothing but a bare Cmd+C for the copy", function()
		for _, event in ipairs({ { flags = { cmd = true }, chars = "v" }, { flags = {}, chars = "c" },
			{ flags = { cmd = true, ctrl = true }, chars = "c" }, { flags = { cmd = true, alt = true }, chars = "c" },
			{ flags = { cmd = true, shift = true }, chars = "c" }, { chars = "c" } }) do
			local w = world()
			w.tap_key(LEFT_OPTION, 0)
			w.copy(60, event)
			w.run()
			helpers.assert_eq(w.logged("the next key was not Cmd+C"), 1)
			helpers.assert_eq(#w.checks, 0)
		end
	end)

	helpers.it("a key held while typing is not a tap", function()
		local w = world()
		w.down(LEFT_SHIFT, 0)
		helpers.assert_eq(w.watch:watching(), true)
		w.copy(10, { flags = {}, chars = "a" })
		w.up(LEFT_SHIFT, 20)
		helpers.assert_eq(w.watch:watching(), false)
		w.copy(30)
		w.run()
		helpers.assert_eq(#w.checks, 0)
		helpers.assert_eq(#w.lines, 0)
	end)

	helpers.it("a chord of modifiers is not a tap, whichever is released first", function()
		for _, order in ipairs({ { LEFT_SHIFT, LEFT_OPTION }, { LEFT_OPTION, LEFT_SHIFT } }) do
			local w = world()
			w.down(LEFT_SHIFT, 0)
			w.down(LEFT_OPTION, 1)
			w.up(order[1], 2)
			w.up(order[2], 3)
			helpers.assert_eq(w.watch:watching(), false)
		end
	end)

	helpers.it("a click or Caps Lock during the press cancels the watch", function()
		for _, spoil in ipairs({ function(w) w.watch:activity() end,
			function(w) w.watch:modifier_edge(CAPS, {}, 1) end }) do
			local w = world()
			w.down(LEFT_SHIFT, 0)
			spoil(w)
			w.up(LEFT_SHIFT, 2)
			helpers.assert_eq(w.watch:watching(), false)
		end
	end)
end)

helpers.describe("tap copy: taps that sent no copy", function()
	for _, spoil in ipairs({ { "a click came first", function(w) w.watch:activity() end },
		{ "another modifier came first", function(w) w.watch:modifier_edge(CAPS, {}, 60) end },
		{ "another modifier came first", function(w) w.down(LEFT_OPTION, 60) end } }) do
		helpers.it("reports the release when " .. spoil[1], function()
			local w = world()
			w.tap_key(LEFT_SHIFT, 0)
			spoil[2](w)
			helpers.assert_eq(w.logged("Cmd+C"), 0, "nothing is logged inside the tap")
			w.run()
			helpers.assert_eq(w.logged("info Tap-hold copy: left_shift held 50 ms (threshold 200 ms) sent no Cmd+C "
				.. "(within the threshold, so Karabiner cancelled the tap or its Cmd+C was lost; " .. spoil[1] .. ")."), 1)
			local stats = w.watch:statistics()
			helpers.assert_eq(stats.missing_within, 1)
			helpers.assert_eq(stats.missing_past, 0)
			helpers.assert_eq(stats.missing_held_ms[1], 50)
			helpers.assert_eq(stats.sent, 0)
		end)
	end

	helpers.it("counts a press longer than the threshold as a hold", function()
		for _, case in ipairs({ { held = 200, past = 0 }, { held = 201, past = 1 } }) do
			local w = world()
			w.tap_key(LEFT_SHIFT, 0, case.held)
			w.watch:activity()
			w.run()
			helpers.assert_eq(w.watch:statistics().missing_past, case.past)
			helpers.assert_eq(w.watch:statistics().missing_within, 1 - case.past)
			helpers.assert_eq(w.logged("held past the threshold, so Karabiner took it as a hold"), case.past)
		end
	end)

	helpers.it("logs unknown durations as such, rounded ones as whole numbers", function()
		local w = world()
		w.threshold = nil
		w.down(LEFT_SHIFT, nil)
		w.up(LEFT_SHIFT, 10)
		w.watch:activity()
		w.run()
		helpers.assert_eq(w.logged("held ? ms (threshold ? ms)"), 1)
		helpers.assert_eq(#w.watch:statistics().missing_held_ms, 0)
		w.tap_key(LEFT_SHIFT, 100, 12.5)
		w.watch:activity()
		w.run()
		helpers.assert_eq(w.logged("held 13 ms"), 1)
		helpers.assert_eq(w.watch:statistics().missing_held_ms[1], 13)
	end)

	helpers.it("says nothing for a key whose tap does something else", function()
		local w = world()
		w.tap = "paste"
		w.tap_key(LEFT_SHIFT, 0)
		w.watch:activity()
		w.tap_key(LEFT_SHIFT, 500)
		w.copy(560)
		w.run()
		helpers.assert_eq(#w.lines, 0)
		helpers.assert_eq(#w.checks, 0)
		helpers.assert_eq(w.watch:statistics().sent, 0)
	end)
end)

helpers.describe("tap copy: Karabiner's own Command and tap dances", function()
	helpers.it("ignores the Command pressed for the copy", function()
		local w = world()
		w.tap_key(LEFT_SHIFT, 0)
		w.down(COMMAND, 51)
		w.copy(52)
		w.run()
		helpers.assert_eq(#w.checks, 1)
		helpers.assert_eq(w.logged("sent no Cmd+C"), 0)
	end)

	helpers.it("only Command is taken for the copy's own modifier", function()
		local w = world()
		w.tap_key(LEFT_SHIFT, 0)
		w.down(LEFT_OPTION, 60)
		w.run()
		helpers.assert_eq(w.logged("another modifier came first"), 1)
	end)

	helpers.it("waits for the next tap of a dance on the same key only", function()
		local w = world()
		w.wait = 300
		w.tap_key(LEFT_SHIFT, 0)
		w.down(LEFT_SHIFT, 100)
		w.run()
		helpers.assert_eq(w.logged("sent no Cmd+C"), 0)
		w = world()
		w.wait = 300
		w.tap_key(LEFT_SHIFT, 0)
		w.down(LEFT_CONTROL, 100)
		w.run()
		helpers.assert_eq(w.logged("another modifier came first"), 1)
		w = world()
		w.tap_key(LEFT_SHIFT, 0)
		w.down(LEFT_SHIFT, 100)
		w.run()
		helpers.assert_eq(w.logged("another modifier came first"), 1)
	end)

	helpers.it("the second tap of a dance after its copy is not watched", function()
		for _, case in ipairs({ { code = LEFT_SHIFT, at = 60, watched = false },
			{ code = LEFT_SHIFT, at = 350, watched = false }, { code = LEFT_SHIFT, at = 351, watched = true },
			{ code = LEFT_SHIFT, at = 49, watched = true }, { code = LEFT_SHIFT, at = 50, watched = false },
			{ code = LEFT_SHIFT, at = false, watched = true }, { code = LEFT_OPTION, at = 60, watched = true } }) do
			local w = world()
			w.wait = 300
			w.tap_key(LEFT_SHIFT, 0)
			w.copy(55)
			w.run()
			w.down(case.code, case.at or nil)
			w.up(case.code, 400)
			helpers.assert_eq(w.watch:watching(), case.watched, tostring(case.at))
		end
	end)
end)

helpers.describe("tap copy: retry permission and stop", function()
	local function copied(destination_current)
		local w = world({ capture_destination = function() return "field" end,
			destination_current = destination_current or function(target) return target == "field" end })
		w.tap_key(LEFT_SHIFT, 0)
		w.down(COMMAND, 51)
		w.copy(52)
		w.run()
		return w
	end

	helpers.it("allows a retry while the destination and context are unchanged", function()
		local w = copied()
		helpers.assert_eq(w.checks[1].current(), true)
		w.up(COMMAND, 53)
		helpers.assert_eq(w.checks[1].current(), true)
		helpers.assert_eq(w.watch:watching(), true)
	end)

	for label, change in pairs({
		["a click"] = function(w) w.watch:activity() end,
		["typing"] = function(w) w.copy(70, { flags = {}, chars = "a" }) end,
		["another modifier"] = function(w) w.down(LEFT_OPTION, 70) end,
		["Caps Lock"] = function(w) w.watch:modifier_edge(CAPS, {}, 70) end,
		["a second Command"] = function(w) w.up(COMMAND, 60) w.down(COMMAND, 70) end,
		["another modifier's release"] = function(w) w.up(LEFT_SHIFT, 70) end,
	}) do
		helpers.it("withdraws the retry after " .. label, function()
			local w = copied()
			change(w)
			helpers.assert_eq(w.checks[1].current(), false)
		end)
	end

	helpers.it("refuses a retry without a destination or when it moved", function()
		for _, destination in ipairs({ function() return false end, function() return "yes" end }) do
			helpers.assert_eq(copied(destination).checks[1].current(), false)
		end
		local w = world()
		w.tap_key(LEFT_SHIFT, 0)
		w.copy(60)
		w.run()
		helpers.assert_eq(w.checks[1].current(), false)
		w = world({ capture_destination = function() error("no field") end,
			destination_current = function() return true end })
		w.tap_key(LEFT_SHIFT, 0)
		w.copy(60)
		w.run()
		helpers.assert_eq(w.checks[1].current(), false)
	end)

	helpers.it("stopping drops the pending work and stops the checker", function()
		local w = world()
		w.tap_key(LEFT_SHIFT, 0)
		w.copy(60)
		w.watch:stop()
		helpers.assert_eq(w.watch:watching(), false)
		helpers.assert_eq(w.stopped, 1)
		w.run()
		helpers.assert_eq(#w.checks, 0)
		w.tap_key(LEFT_SHIFT, 100)
		w.watch:activity()
		w.watch:stop()
		w.run()
		helpers.assert_eq(#w.lines, 0)
		helpers.assert_eq(w.watch:statistics().sent, 0)
		helpers.assert_eq(w.watch:statistics().missing_within, 0)
	end)
end)

helpers.describe("tap copy: session statistics", function()
	helpers.it("keeps the latest twenty durations and counts every outcome, detached", function()
		local w = world()
		for index = 1, 22 do
			w.tap_key(LEFT_SHIFT, index * 1000, index)
			w.watch:activity()
			w.run()
		end
		w.watch:note_outcome("kept")
		w.watch:note_outcome("kept")
		w.watch:note_outcome("lost")
		local stats = w.watch:statistics()
		helpers.assert_eq(#stats.missing_held_ms, 20)
		helpers.assert_eq(stats.missing_held_ms[1], 3)
		helpers.assert_eq(stats.missing_held_ms[20], 22)
		helpers.assert_eq(stats.outcomes.kept, 2)
		helpers.assert_eq(stats.outcomes.lost, 1)
		stats.outcomes.kept, stats.missing_held_ms[1] = 9, 9
		helpers.assert_eq(w.watch:statistics().outcomes.kept, 2)
		helpers.assert_eq(w.watch:statistics().missing_held_ms[1], 3)
	end)
end)

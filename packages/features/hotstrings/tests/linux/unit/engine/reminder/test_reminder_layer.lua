--- tests/unit/hotstrings/engine/reminder/test_reminder_layer.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder Layer (shared)
--- DESCRIPTION:
--- When the reminder builds its index, what it answers in each mode, how long a
--- reminded trigger stays silent, and the line it shows, driven through fake
--- ports with a clock and a queue of later turns.
--- ==============================================================================

local helpers = require("tests.helpers")
local Reminder = require("hotstrings.engine.matcher.reminder")

local LIMITS = { min_saved_chars = 2, max_closing_marks = 2, notice_max_chars = 5, pause_ms = 1000 }

local function world(fields)
	local w = { now = 0, later = {}, generation = 1, builds = 0 }
	w.ports = {
		entries = function()
			w.builds = w.builds + 1
			return { { trigger = "ct", output = "c'était", mode = "fold", priority = 0, seq = 1 } }
		end,
		generation = function() return w.generation end,
		now_ms = function() return w.now end,
		defer = function(fn) w.later[#w.later + 1] = fn end,
		limits = LIMITS,
	}
	for key, value in pairs(fields or {}) do w.ports[key] = value end
	w.layer = Reminder.new(w.ports)
	function w.turn()
		local queued = w.later
		w.later = {}
		for _, fn in ipairs(queued) do fn() end
	end
	return w
end

local function ask(w, can_erase, buffer)
	buffer = buffer or "c'était "
	return w.layer.ask({ buffer = buffer, hand_typed = 8, start_is_boundary = true,
		can_erase = function() return can_erase end })
end

local function ready(mode)
	local w = world()
	w.layer.set_mode(mode)
	w.turn()
	return w
end

helpers.describe("shared.reminder: when the index exists", function()
	helpers.it("does nothing and builds nothing while off", function()
		local w = world()
		helpers.assert_eq(w.layer.wants(" "), false)
		helpers.assert_nil(ask(w, true))
		w.layer.set_mode("off")
		helpers.assert_eq(#w.later, 0)
		helpers.assert_eq(w.builds, 0)
	end)

	helpers.it("builds on a later turn, once per catalogue", function()
		local w = world()
		w.layer.set_mode("reminder")
		helpers.assert_eq(w.builds, 0)
		helpers.assert_eq(w.layer.wants(" "), false)
		w.turn()
		helpers.assert_eq(w.builds, 1)
		helpers.assert_eq(w.layer.wants(" "), true)
		helpers.assert_eq(w.layer.wants("a"), false)
		w.layer.set_mode("strict")
		helpers.assert_eq(#w.later, 0)
		w.generation = 2
		helpers.assert_eq(w.layer.wants(" "), false)
		helpers.assert_eq(w.layer.wants(" "), false)
		helpers.assert_eq(#w.later, 1)
		w.turn()
		helpers.assert_eq(w.builds, 2)
		helpers.assert_eq(w.layer.wants(" "), true)
	end)

	helpers.it("drops a pending build when turned off, and rebuilds when turned on again", function()
		local w = world()
		w.layer.set_mode("reminder")
		w.layer.set_mode("off")
		w.turn()
		helpers.assert_eq(w.builds, 0)
		w.layer.set_mode("reminder")
		w.turn()
		w.layer.set_mode("off")
		helpers.assert_nil(ask(w, true))
		w.layer.set_mode("reminder")
		helpers.assert_eq(#w.later, 1)
	end)

	helpers.it("stays silent when the index cannot be built", function()
		local w = world({ entries = function() error("broken catalogue") end })
		w.layer.set_mode("reminder")
		w.turn()
		helpers.assert_eq(w.layer.wants(" "), false)
		helpers.assert_nil(ask(w, true))
	end)

	helpers.it("refuses missing ports and an unknown mode", function()
		for _, name in ipairs({ "entries", "generation", "now_ms", "defer" }) do
			local ok, failure = pcall(world, { [name] = false })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), name)
		end
		local ok, failure = pcall(world, { limits = false })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(failure), "limits")
		helpers.assert_eq(Reminder.is_mode("strict"), true)
		helpers.assert_eq(Reminder.is_mode("loud"), false)
		local set, why = pcall(world().layer.set_mode, "loud")
		helpers.assert_eq(set, false)
		helpers.assert_contains(tostring(why), "loud")
	end)
end)

helpers.describe("shared.reminder: what it answers and how often", function()
	helpers.it("reminds, then stays silent for the pause of that trigger", function()
		local w = ready("reminder")
		local found = ask(w, true)
		helpers.assert_eq(found.action, Reminder.ACTION.REMIND)
		helpers.assert_eq(found.trigger, "ct")
		w.now = 999
		helpers.assert_nil(ask(w, true))
		w.now = 1000
		helpers.assert_eq(ask(w, true).action, "remind")
		helpers.assert_nil(ask(w, true, "nothing "))
	end)

	helpers.it("erases in strict mode only where the driver says it can", function()
		local w = ready("strict")
		helpers.assert_eq(ask(w, true).action, Reminder.ACTION.ERASE)
		helpers.assert_eq(ask(w, true).action, "erase")
		helpers.assert_eq(ask(w, "yes").action, "remind")
		helpers.assert_nil(ask(w, true))
	end)

	helpers.it("only reminds after a word ended by Enter", function()
		local w = ready("strict")
		helpers.assert_eq(ask(w, true, "c'était\n").action, "remind")
	end)

	helpers.it("keeps a trigger silent after its erase was undone", function()
		local w = ready("strict")
		local found = ask(w, true)
		w.now = 10
		w.layer.declined(found)
		w.now = 1009
		helpers.assert_nil(ask(w, true))
		w.now = 1010
		helpers.assert_eq(ask(w, true).action, "erase")
	end)

	helpers.it("names the trigger and the text in the notice, cut when long", function()
		local function translate(key) return key .. ": {1} -> {2}" end
		helpers.assert_eq(Reminder.notice({ typed = "abcde", trigger = "a", action = "remind" }, translate, 5),
			"hotstring_reminder.notice: abcde -> a")
		helpers.assert_eq(Reminder.notice({ typed = "éééééé", trigger = "é", action = "erase" }, translate, 5),
			"hotstring_reminder.notice_erased: ééééé… -> é")
	end)

	helpers.it("reads its limits from the timing registry", function()
		local limits = Reminder.limits({
			count = function(section, key) return section .. "." .. key end,
			ms = function(section, key) return "ms " .. section .. "." .. key end,
		})
		helpers.assert_eq(limits.min_saved_chars, "hotstrings.reminder_min_saved_chars")
		helpers.assert_eq(limits.max_closing_marks, "hotstrings.reminder_max_closing_marks")
		helpers.assert_eq(limits.notice_max_chars, "hotstrings.reminder_notice_max_chars")
		helpers.assert_eq(limits.pause_ms, "ms hotstrings.reminder_trigger_pause_ms")
	end)
end)

helpers.describe("shared.reminder: what it says when something is wrong", function()
	local Drive = require("tests.support.hotstrings.matcher_drive")

	local function said(lines, level, needle)
		for _, line in ipairs(lines) do
			if line.level == level and line.text:find(needle, 1, true) then return true end
		end
		return false
	end

	helpers.it("logs why the index was not built, and when it was", function()
		local broken = world({ entries = function() error("broken catalogue") end })
		local lines = Drive.logged(function()
			broken.layer.set_mode("reminder")
			broken.turn()
		end)
		helpers.assert_true(said(lines, "error", "broken catalogue"))
		lines = Drive.logged(function() ready("reminder") end)
		helpers.assert_true(said(lines, "info", "1 hotstring(s)"))
	end)

	helpers.it("names an unknown mode at the line that set it", function()
		local ok, failure = pcall(function() world().layer.set_mode("loud") end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(failure), "unknown reminder mode: loud")
		helpers.assert_contains(tostring(failure), "test_reminder_layer.lua")
	end)
end)

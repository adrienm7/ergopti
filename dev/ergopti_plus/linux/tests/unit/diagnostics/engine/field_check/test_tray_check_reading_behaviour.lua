--- tests/unit/diagnostics/engine/field_check/test_tray_check_reading_behaviour.lua

--- ==============================================================================
--- MODULE: Tray Check Read-Only Steps Behaviour (Linux)
--- DESCRIPTION:
--- Each code of each step that only reads the menu, and the settle retries and
--- their bounds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Panel = require("tests.support.diagnostics.tray_check_panel")

local make_world = Panel.make_world
local row = Panel.row
local run = Panel.run
local steps_of = Panel.steps_of
local count = Panel.count

helpers.describe("tray check read-only steps behaviour", function()
	helpers.it("counts the problem rows against what the daemon holds", function()
		local function dotted(rows) table.insert(rows, 1, row("! one")); table.insert(rows, 1, row("! two")) end
		helpers.assert_eq(steps_of({ tweak = dotted, expect = { problem_count = 2 } }).problem_rows, { "pass", "2" })
		helpers.assert_eq(steps_of({ tweak = dotted, expect = { problem_count = 1 } }).problem_rows,
			{ "fail", "shown:2+held:1" })
		helpers.assert_eq(steps_of({ tweak = dotted, expect = { problem_dot = "" } }).problem_rows, { "pass", "0" })
		helpers.assert_eq(steps_of({ tweak = dotted, expect = { problem_dot = false } }).problem_rows, { "pass", "0" })
	end)

	helpers.it("names a missing suspend or reload row, and each wrong label", function()
		local function without(label)
			return { tweak = function(rows)
				for index = #rows, 1, -1 do if rows[index].label:sub(1, #label) == label then table.remove(rows, index) end end
			end }
		end
		local steps = steps_of(without("Suspend"))
		helpers.assert_eq(steps.suspend_before_reload, { "fail", "no_suspend_row" })
		helpers.assert_eq(steps.suspend_toggle, { "skip", "no_suspend_row" })
		helpers.assert_eq(steps.shortcut_hints, { "fail", "wrong_label:suspend" })
		steps = steps_of(without("Reload"))
		helpers.assert_eq(steps.suspend_before_reload, { "fail", "no_reload_row" })
		helpers.assert_eq(steps.shortcut_hints, { "fail", "wrong_label:reload" })
		steps = steps_of(without("Quit"))
		helpers.assert_eq(steps.shortcut_hints, { "fail", "wrong_label:quit" })
		steps = steps_of({ tweak = function(rows) rows[9].label = "Quit"; rows[8].label = "Reload now" end })
		helpers.assert_eq(steps.shortcut_hints, { "fail", "wrong_label:reload" })
	end)

	local function conf(change)
		return steps_of({ tweak = function(rows) change(rows[5].children, rows) end })
	end

	helpers.it("names each title defect by its number", function()
		helpers.assert_eq(conf(function(rows) table.remove(rows, 1) end).configuration_titles, { "fail", "missing_title:1" })
		helpers.assert_eq(conf(function(rows) rows[4].label = "T3" end).configuration_titles, { "fail", "missing_title:2" })
		helpers.assert_eq(conf(function(rows) rows[4].enabled = nil end).configuration_titles, { "fail", "not_greyed:2" })
		helpers.assert_eq(conf(function(rows) table.remove(rows, 3) end).configuration_titles,
			{ "fail", "no_separator_before:2" })
		helpers.assert_eq(conf(function(rows) table.insert(rows, 3, row("", { sep = true })) end).configuration_titles,
			{ "fail", "no_separator_before:2" })
		helpers.assert_eq(conf(function(rows)
			table.remove(rows, 2)
			table.remove(rows, 2)
			table.insert(rows, 2, row("", { sep = true }))
		end).configuration_titles, { "pass", "2" })
	end)

	helpers.it("names a missing font row, configuration row or unreadable submenu", function()
		helpers.assert_eq(conf(function(rows) table.remove(rows, 5) end).reading_font_row, { "fail", "missing" })
		local steps = steps_of({ tweak = function(rows) table.remove(rows, 5) end })
		helpers.assert_eq(steps.configuration_titles, { "fail", "no_configuration_row" })
		helpers.assert_eq(steps.reading_font_row, { "skip", "no_configuration_row" })
		steps = steps_of({ intercept = function(args, done)
			if args[5] == "AboutToShow" and tonumber(args[7]) == 5 then done(nil, "timeout"); return true, true end
		end })
		helpers.assert_eq(steps.configuration_titles, { "fail", "timeout" })
		helpers.assert_eq(steps.reading_font_row, { "skip", "unreadable" })
	end)

end)

helpers.describe("tray check logs rows and settle behaviour", function()
	local function debug(change, expect)
		return steps_of({ expect = expect, tweak = function(rows) change(rows[6].children, rows) end }).debug_logs_rows
	end

	helpers.it("names each defect of the Débogage logs rows", function()
		local none = function() end
		helpers.assert_eq(debug(none, { detailed_log = true }), { "fail", "detailed_state" })
		helpers.assert_eq(debug(function(rows) rows[2].state = 1 end, { detailed_log = true }), { "pass", "ticked" })
		helpers.assert_eq(debug(function(rows) rows[2].state = 1 end), { "fail", "detailed_state" })
		helpers.assert_eq(debug(function(rows) rows[#rows + 1] = row("Console") end), { "fail", "console_row" })
		helpers.assert_eq(debug(function(rows) table.remove(rows, 1) end), { "fail", "no_logs_title" })
		helpers.assert_eq(debug(function(rows) rows[2].label = "Z" end), { "fail", "wrong_switch:1" })
		helpers.assert_eq(debug(function(rows) rows[3].toggle = "radio" end), { "fail", "wrong_switch:2" })
		helpers.assert_eq(debug(function(rows) table.remove(rows, 3) end), { "fail", "wrong_switch:2" })
		helpers.assert_eq(debug(function(rows) table.remove(rows, 4) end), { "fail", "no_separator" })
		helpers.assert_eq(debug(function(rows) table.remove(rows, 5); table.remove(rows, 4) end), { "fail", "no_separator" })
		helpers.assert_eq(steps_of({ tweak = function(rows) table.remove(rows, 6) end }).debug_logs_rows,
			{ "fail", "no_debug_row" })
		local steps = steps_of({ intercept = function(args, done)
			if args[5] == "AboutToShow" and tonumber(args[7]) == 6 then done(nil, "exit"); return true, true end
		end })
		helpers.assert_eq(steps.debug_logs_rows, { "fail", "exit" })
	end)

	helpers.it("reads an empty submenu again until it fills or the attempts run out", function()
		local reads = 0
		local steps, _, world = run(make_world({ intercept = function(args, done, default)
			if args[5] == "GetLayout" and args[7] == "5" then
				reads = reads + 1
				if reads < 3 then done({ data = { 1, { 5, {}, {} } } }); return true, true end
			end
		end }))
		helpers.assert_eq(reads, 3)
		helpers.assert_eq(steps.configuration_titles, { "pass", "2" })
		helpers.assert_eq(count({ table.concat(world.timers, ",") }, "250,250"), 1)

		local empty = 0
		steps = steps_of({ intercept = function(args, done)
			if args[5] == "GetLayout" and args[7] == "5" then
				empty = empty + 1
				done({ data = { 1, { 5, {}, {} } } })
				return true, true
			end
		end })
		helpers.assert_eq(empty, 12)
		helpers.assert_eq(steps.configuration_titles, { "fail", "missing_title:1" })
	end)
end)

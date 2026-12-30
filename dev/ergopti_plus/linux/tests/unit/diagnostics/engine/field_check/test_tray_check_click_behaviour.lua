--- tests/unit/diagnostics/engine/field_check/test_tray_check_click_behaviour.lua

--- ==============================================================================
--- MODULE: Tray Check Hover And Click Steps Behaviour (Linux)
--- DESCRIPTION:
--- The hover, the live emulation change and « Suspendre », and what a click puts
--- back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Panel = require("tests.support.diagnostics.tray_check_panel")

local make_world = Panel.make_world
local row = Panel.row
local variant = Panel.variant
local run = Panel.run
local steps_of = Panel.steps_of

helpers.describe("tray check hover and click steps behaviour", function()
	helpers.it("skips the hover without a checkable submenu group and names the changed one", function()
		local function strip(rows) rows[2].toggle = nil; rows[3].children = nil end
		helpers.assert_eq(steps_of({ tweak = strip }).hover_keeps_checks, { "skip", "no_checkable_group" })
		helpers.assert_eq(steps_of({ tweak = function(rows) rows[2].toggle = "radio" end }).hover_keeps_checks, { "pass", "2" })
		for target, value in pairs({ [2] = "changed:1", [3] = "changed:2" }) do
			local steps = steps_of({ intercept = function(args, done)
				if args[5] == "GetGroupProperties" and tonumber(args[8]) == target then
					done({ data = { { { target, { ["toggle-state"] = variant(0) } } } } })
					return true, true
				end
			end })
			helpers.assert_eq(steps.hover_keeps_checks, { "fail", value })
		end
		local steps = steps_of({ intercept = function(args, done)
			if args[5] == "GetGroupProperties" then done({ data = { { { 999, {} } } } }); return true, true end
		end })
		helpers.assert_eq(steps.hover_keeps_checks, { "fail", "changed:1" })
	end)

	helpers.it("finds the emulation row one level deeper, and names what is missing", function()
		local function nest(rows)
			local layout = rows[4].children
			rows[4].children = { row("Sub", { children = { layout[1] } }) }
		end
		helpers.assert_eq(steps_of({ tweak = nest }).emulation_radio, { "pass", "2" })
		local function too_deep(rows)
			local layout = rows[4].children
			rows[4].children = { row("Sub", { children = { row("Sub2", { children = { layout[1] } }) } }) }
		end
		local steps = steps_of({ tweak = too_deep })
		helpers.assert_eq(steps.emulation_radio, { "fail", "no_emulation_row" })
		helpers.assert_eq(steps.emulation_live, { "skip", "no_emulation_row" })
		steps = steps_of({ tweak = function(rows) table.remove(rows, 4) end })
		helpers.assert_eq(steps.emulation_radio, { "fail", "no_layout_group" })
		steps = steps_of({ intercept = function(args, done)
			if args[5] == "AboutToShow" and tonumber(args[7]) == 401 then done(nil, "exit"); return true, true end
		end })
		helpers.assert_eq(steps.emulation_radio, { "fail", "exit" })
	end)

	local function choices(change)
		return steps_of({ tweak = function(rows) change(rows[4].children[1].children) end })
	end

	helpers.it("judges the radio group and skips a live change it cannot make", function()
		local steps = choices(function(list) list[1].toggle = "checkmark" end)
		helpers.assert_eq(steps.emulation_radio, { "fail", "not_radio" })
		helpers.assert_eq(steps.emulation_live, { "skip", "no_single_choice" })
		steps = choices(function(list) list[1].state = 0; list[2].state = 0 end)
		helpers.assert_eq(steps.emulation_radio, { "fail", "ticked:0" })
		steps = choices(function(list) table.remove(list, 2) end)
		helpers.assert_eq(steps.emulation_radio, { "pass", "1" })
		helpers.assert_eq(steps.emulation_live, { "skip", "one_choice" })
		steps = choices(function(list) list[2].enabled = false end)
		helpers.assert_eq(steps.emulation_live, { "skip", "one_choice" })
		steps = choices(function(list) table.insert(list, 2, row("", { sep = true })) end)
		helpers.assert_eq(steps.emulation_radio, { "pass", "2" })
	end)

end)

helpers.describe("tray check live change and suspend behaviour", function()
	helpers.it("names each way the live change fails", function()
		helpers.assert_eq(steps_of({ inert = true }).emulation_live, { "fail", "not_ticked" })
		helpers.assert_eq(steps_of({ emulation = "none" }).emulation_live, { "fail", "not_applied" })
		helpers.assert_eq(steps_of({ restore_answer = false }).emulation_live, { "fail", "config_not_restored" })
		local clicks = 0
		local steps = steps_of({ intercept = function(args, done)
			if args[5] == "Event" and args[8] == "clicked" then
				clicks = clicks + 1
				if clicks == 2 then done(nil, "exit"); return true, true end
			end
		end })
		helpers.assert_eq(steps.emulation_live, { "fail", "not_put_back" })
	end)

	helpers.it("waits a bounded number of times for the clicked choice to tick", function()
		local world = make_world({ inert = true })
		run(world)
		-- One emulation choice: eleven waits after the first read, then it gives up.
		helpers.assert_eq(#world.timers, 11)
	end)

	helpers.it("names each way « Suspendre » fails", function()
		helpers.assert_eq(steps_of({ stuck = true }).suspend_toggle, { "fail", "not_ticked" })
		helpers.assert_eq(steps_of({ tweak = function(rows) rows[1].label = "Header" end }).suspend_toggle,
			{ "fail", "header_unchanged" })
		local world = make_world()
		world.tweak = function(rows)
			if world.paused then world.was_paused = true elseif world.was_paused then rows[1].label = "Other" end
		end
		helpers.assert_eq((run(world)).suspend_toggle, { "fail", "header_not_back" })
		local sticky = make_world()
		sticky.intercept = function(args, done)
			if args[5] == "Event" and args[8] == "clicked" and sticky.paused then done({ data = {} }); return true, true end
		end
		helpers.assert_eq((run(sticky)).suspend_toggle, { "fail", "not_unticked" })
		helpers.assert_eq(#sticky.timers, 11, "eleven waits before giving up")
	end)

	helpers.it("starts from a paused driver and puts it back paused", function()
		local steps, _, world = run(make_world({ paused = true }))
		helpers.assert_eq(steps.suspend_toggle, { "pass" })
		helpers.assert_eq(world.paused, true)
	end)
end)

--- tests/unit/menu/ui/metrics/test_menu_rows_and_clicks.lua

--- ==============================================================================
--- MODULE: Metrics Menu Rows And Clicks
--- DESCRIPTION:
--- Reads which row of the Metrics submenu is ticked for each setting, and what
--- each click on the speed readouts stores and does.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menu = require("tests.support.metrics.metrics_menu_fixture")

local TICKS = {
	keystats_menubar_wpm = { "menu.metrics.show_wpm_menubar", 1 },
	keystats_menubar_colors = { "menu.metrics.colors_by_source", 1 },
	keystats_float_wpm = { "menu.metrics.show_wpm_widget", 1 },
	keystats_float_colors = { "menu.metrics.colors_by_source", 2 },
	keystats_float_graph = { "menu.metrics.include_realtime", 1 },
	keystats_private_filter_enabled = { "menu.metrics.filter_private", 1 },
	keystats_secure_filter_enabled = { "menu.metrics.filter_secure", 1 },
	keystats_system_auth_filter_enabled = { "menu.metrics.filter_sysauth", 1 },
}

--- Forgets what the build itself did.
local function forget(world)
	world.calls, world.saves, world.updates = {}, 0, 0
end

helpers.describe("Metrics menu: what is ticked", function()
	helpers.it("ticks exactly the row of each enabled setting", function()
		for on in pairs(TICKS) do
			with_menu({ state = { [on] = true } }, function(world)
				for key, row in pairs(TICKS) do
					helpers.assert_eq(world.row(row[1], row[2]).checked == true, key == on, on .. " / " .. key)
				end
			end)
		end
	end)

	helpers.it("ticks the edit row from the running widget", function()
		with_menu({ state = { keystats_float_wpm = true } }, function(world)
			helpers.assert_true(world.row("menu.metrics.edit_wpm_widget").checked ~= true)
			world.editing = true
			world.rebuild()
			helpers.assert_eq(world.row("menu.metrics.edit_wpm_widget").checked, true)
		end)
	end)

	helpers.it("takes every default from the engine", function()
		with_menu({}, function(world)
			helpers.assert_eq(world.module.DEFAULT_STATE, world.engine.DEFAULT_STATE)
		end)
	end)
end)

helpers.describe("Metrics menu: building it", function()
	helpers.it("hands both readouts their colors and the widget its graph mode", function()
		with_menu({ state = { keystats_menubar_wpm = true, keystats_menubar_colors = true,
			keystats_float_wpm = true, keystats_float_graph = true, keystats_float_colors = false } }, function(world)
			helpers.assert_eq(world.made(), { "menubar.set_use_source_colors true", "menubar.start nil",
				"widget.set_use_source_colors false", "widget.start true" })
		end)
	end)

	helpers.it("leaves the readouts alone while Metrics is off", function()
		with_menu({ state = { keystats_enabled = false, keystats_menubar_wpm = true } }, function(world)
			helpers.assert_eq(world.made(), {})
		end)
	end)
end)

local COLOUR_ROWS = {
	{ command = "menubar_colors", field = "keystats_menubar_colors", shown = "keystats_menubar_wpm",
		readout = "menubar", start = "menubar.start nil" },
	{ command = "widget_colors", field = "keystats_float_colors", shown = "keystats_float_wpm",
		readout = "widget", start = "widget.start false", colors = true },
	{ command = "include_realtime", field = "keystats_float_graph", shown = "keystats_float_wpm",
		readout = "widget", start = "widget.start true", graph = true },
}

helpers.describe("Metrics menu: the display options", function()
	for _, case in ipairs(COLOUR_ROWS) do
		local applied = case.readout .. ".set_use_source_colors " .. tostring(not case.graph)

		helpers.it(case.command .. " stores the flip and applies it to the shown readout", function()
			with_menu({ state = { [case.shown] = true } }, function(world)
				forget(world)
				world.commands[case.command]()
				helpers.assert_eq(world.state[case.field], true)
				helpers.assert_eq(world.saves, 1)
				helpers.assert_eq(world.updates, 1)
				helpers.assert_eq(world.made(), { applied, case.start })
				world.commands[case.command]()
				helpers.assert_eq(world.state[case.field], false)
			end)
		end)

		helpers.it(case.command .. " starts nothing while hidden or paused", function()
			for _, options in ipairs({ {}, { state = { [case.shown] = true }, paused = true } }) do
				with_menu(options, function(world)
					forget(world)
					world.commands[case.command]()
					helpers.assert_eq(world.state[case.field], true)
					helpers.assert_eq(world.made(), { applied })
				end)
			end
		end)

		helpers.it(case.command .. " does nothing further when the save is refused", function()
			with_menu({ state = { [case.shown] = true } }, function(world)
				forget(world)
				world.saved = false
				helpers.assert_eq(world.commands[case.command](), false)
				helpers.assert_eq(world.made(), {})
				helpers.assert_eq(world.updates, 0)
			end)
		end)

		helpers.it(case.command .. " unchecks a readout that refuses to restart", function()
			with_menu({ state = { [case.shown] = true } }, function(world)
				forget(world)
				world.answers[case.readout .. ".start"] = false
				world.commands[case.command]()
				helpers.assert_eq(world.state[case.shown], false)
				helpers.assert_eq(world.saves, 2)
			end)
		end)
	end
end)

helpers.describe("Metrics menu: showing and placing the readouts", function()
	helpers.it("shows and hides each readout with its colors", function()
		with_menu({ state = { keystats_menubar_colors = true, keystats_float_graph = true } }, function(world)
			forget(world)
			helpers.assert_eq(world.commands.wpm_menubar(), true)
			helpers.assert_eq(world.state.keystats_menubar_wpm, true)
			helpers.assert_eq(world.commands.wpm_widget(), true)
			helpers.assert_eq(world.state.keystats_float_wpm, true)
			helpers.assert_eq(world.made(), { "menubar.set_use_source_colors true", "menubar.start nil",
				"widget.set_use_source_colors false", "widget.start true" })
		end)
	end)

	helpers.it("asks the widget to start or end the edit, then repaints", function()
		with_menu({ state = { keystats_float_wpm = true } }, function(world)
			forget(world)
			helpers.assert_eq(world.commands.edit_wpm_widget(), true)
			world.editing = true
			world.answers["widget.set_editing"] = false
			helpers.assert_eq(world.commands.edit_wpm_widget(), false)
			helpers.assert_eq(world.made(), { "widget.set_editing true", "widget.set_editing false" })
			helpers.assert_eq(world.updates, 2)
			helpers.assert_eq(world.saves, 0, "the edit is no preference")
		end)
	end)

	helpers.it("resets the widget's place", function()
		with_menu({ state = { keystats_float_wpm = true } }, function(world)
			forget(world)
			world.commands.reset_wpm_position()
			helpers.assert_eq(world.made(), { "widget.reset_position nil" })
		end)
	end)

	helpers.it("opens the two dashboards and the vault actions", function()
		with_menu({}, function(world)
			forget(world)
			world.commands.show_typing()
			world.commands.show_apps()
			helpers.assert_eq(world.made(), { "engine.show_metrics nil" })
			helpers.assert_eq(world.apps_shown, true)
			local Command = require("settings._generated.keys").COMMAND
			for id, name in pairs({ [Command.VAULT_SHOW_CODE] = "show_code", [Command.VAULT_TRANSFER] = "transfer",
				[Command.VAULT_IMPORT] = "import", [Command.METRICS_BACKUP] = "backup" }) do
				world.commands[id]()
				helpers.assert_eq(world.vault, name)
			end
			world.on_vault_change()
			helpers.assert_eq(world.updates, 1, "a vault change repaints the menu")
		end)
	end)

	helpers.it("answers false to a restore no owner can apply", function()
		with_menu({}, function(world)
			helpers.assert_eq(world.commands.scope_restore(), false)
		end)
	end)
end)

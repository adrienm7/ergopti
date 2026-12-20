--- tests/unit/gestures/engine/actions/test_menu_command_action.lua

--- ==============================================================================
--- MODULE: menu_command and its menu_item parameter (Linux)
--- DESCRIPTION:
--- The gesture validator accepts a reference only when the shipped manifest
--- holds a runnable row for it, with the mode or value its row type asks for;
--- the prompt and refusal texts are the kind's own; the real executor hands
--- the binding's reference to the tray's menu command runner, and nothing
--- when no valid reference is stored.
---
--- ROOT CAUSE ENCODED:
--- No binding could run a tray row: every menu command needed its own action.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("menu_command and its menu_item parameter (Linux)", function()
	local Gestures = helpers.load_module("gestures.engine.manager")

	helpers.it("declares the menu_item parameter (menu-command)", function()
		helpers.assert_eq(Gestures.get_action_parameter_spec("menu_command"), "menu_item")
	end)

	helpers.it("accepts only references the manifest can run (menu-command)", function()
		for _, value in ipairs({ "debug_menu/open_logs", "debug_menu/detailed_log:on",
			"debug_menu/detailed_log:toggle", "configuration_menu/reading_spacing=wide" }) do
			helpers.assert_true(Gestures.validate_action_parameter("menu_command", value), value)
		end
		for _, value in ipairs({ "", "open_logs", "debug_menu/no_such_row", "debug_menu/detailed_log",
			"debug_menu/open_logs:on", "configuration_menu/reading_spacing=narrow" }) do
			helpers.assert_true(not Gestures.validate_action_parameter("menu_command", value), value)
		end
	end)

	helpers.it("asks and refuses in the kind's own words (menu-command)", function()
		local i18n = require("core.i18n.engine.i18n")
		helpers.assert_eq(Gestures.get_action_parameter_prompt("menu_command"), i18n.get("dialog.gestures.param_menu_item"))
		helpers.assert_eq(Gestures.get_action_parameter_error("menu_command"),
			i18n.get("dialog.gestures.param_err_menu_item"))
	end)

	helpers.it("runs the stored reference through the tray's menu command runner (menu-command)", function()
		local runs = {}
		local saved = package.loaded["menu.ui.menu_command"]
		package.loaded["menu.ui.menu_command"] = { run = function(reference) runs[#runs + 1] = reference; return true end }
		local ok, err = pcall(function()
			Gestures.execute_action("menu_command", "tap_3")
			helpers.assert_eq(#runs, 0, "no reference stored, nothing runs")
			helpers.assert_true(Gestures.set_action_parameter("tap_3", "menu_command", "debug_menu/detailed_log:off"))
			Gestures.execute_action("menu_command", "tap_3")
			helpers.assert_eq(runs[1], "debug_menu/detailed_log:off", "the binding's own reference")
		end)
		package.loaded["menu.ui.menu_command"] = saved
		if not ok then error(err, 0) end
	end)
end)

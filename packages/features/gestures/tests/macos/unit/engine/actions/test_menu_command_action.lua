--- tests/unit/gestures/engine/actions/test_menu_command_action.lua

--- ==============================================================================
--- MODULE: menu_command and its menu_item parameter (macOS)
--- DESCRIPTION:
--- The gesture validator accepts a reference only when the shipped manifest
--- holds a runnable row for it, with the mode or value its row type asks for;
--- the prompt and refusal texts are the kind's own; executing the action runs
--- the published tray row the reference names, reading its tick for on and
--- off, and a binding with no valid reference runs nothing.
---
--- ROOT CAUSE ENCODED:
--- No binding could run a tray row: every menu command needed its own action.
--- ==============================================================================

local helpers = require("tests.helpers")

package.loaded["core.logger.engine.logger"] = nil
local _ = helpers.load_with_stubs("core.logger.engine.logger")
package.loaded["gestures.engine.engine"] = nil
package.loaded["gestures.engine.actions"] = nil
package.loaded["gestures.engine.conflicts"] = nil
local _gestures = helpers.load_with_stubs("gestures.engine")
local Actions = require("gestures.engine.actions")

helpers.describe("menu_command and its menu_item parameter (macOS)", function()
	helpers.it("declares the menu_item parameter (menu-command)", function()
		helpers.assert_eq(Actions.get_action_parameter_spec("menu_command"), "menu_item")
	end)

	helpers.it("accepts only references the manifest can run (menu-command)", function()
		for _, value in ipairs({ "debug_menu/open_logs", "debug_menu/detailed_log:on",
			"debug_menu/detailed_log:toggle", "configuration_menu/reading_spacing=wide" }) do
			helpers.assert_true(Actions.validate_action_parameter("menu_command", value), value)
		end
		for _, value in ipairs({ "", "open_logs", "debug_menu/no_such_row", "debug_menu/detailed_log",
			"debug_menu/open_logs:on", "configuration_menu/reading_spacing=narrow" }) do
			helpers.assert_true(not Actions.validate_action_parameter("menu_command", value), value)
		end
	end)

	helpers.it("asks and refuses in the kind's own words (menu-command)", function()
		local i18n = require("core.i18n.engine.i18n")
		helpers.assert_eq(Actions.parameter_prompt("menu_command"), i18n.get("dialog.gestures.param_menu_item"))
		helpers.assert_eq(Actions.parameter_error("menu_command"), i18n.get("dialog.gestures.param_err_menu_item"))
	end)

	helpers.it("runs the published row the binding names, reading its tick (menu-command)", function()
		local ManifestMenu = require("menu.engine.manifest_menu")
		local runs, tags = 0, {}
		local row = { title = "Detailed log", checked = true, fn = function() runs = runs + 1 end }
		tags[row] = "debug_menu/detailed_log"
		local saved_menu, saved_manifest = package.loaded["menu.ui.init"], package.loaded["menu.engine.manifest_menu"]
		package.loaded["menu.ui.init"] = { published_tree = function() return { { title = "Debug", menu = { row } } } end }
		package.loaded["menu.engine.manifest_menu"] = setmetatable({ row_ref = function(r) return tags[r] end },
			{ __index = ManifestMenu })
		local ok, err = pcall(function()
			Actions.execute_single("menu_command", "tap_4")
			helpers.assert_eq(runs, 0, "no reference stored, nothing runs")
			helpers.assert_true(Actions.set_action_parameter("tap_4", "menu_command", "debug_menu/detailed_log:on"))
			helpers.assert_true(Actions.execute_single("menu_command", "tap_4") ~= false)
			helpers.assert_eq(runs, 0, "on on a ticked row runs nothing")
			helpers.assert_true(Actions.set_action_parameter("tap_4", "menu_command", "debug_menu/detailed_log:off"))
			Actions.execute_single("menu_command", "tap_4")
			helpers.assert_eq(runs, 1, "off on a ticked row runs the row's own action")
		end)
		package.loaded["menu.ui.init"], package.loaded["menu.engine.manifest_menu"] = saved_menu, saved_manifest
		if not ok then error(err, 0) end
	end)

	helpers.it("changes to the layout the binding names (emulated-layout-switch)", function()
		local asked = {}
		local saved = package.loaded["layouts.engine.emulation.switch"]
		package.loaded["layouts.engine.emulation.switch"] = { run = function(...) asked[#asked + 1] = { ... }; return true end }
		local ok, err = pcall(function()
			Actions.execute_single("emulated_layout_choose", "tap_5")
			helpers.assert_eq(asked, {}, "no layout stored, nothing changes")
			helpers.assert_eq(Actions.set_action_parameter("tap_5", "emulated_layout_choose", "../bepo"), false)
			helpers.assert_true(Actions.set_action_parameter("tap_5", "emulated_layout_choose", "bepo"))
			Actions.execute_single("emulated_layout_choose", "tap_5")
			for _, request in ipairs({ "next", "previous", "last" }) do Actions.execute_single("emulated_layout_" .. request, "tap_5") end
			helpers.assert_eq(asked, { { "given", "bepo" }, { "next" }, { "previous" }, { "last" } })
		end)
		package.loaded["layouts.engine.emulation.switch"] = saved
		if not ok then error(err, 0) end
	end)
end)

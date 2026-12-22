--- tests/unit/core/lifecycle/engine/shutdown/test_quit_confirmation.lua

--- ==============================================================================
--- MODULE: Quit Confirmation (macOS)
--- DESCRIPTION:
--- Replays the shared contract, then holds that the menu's Quit row is the only
--- path that asks: the controlled exits of a logoff, an update, a second launch
--- and script_quit go straight to the termination coordinator.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.core_lifecycle.quit_confirmation_contract")(helpers)

helpers.describe("macOS Quit row (quit-confirmation)", function()
	helpers.it("only the menu's Quit row asks", function()
		local menu = helpers.read_driver_source("local function quit_from_menu()")
		local _, callers = menu:gsub('quit_confirmation"%)%.run%(', "")
		helpers.assert_eq(callers, 1, "one caller, the menu's Quit row")
		helpers.assert_contains(menu, "quit = quit_from_menu,", "the row hands its own quit to the question")
		local actions = helpers.read_driver_source('sg("script_quit"')
		helpers.assert_nil(actions:find("quit_confirmation", 1, true), "the shortcut and gesture ask nothing")
	end)
end)

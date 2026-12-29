--- tests/unit/gestures/engine/config/test_manager_parameterless_actions.lua

--- ==============================================================================
--- MODULE: Gesture Parameters of Parameterless Actions
--- DESCRIPTION:
--- A value offered for an action that takes none is refused. Stored, it named no
--- known parameter, so the next switch of the gestures could neither apply the
--- settings nor restore them, and they stayed locked until a restart.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

helpers.describe("gestures: an action that takes no parameter stores none", function()
	for _, case in ipairs({
		{ name = "a key action", action = "enter" },
		{ name = "an unknown action", action = "no_such_action" },
		{ name = "no action", action = nil },
	}) do
		helpers.it("refuses a value for " .. case.name, function()
			Fixture.with_manager({}, function(manager)
				helpers.assert_eq(manager.set_action_parameter("tap_3", case.action, "text"), false)
				helpers.assert_eq(manager.get_all_action_parameters(), {})
			end)
		end)
	end

	helpers.it("still switches the gestures off and on after the refusal", function()
		Fixture.with_manager({}, function(manager)
			manager.start_reading = function() manager._test_begin_reading({}); return true end
			helpers.assert_eq(manager.enable(), true)
			manager.set_action_parameter("tap_3", "enter", "text")
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_eq(manager.set_enabled(true), true)
			helpers.assert_eq(manager.set_action("tap_3", "enter"), true)
		end)
	end)
end)

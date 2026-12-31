--- tests/unit/ai/engine/settings/choices/test_navigation_restore_cut_short.lua

--- ==============================================================================
--- MODULE: LLM Navigation Settings, A Restore Cut Short (Linux)
--- DESCRIPTION:
--- A restore given an incomplete snapshot fails before any chord is put back.
--- The chords of the abandoned transaction must not stay in force: the next read
--- takes what the file holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.settings_outcome_world")
local Keys = require("settings._generated.keys").KEY

local VAL, NAV = Keys.LLM_NAVIGATION_VAL_MODIFIERS, Keys.LLM_NAVIGATION_NAV_MODIFIERS

local it = World.cases("ai.engine.settings.navigation_settings", World.preferences)

helpers.describe("navigation settings: a restore cut short", function()
	it("reads both chords from the file again", { stored = { [VAL] = { "alt" }, [NAV] = { "ctrl" } } },
		function(navigation, port)
			helpers.assert_eq({ navigation.get(), navigation.get_navigation() }, { { "alt" }, { "ctrl" } })
			port.stored[VAL], port.stored[NAV] = { "shift" }, { "cmd" }
			helpers.assert_eq(pcall(navigation.restore_configuration, {}), false, "fixture: the snapshot is incomplete")
			helpers.assert_eq({ navigation.get(), navigation.get_navigation() }, { { "shift" }, { "cmd" } })
		end)
end)

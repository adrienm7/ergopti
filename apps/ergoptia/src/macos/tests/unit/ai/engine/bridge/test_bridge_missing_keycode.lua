--- tests/unit/ai/engine/bridge/test_bridge_missing_keycode.lua

--- ==============================================================================
--- MODULE: AI bridge, a key code this build does not declare
--- DESCRIPTION:
--- The bridge ignores the keys the remapper presses by itself. A build whose key
--- table lacks one of them still loads, and still ignores the others.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_refresh_fixture")

helpers.describe("AI bridge: a key table without one of the remapper's keys", function()
	helpers.it("loads and keeps ignoring the others", function()
		local Keycodes = require("platform.input.keycodes.core")
		local missing = Keycodes.LAYER_SYN_1
		Keycodes.LAYER_SYN_1 = nil
		local ok, failure = pcall(Fixture.with, nil, function(world)
			package.loaded["ai.engine.prediction.engine"].has_pending_work = function() return true end
			helpers.assert_eq(world.bridge.note_key_activity(Keycodes.LAYER_SYN_2), false)
		end)
		Keycodes.LAYER_SYN_1 = missing
		if not ok then error(failure, 0) end
	end)
end)

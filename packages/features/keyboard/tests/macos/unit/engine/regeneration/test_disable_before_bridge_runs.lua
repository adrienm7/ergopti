--- tests/unit/keyboard/engine/regeneration/test_disable_before_bridge_runs.lua

--- ==============================================================================
--- MODULE: A Disable Asked Before The Bridge Runs
--- DESCRIPTION:
--- The variable writer is handed its observer before the bridge is marked running.
--- A disable asked from there is refused as too early, not as if a quit was under way.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")

helpers.describe("a disable asked while the bridge registers its observer", function()
	helpers.it("hears that the bridge does not run yet", function()
		Fixture.with_remap(nil, function()
			package.loaded["keyboard.engine"] = nil
			local remap = require("keyboard.engine")
			local writer = require("keyboard.adapters.karabiner.ke_variables")
			local register = writer.set_recovery_observer
			local on_done, answers = Fixture.recorder()
			writer.set_recovery_observer = function(observer)
				helpers.assert_eq(remap.set_enabled(false, on_done), false)
				return register(observer)
			end
			helpers.assert_eq(remap.init({ expand_path = function(path) return path end }), true)
			Fixture.assert_answered(answers, false, "lifecycle-inactive")
		end)
	end)
end)

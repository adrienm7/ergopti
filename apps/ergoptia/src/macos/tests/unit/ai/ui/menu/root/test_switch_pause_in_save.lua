--- tests/unit/ai/ui/menu/root/test_switch_pause_in_save.lua

--- ==============================================================================
--- MODULE: AI Switch Paused Inside Its Own Save
--- DESCRIPTION:
--- A pause that arrives while the enable is being saved leaves the AI durably on
--- with nothing checked yet. The resume must finish that activation: it once
--- left the switch on, unchecked and unannounced, for good.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cases = require("tests.support.ai.ui.menu.switch_cases")

helpers.describe("AI switch paused inside its save", function()
	helpers.it("checks the model and announces the AI after the resume", function()
		Cases.with_backend("api", function(world)
			world.answers["save_prefs"] = function()
				world.answers["save_prefs"] = nil
				world.pause()
				return true
			end
			world.toggle()
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.count("models.check_requirements"), 0)
			world.resume()
			helpers.assert_eq(world.count("models.check_requirements"), 1)
			world.last("models.check_requirements")[2]()
			helpers.assert_eq(world.idle(), true)
			Cases.assert_published(world)
		end)
	end)
end)

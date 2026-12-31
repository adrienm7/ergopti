--- tests/unit/ai/engine/settings/entries/test_profiles_storage_refusals.lua

--- ==============================================================================
--- MODULE: LLM Profiles, A Preference Store That Cannot Be Used
--- DESCRIPTION:
--- A choice made while the preference store failed to load changes nothing
--- and says why.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.profiles_world")

local case = World.case

helpers.describe("profiles: a preference store that failed to load", function()
	case("writes nothing through what a failed load raised", {}, function(world)
		local profiles, written = world.open(), 0
		package.loaded[World.PREFERENCES] = nil
		package.preload[World.PREFERENCES] = function()
			error({ set = function() written = written + 1; return true end }, 0)
		end
		helpers.assert_eq(profiles.set_model("other"), false)
		helpers.assert_eq(written, 0)
		helpers.assert_eq(profiles.get_current_model(), "stored-model")
		helpers.assert_eq(world.logged("error", "No storage adapter"), 1)
	end)
end)

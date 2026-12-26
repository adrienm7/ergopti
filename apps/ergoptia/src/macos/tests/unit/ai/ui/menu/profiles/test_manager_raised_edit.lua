--- tests/unit/ai/ui/menu/profiles/test_manager_raised_edit.lua

--- ==============================================================================
--- MODULE: Profile Edit That Raises Midway
--- DESCRIPTION:
--- An edit that raises after it published the new profile puts the saved
--- profiles and selection back before it answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local EDIT = "t:menu.profiles.edit_profile"

helpers.describe("profile edit that raises midway", function()
	helpers.it("restores the saved profiles and selection", function()
		local state = Fixture.user_state({ { id = "u1", label = "Own" } }, { llm_active_profile = "u1" })
		Fixture.run({ state = state }, function(world)
			local save
			world.plan.editor_open = { function(_, given) save = given end }
			world.child("Own", EDIT).action()
			world.fire()
			local original = world.state.llm_user_profiles
			-- A refusal whose text cannot be built escapes the guarded save itself
			world.plan.save_prefs = { function()
				return setmetatable({}, { __tostring = function() error("unprintable", 0) end })
			end }

			helpers.assert_eq(save({ id = "u1", label = "New" }), false)

			helpers.assert_true(world.state.llm_user_profiles == original)
			helpers.assert_true(world.published == original)
			helpers.assert_eq(original[1].label, "Own")
			helpers.assert_eq(world.state.llm_active_profile, "u1")
		end)
	end)
end)

--- tests/unit/ai/ui/menu/profiles/test_manager_damaged_identity.lua

--- ==============================================================================
--- MODULE: Profile Rows With A Damaged Identity
--- DESCRIPTION:
--- A hand-edited registry can hold a profile without a usable id. It cannot be
--- named by a menu reference, but it must not take the other rows with it: the
--- whole custom list once vanished on the row marker's assertion.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

helpers.describe("profile rows with a damaged identity", function()
	for label, damaged in pairs({ ["an empty"] = { id = "", label = "Damaged" },
		["no"] = { label = "Damaged" } }) do
		helpers.it("draws every custom row beside one with " .. label .. " id", function()
			local state = { llm_active_profile = "basic", llm_num_predictions = 1,
				llm_user_profiles = { damaged, { id = "u1", label = "Own" } },
				llm_profile_shortcuts = {}, llm_model = "m", llm_app_profile_overrides = "" }
			Fixture.run({ state = state }, function(world)
				local RowEntries = require("menu.engine.rows.row_entries")
				local rows = world.menu()
				local own, broken = world.row(rows, "Own"), world.row(rows, "Damaged")
				helpers.assert_true(own ~= nil and broken ~= nil)
				helpers.assert_eq(RowEntries.of(own), "u1")
				helpers.assert_eq(RowEntries.of(broken), nil)
			end)
		end)
	end
end)

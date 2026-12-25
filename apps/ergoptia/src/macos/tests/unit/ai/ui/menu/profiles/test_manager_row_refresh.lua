--- tests/unit/ai/ui/menu/profiles/test_manager_row_refresh.lua

--- ==============================================================================
--- MODULE: Profiles Submenu Refresh Contract
--- DESCRIPTION:
--- Each drawing reads the present state: a model that does not reason carries no
--- warning, the clone entry follows the selection, and a saved switch of the
--- automatic profile reports no failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run
local CLONE = "t:menu.profiles.clone_builtin"
local AUTO = "t:menu.profiles.auto_detect"
local PER_APP = "t:menu.profiles.per_app_overrides"

--- Returns the first row whose caption starts with the given text.
local function starting(rows, text)
	for _, row in ipairs(rows) do
		if type(row.label) == "string" and row.label:find(text, 1, true) == 1 then return row end
	end
	return nil
end

helpers.describe("profile rows follow the present state", function()
	helpers.it("warns about no model that only carries other marks", function()
		run(nil, function(world)
			world.info = { emojis = "x" }
			local rows = world.menu()
			helpers.assert_true(world.row(rows, "Basic 2") ~= nil)
			helpers.assert_true(world.row(rows, "Advanceds  —  Deep") ~= nil)
		end)
	end)

	helpers.it("offers the clone only while a built-in is selected", function()
		run({ state = Fixture.user_state({ { id = "u1", label = "Own" } }) }, function(world)
			helpers.assert_true(starting(world.menu(), CLONE) ~= nil)
			world.state.llm_active_profile = "u1"
			helpers.assert_eq(starting(world.menu(), CLONE), nil)
		end)
	end)

	helpers.it("reports nothing when the automatic profile switch is saved", function()
		run(nil, function(world)
			helpers.assert_eq(starting(world.menu(), AUTO).action(), true)
			helpers.assert_eq(world.messages("error"), {})
		end)
	end)

	helpers.it("lists only the mapping row while no application is mapped", function()
		run(nil, function(world)
			local items = assert(world.row(world.menu(), PER_APP)).items
			helpers.assert_eq(#items, 1)
			helpers.assert_eq(items[1].label, "t:menu.profiles.override_active_app_with_current")
		end)
	end)
end)

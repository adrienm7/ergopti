--- tests/unit/ai/ui/menu/profiles/test_manager_owed_rollback.lua

--- ==============================================================================
--- MODULE: Profile Menu While A Rollback Is Still Owed
--- DESCRIPTION:
--- A candidate whose activation left runtime compensation pending keeps the
--- registry for itself: every row of the profile menu then refuses, and nothing
--- is written, saved, selected or opened until the compensation settles.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local CREATE = "t:menu.profiles.create_profile"

--- Builds a menu whose last creation left a rollback owed to the model switcher.
--- @param scenario function Receives the world and the switcher answer box.
local function owed(scenario)
	local state = { llm_active_profile = "basic", llm_num_predictions = 1,
		llm_user_profiles = { { id = "u1", label = "Own" } }, llm_profile_shortcuts = {},
		llm_model = "m", llm_app_profile_overrides = "" }
	Fixture.run({ state = state }, function(world)
		local box = { settled = true }
		world.deps.settle_llm_switcher_recovery = function() return box.settled end
		world.plan.set_llm_profile = { function()
			box.settled = false
			return false, nil, { recovery_pending = true, persistence_touched = true }
		end }
		world.plan.editor_open = { function(_, save) save({ id = "n1", label = "New" }) end }
		world.row(world.menu(), CREATE).action()
		world.fire()
		helpers.assert_eq(#world.state.llm_user_profiles, 2, "the candidate is retained")
		world.journal = {}
		scenario(world, box)
	end)
end

--- Clicks every row of a menu and of its submenus.
--- @param rows table
--- @param refused table Receives the label and answer of each row that acted.
local function click_all(rows, refused)
	for _, entry in ipairs(rows) do
		if entry.action and not entry.disabled then
			refused[#refused + 1] = { entry.label, entry.action() == true }
		end
		if entry.items then click_all(entry.items, refused) end
	end
end

helpers.describe("profile menu while a rollback is owed", function()
	helpers.it("refuses every row and touches nothing", function()
		owed(function(world)
			local editors, timers, selected = #world.editor, #world.timers, world.state.llm_active_profile
			local clicked = {}
			click_all(world.menu(), clicked)
			helpers.assert_true(#clicked >= 6, "the menu offers its rows")
			for _, answer in ipairs(clicked) do
				helpers.assert_eq(answer[2], false, answer[1])
			end
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(#world.editor, editors)
			helpers.assert_eq(#world.timers, timers)
			helpers.assert_eq(world.state.llm_active_profile, selected)
			helpers.assert_eq(#world.state.llm_user_profiles, 2)
		end)
	end)

	helpers.it("accepts a selection again once the switcher settles", function()
		owed(function(world, box)
			box.settled = true
			local own = world.child("Own", "t:menu.profiles.use_profile")
			helpers.assert_eq(own.action(), true)
			helpers.assert_eq(world.state.llm_active_profile, "u1")
			helpers.assert_eq(#world.state.llm_user_profiles, 1, "the refused candidate is gone first")
		end)
	end)
end)

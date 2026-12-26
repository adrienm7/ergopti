--- tests/unit/ai/ui/menu/profiles/test_manager_odd_inputs.lua

--- ==============================================================================
--- MODULE: Profile Manager Odd Inputs
--- DESCRIPTION:
--- A missing editor module, a scheduler without a handle, a missing save owner,
--- damaged identities and payloads, and an absent selection each have one
--- defined outcome.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run
local CREATE, CLONE = "t:menu.profiles.create_profile", "t:menu.profiles.clone_builtin"
local DELETE = "t:menu.profiles.delete_profile"
local EDITOR = "ai.ui.prompt_editor"

local function own(id)
	return Fixture.user_state({ { id = id, label = "Own" } })
end

local function opened(world, label)
	local save
	world.plan.editor_open = { function(_, given) save = given end }
	world.row(world.menu(), label).action()
	world.fire()
	world.journal = {}
	return save
end

local function contains(list, value)
	for _, entry in ipairs(list) do
		if entry == value then return true end
	end
	return false
end

--- Runs a scenario whose prompt editor module cannot be loaded.
local function without_editor(scenario)
	local preload = package.preload[EDITOR]
	local ok, err = pcall(run, { deps = function()
		package.loaded[EDITOR] = nil
		package.preload[EDITOR] = function() error("no web view", 0) end
	end }, scenario)
	package.preload[EDITOR] = preload
	if not ok then error(err, 0) end
end

helpers.describe("missing ports", function()
	helpers.it("stays idle and opens nothing when the editor cannot be loaded", function()
		without_editor(function(world)
			helpers.assert_eq(world.manager.scope_idle(), true)
			helpers.assert_eq(world.row(world.menu(), CREATE).action(), false)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("observes no timer when the scheduler hands out no handle", function()
		for _, mode in ipairs({ "none", "raise" }) do
			run(nil, function(world)
				local observed = 0
				package.loaded["core.events.timer_scheduler"].onSettled = function()
					observed = observed + 1
					return true
				end
				world.plan.timer_after = { function()
					if mode == "raise" then error("no timer", 0) end
					return nil, true
				end }
				helpers.assert_eq(world.row(world.menu(), CREATE).action(), false, mode)
				helpers.assert_eq(observed, 0, mode)
			end)
		end
	end)

	helpers.it("logs under the profile menu's own module name", function()
		run(nil, function(world)
			world.plan.set_llm_profile = { "false" }
			world.row(world.menu(), CLONE).action()
			helpers.assert_eq(world.logs[#world.logs].module, "menu_llm.profiles")
		end)
	end)

	helpers.it("keeps a candidate's preferences owed without a save owner", function()
		run(nil, function(world)
			local save = opened(world, CREATE)
			world.plan.set_llm_profile = { function()
				return false, nil, { persistence_touched = true }
			end }
			world.deps.save_prefs = nil
			helpers.assert_eq(save({ id = "n1", label = "N" }), false)
			local errors = world.messages("error")
			helpers.assert_true(contains(errors,
				"Profile candidate preference rollback refused because its callback is unavailable."))
			helpers.assert_true(contains(errors, "Profile candidate rollback remains pending at: preferences."))
		end)
	end)

	helpers.it("refuses a deletion that nothing can save", function()
		run({ state = own("u1") }, function(world)
			world.deps.save_prefs = nil
			helpers.assert_eq(world.child("Own", DELETE).action(), false)
			helpers.assert_true(contains(world.messages("error"),
				"Profile deletion preference commit refused because its callback is unavailable."))
			helpers.assert_eq(#world.state.llm_user_profiles, 1)
		end)
	end)
end)

helpers.describe("damaged values", function()
	helpers.it("deletes nothing for a profile without a usable identity", function()
		for _, case in ipairs({ { id = nil }, { id = "" }, { id = 7 } }) do
			run({ state = own(case.id) }, function(world)
				helpers.assert_eq(world.child("Own", DELETE).action(), false, tostring(case.id))
				helpers.assert_eq(world.journal, {})
				helpers.assert_eq(#world.state.llm_user_profiles, 1)
			end)
		end
	end)

	helpers.it("ignores an editor payload that is no table, without an error", function()
		for _, label in ipairs({ CREATE, CLONE }) do
			run(nil, function(world)
				local save = opened(world, label)
				helpers.assert_eq(save("text"), false, label)
				helpers.assert_eq(world.journal, {})
				helpers.assert_eq(world.messages("error"), {}, label)
			end)
		end
	end)

	helpers.it("titles the menu with the default profile when none is stored", function()
		run(nil, function(world)
			world.state.llm_active_profile = nil
			helpers.assert_eq(world.manager.get_menu_item().label, "Profile: Basic 2")
		end)
	end)

	helpers.it("keeps the other rows when the stored overrides are unreadable", function()
		run({ state = Fixture.user_state({}, { llm_app_profile_overrides = "v1:!!" }) }, function(world)
			helpers.assert_true(world.row(world.menu(), CREATE) ~= nil)
		end)
	end)
end)

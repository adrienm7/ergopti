--- tests/unit/ai/ui/menu/profiles/test_manager_rollback_diagnostics.lua

--- ==============================================================================
--- MODULE: Profile Rollback Diagnostics And Fences
--- DESCRIPTION:
--- Every rollback step names itself when it refuses, tells the runtime with the
--- prior state already published, restores that state after the runtime changed
--- it, and lets nothing re-enter while a boundary is running.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run
local CREATE = "t:menu.profiles.create_profile"
local EDIT = "t:menu.profiles.edit_profile"

local function stored(active)
	return Fixture.user_state({ { id = "u1", label = "Own" }, { id = "u2", label = "Two" } },
		{ llm_active_profile = active or "basic", llm_num_predictions = 1 })
end

--- Creates a candidate through the deferred editor and reports the save receipt.
local function create(world, candidate)
	world.plan.editor_open = { function(_, save) world.saved = save(candidate) end }
	world.row(world.menu(), CREATE).action()
	world.fire()
	return world.saved
end

--- Opens the editor of the first stored profile and returns its save.
local function edit(world)
	local save
	world.plan.editor_open = { function(_, given) save = given end }
	world.child("Own", EDIT).action()
	world.fire()
	world.journal = {}
	return save
end

local function refusing(status)
	return function() return false, nil, status end
end

local function logged(world, message)
	for _, line in ipairs(world.messages("error")) do
		if line == message then return true end
	end
	return false
end

--- Scripts one boundary: every call succeeds except the one of the given rank.
local function refuse_call(rank)
	local modes = {}
	for index = 1, rank do modes[index] = index == rank and "false" or "ok" end
	return modes
end

helpers.describe("candidate rollback steps", function()
	helpers.it("name themselves when they refuse", function()
		local both = { persistence_touched = true, menu_touched = true }
		local cases = {
			{ plan = { set_user_profiles = refuse_call(2) },
				message = "Profile candidate registry rollback refused: false." },
			{ plan = { save_prefs = { "false" } }, status = both,
				message = "Profile candidate preference rollback refused: false." },
			{ plan = { set_user_profiles = refuse_call(3) }, status = both,
				message = "Profile candidate post-preference registry reassertion refused: false." },
			{ plan = { update_menu = { "false" } }, status = both,
				message = "Profile candidate menu rollback refused: false." },
			{ plan = { set_user_profiles = refuse_call(4) }, status = both,
				message = "Profile candidate post-menu registry reassertion refused: false." },
			{ plan = { set_user_profiles = refuse_call(3) },
				message = "Profile candidate final registry reassertion refused: false." },
		}
		for _, case in ipairs(cases) do
			run(nil, function(world)
				for name, modes in pairs(case.plan) do world.plan[name] = modes end
				world.plan.set_llm_profile = { refusing(case.status) }
				helpers.assert_eq(create(world, { id = "n1", label = "N" }), false)
				helpers.assert_true(logged(world, case.message), case.message)
			end)
		end
	end)

	helpers.it("publish the prior registry before and after telling the runtime", function()
		run({ state = stored() }, function(world)
			local original, seen = world.state.llm_user_profiles, {}
			local function replacing()
				seen[#seen + 1] = world.state.llm_user_profiles == original
				world.state.llm_user_profiles = {}
				return true
			end
			world.plan.set_user_profiles = { "ok", replacing, replacing, replacing, replacing }
			world.plan.set_llm_profile = { refusing({ persistence_touched = true, menu_touched = true }) }
			helpers.assert_eq(create(world, { id = "n1", label = "N" }), false)
			helpers.assert_eq(seen, { true, true, true, true })
			helpers.assert_true(world.state.llm_user_profiles == original)
		end)
	end)

	helpers.it("leave the switcher alone when the selection owes it nothing", function()
		run(nil, function(world)
			local settled = true
			world.deps.settle_llm_switcher_recovery = function() return settled end
			world.plan.set_llm_profile = { function()
				settled = false
				return false
			end }
			helpers.assert_eq(create(world, { id = "n1", label = "N" }), false)
			helpers.assert_eq(world.messages("info"), { "Uncommitted profile candidate 'n1' rolled back." })
		end)
	end)

	helpers.it("ask a settled switcher only once", function()
		run(nil, function(world)
			local settled = true
			world.deps.settle_llm_switcher_recovery = function() return settled end
			world.plan.set_llm_profile = { function()
				settled = false
				return false, nil, { recovery_pending = true }
			end }
			create(world, { id = "n1", label = "N" })
			local settle = world.deps.settle_profile_candidate_recovery
			settled = true
			world.plan.set_user_profiles = { "false" }
			helpers.assert_eq(settle(), false)
			settled = false
			helpers.assert_eq(settle(), true)
		end)
	end)
end)

helpers.describe("edit rollback steps", function()
	helpers.it("name themselves when they refuse", function()
		local cases = {
			{ first = "set_active_profile", plan = { "false" }, other = "set_user_profiles",
				modes = refuse_call(2), message = "Profile edit rollback registry refused: false." },
			{ first = "save_prefs", plan = { "false" }, other = "set_active_profile", modes = refuse_call(2),
				message = "Profile edit rollback active profile refused: false." },
			{ first = "save_prefs", plan = { "false", "false" },
				message = "Profile edit preference rollback refused: false." },
			{ first = "save_prefs", plan = { "false" }, other = "set_user_profiles", modes = refuse_call(3),
				message = "Profile edit post-preference rollback registry refused: false." },
			{ first = "update_menu", plan = { "false", "false" },
				message = "Profile edit menu rollback refused: false." },
			{ first = "update_menu", plan = { "false" }, other = "set_user_profiles", modes = refuse_call(4),
				message = "Profile edit post-menu rollback registry refused: false." },
		}
		for _, case in ipairs(cases) do
			run({ state = stored("u2") }, function(world)
				local save = edit(world)
				world.plan[case.first] = case.plan
				if case.other then world.plan[case.other] = case.modes end
				helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
				helpers.assert_true(logged(world, case.message), case.message)
			end)
		end
	end)

	helpers.it("publish the prior registry and selection before and after the runtime", function()
		run({ state = stored("u2") }, function(world)
			local save = edit(world)
			local original, seen = world.state.llm_user_profiles, {}
			local function replacing()
				seen[#seen + 1] = world.state.llm_user_profiles == original
					and world.state.llm_active_profile == "u2"
				world.state.llm_user_profiles, world.state.llm_active_profile = {}, "raw"
				return true
			end
			world.plan.set_user_profiles = { "ok", replacing }
			world.plan.set_active_profile = { "false" }
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			helpers.assert_eq(seen, { true })
			helpers.assert_true(world.state.llm_user_profiles == original)
			helpers.assert_eq(world.state.llm_active_profile, "u2")
		end)
	end)
end)

helpers.describe("edit fences", function()
	helpers.it("hold before the first boundary runs", function()
		run({ state = stored("u2") }, function(world)
			local save = edit(world)
			local inner
			world.deps.settle_llm_switcher_recovery = function()
				inner = { world.deps.settle_profile_edit_recovery(), world.manager.scope_idle() }
				return true
			end
			helpers.assert_eq(save({ id = "u1", label = "Better" }), true)
			helpers.assert_eq(inner, { false, false })
		end)
	end)

	helpers.it("refuse a recovery while the retried rollback is running", function()
		run({ state = stored("u2") }, function(world)
			local save = edit(world)
			world.plan.save_prefs = { "false", "false" }
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			local inner
			world.plan.save_prefs = { function()
				inner = world.deps.settle_profile_edit_recovery()
				return true
			end }
			world.journal = {}
			helpers.assert_eq(world.deps.settle_profile_edit_recovery(), true)
			helpers.assert_eq(inner, false)
			helpers.assert_eq(world.journal, { "set_user_profiles:2", "set_active_profile:u2", "save_prefs",
				"set_user_profiles:2", "set_active_profile:u2" })
		end)
	end)

	helpers.it("end once a raising transaction has been refused", function()
		run({ state = stored("u2") }, function(world)
			local save = edit(world)
			world.state.llm_active_profile = nil
			setmetatable(world.state, { __index = function(_, key)
				if key == "llm_active_profile" then error("state is gone", 0) end
				return nil
			end })
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			helpers.assert_eq(world.journal, {})
			local errors = world.messages("error")
			helpers.assert_true(errors[#errors]:find("Profile edit transaction raised: state is gone", 1, true) == 1)
			helpers.assert_eq(world.deps.settle_profile_edit_recovery(), true)
			setmetatable(world.state, nil)
			helpers.assert_eq(world.manager.scope_idle(), true)
		end)
	end)
end)

helpers.describe("edit saves without a usable profile", function()
	helpers.it("refuses them without touching anything", function()
		for _, value in ipairs({ 5, "text", false }) do
			run({ state = stored() }, function(world)
				local save = edit(world)
				helpers.assert_eq(save(value), false)
				helpers.assert_eq(world.journal, {})
				helpers.assert_eq(world.messages("error"), {})
			end)
		end
	end)

	helpers.it("refuses a changed identity", function()
		local cases = {
			{ stored = "u1", saved = "u9" },
			{ stored = "u1", saved = nil },
			{ stored = 7, saved = 7 },
		}
		for _, case in ipairs(cases) do
			local state = Fixture.user_state({ { id = case.stored, label = "Own" } })
			run({ state = state }, function(world)
				local save = edit(world)
				helpers.assert_eq(save({ id = case.saved, label = "Better" }), false)
				helpers.assert_eq(world.journal, {})
				helpers.assert_eq(world.messages("error"),
					{ "Profile edit refused because its identity changed." })
			end)
		end
	end)
end)

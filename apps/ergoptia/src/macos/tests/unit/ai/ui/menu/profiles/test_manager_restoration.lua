--- tests/unit/ai/ui/menu/profiles/test_manager_restoration.lua

--- ==============================================================================
--- MODULE: Profile Restoration Contract
--- DESCRIPTION:
--- A rollback hands the runtime the exact prior profiles and selection even when
--- a boundary damaged them in place, saves or redraws only what is still owed,
--- and an edit replaces exactly the profile it opened.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run
local CREATE = "t:menu.profiles.create_profile"
local EDIT, DELETE = "t:menu.profiles.edit_profile", "t:menu.profiles.delete_profile"

local function stored(active)
	return Fixture.user_state({ { id = "u1", label = "Own" }, { id = "u2", label = "Two" } },
		{ llm_active_profile = active or "basic" })
end

local function opened(world, action)
	local save
	world.plan.editor_open = { function(_, given) save = given end }
	action()
	world.fire()
	world.journal = {}
	return save
end

local function edit_save(world)
	return opened(world, world.child("Own", EDIT).action)
end

--- Records the first label the runtime receives, then damages it in place.
local function damaging(seen)
	return function(profiles)
		seen[#seen + 1] = profiles[1].label
		profiles[1].label = "damaged"
		return true
	end
end

local function contains(list, value)
	for _, entry in ipairs(list) do
		if entry == value then return true end
	end
	return false
end

helpers.describe("rollback over damaged tables", function()
	helpers.it("repairs the registry around each candidate reassertion", function()
		run({ state = stored() }, function(world)
			local original, seen = world.state.llm_user_profiles, {}
			local save = opened(world, world.row(world.menu(), CREATE).action)
			world.plan.set_user_profiles = { "ok", damaging(seen), damaging(seen) }
			world.plan.set_llm_profile = { function()
				original[1].label = "edited"
				return false
			end }
			helpers.assert_eq(save({ id = "n1", label = "N" }), false)
			helpers.assert_eq(seen, { "Own", "Own" })
			helpers.assert_eq(original[1].label, "Own")
		end)
	end)

	helpers.it("repairs registry and selection around each edit reassertion", function()
		run({ state = stored("u2") }, function(world)
			local save = edit_save(world)
			local original, seen, context = world.state.llm_user_profiles, {}, nil
			local rollback = damaging(seen)
			world.plan.set_user_profiles = { "ok", function(profiles)
				context = { world.state.llm_user_profiles == original, world.state.llm_active_profile }
				return rollback(profiles)
			end, rollback }
			world.plan.save_prefs = { function()
				original[1].label = "edited"
				world.state.llm_active_profile = "raw"
				return false
			end }
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			helpers.assert_eq(context, { true, "u2" })
			helpers.assert_eq(seen, { "Own", "Own" })
			helpers.assert_eq(original[1].label, "Own")
		end)
	end)

	helpers.it("saves the deletion rollback under the prior selection", function()
		run({ state = stored("u2") }, function(world)
			local during
			world.plan.save_prefs = {
				function()
					world.state.llm_active_profile = "raw"
					return false
				end,
				function()
					during = world.state.llm_active_profile
					return true
				end,
			}
			helpers.assert_eq(world.child("Own", DELETE).action(), false)
			helpers.assert_eq(during, "u2")
		end)
	end)
end)

helpers.describe("edit rollback debts already paid", function()
	helpers.it("saves no preferences again once their rollback succeeded", function()
		run({ state = stored() }, function(world)
			local save = edit_save(world)
			world.plan.update_menu = { "false", "false" }
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			world.journal = {}
			helpers.assert_eq(world.deps.settle_profile_edit_recovery(), true)
			helpers.assert_true(contains(world.journal, "update_menu"))
			helpers.assert_true(not contains(world.journal, "save_prefs"))
		end)
	end)

	helpers.it("redraws no menu again once its rollback succeeded", function()
		run({ state = stored() }, function(world)
			local save = edit_save(world)
			world.plan.update_menu = { "false" }
			world.plan.set_user_profiles = { "ok", "ok", "ok", "false" }
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			world.journal = {}
			helpers.assert_eq(world.deps.settle_profile_edit_recovery(), true)
			helpers.assert_eq(world.journal, { "set_user_profiles:2", "set_active_profile:basic" })
		end)
	end)
end)

helpers.describe("the profile an edit replaces", function()
	helpers.it("replaces only the opened profile", function()
		run({ state = stored() }, function(world)
			local save = edit_save(world)
			local other = world.state.llm_user_profiles[2]
			helpers.assert_eq(save({ id = "u1", label = "Better" }), true)
			helpers.assert_eq(world.state.llm_user_profiles[1].label, "Better")
			helpers.assert_true(world.state.llm_user_profiles[2] == other)
		end)
	end)

	helpers.it("refuses an edit of a profile no longer stored", function()
		run({ state = stored() }, function(world)
			local save = edit_save(world)
			local kept = { world.state.llm_user_profiles[2] }
			world.state.llm_user_profiles = kept
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			helpers.assert_eq(world.journal, {})
			helpers.assert_true(world.state.llm_user_profiles == kept)
			helpers.assert_eq(#world.notified, 0)
		end)
	end)

	helpers.it("refuses quietly once the registry is gone", function()
		run({ state = stored() }, function(world)
			local save = edit_save(world)
			world.state.llm_user_profiles = nil
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			helpers.assert_eq(world.messages("error"), {})
		end)
	end)

	helpers.it("publishes the default selection when none is stored", function()
		run({ state = stored() }, function(world)
			local save = edit_save(world)
			world.state.llm_active_profile = nil
			helpers.assert_eq(save({ id = "u1", label = "Better" }), true)
			helpers.assert_eq(world.journal[2], "set_active_profile:basic")
		end)
	end)
end)

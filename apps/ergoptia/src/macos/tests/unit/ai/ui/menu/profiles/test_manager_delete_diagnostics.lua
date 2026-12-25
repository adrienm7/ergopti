--- tests/unit/ai/ui/menu/profiles/test_manager_delete_diagnostics.lua

--- ==============================================================================
--- MODULE: Profile Deletion Diagnostics
--- DESCRIPTION:
--- Each step of a deletion and of its rollback names itself when it refuses, and
--- the prior registry and selection are restored after a boundary changed them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run
local DELETE = "t:menu.profiles.delete_profile"

local function stored(active)
	return Fixture.user_state({ { id = "u1", label = "Own" }, { id = "u2", label = "Two" } },
		{ llm_active_profile = active or "basic", llm_num_predictions = 1 })
end

local function delete(world) return world.child("Own", DELETE).action() end

local function logged(world, message)
	for _, line in ipairs(world.messages("error")) do
		if line:find(message, 1, true) == 1 then return true end
	end
	return false
end

--- A selection that also hands out an intent lease when asked for one.
local function leasing(world, cancel)
	return function(pid, opts)
		world.state.llm_active_profile = pid
		if not opts.defer_intent then return true end
		return true, { commit = function() return true end, cancel = cancel or function() return true end }
	end
end

helpers.describe("profile deletion step names", function()
	helpers.it("names the publication step that refused", function()
		local cases = {
			{ port = "set_user_profiles", step = "runtime registry",
				message = "Profile registry runtime publication refused: false." },
			{ port = "lease_publish", step = "shortcut preference",
				message = "Profile shortcut preference publication refused: false." },
			{ port = "save_prefs", step = "preferences",
				message = "Profile deletion preference commit refused: false." },
			{ port = "update_menu", step = "menu",
				message = "Profile deletion menu publication refused: false." },
			{ port = "lease_commit", step = "shortcut release",
				message = "Profile shortcut native release refused: false." },
		}
		for _, case in ipairs(cases) do
			run({ state = stored() }, function(world)
				world.plan[case.port] = { "false" }
				helpers.assert_eq(delete(world), false, case.step)
				helpers.assert_true(logged(world, case.message), case.message)
				helpers.assert_true(logged(world, "Profile deletion failed at '" .. case.step .. "'"), case.step)
			end)
		end
	end)

	helpers.it("names the rollback step that refused", function()
		local cases = {
			{ plan = { save_prefs = { "false" }, set_user_profiles = { "ok", "false" } },
				message = "Profile registry runtime rollback refused: false." },
			{ plan = { save_prefs = { "false" }, lease_restore = { "false" } },
				message = "Profile shortcut native rollback refused: false." },
			{ plan = { save_prefs = { "false", "false" } },
				message = "Profile deletion preference rollback refused: false." },
			{ plan = { save_prefs = { "false" }, set_user_profiles = { "ok", "ok", "false" } },
				message = "Profile registry rollback reassertion refused: false." },
			{ plan = { save_prefs = { "false" }, lease_restore = { "ok", "false" } },
				message = "Profile shortcut rollback reassertion refused: false." },
			{ plan = { save_prefs = { "false" }, lease_finish_rollback = { "false" } },
				message = "Profile shortcut rollback fence release refused: false." },
		}
		for _, case in ipairs(cases) do
			run({ state = stored() }, function(world)
				for name, modes in pairs(case.plan) do world.plan[name] = modes end
				helpers.assert_eq(delete(world), false)
				helpers.assert_true(logged(world, case.message), case.message)
			end)
		end
	end)

	helpers.it("names a refused intent cancellation", function()
		run({ state = stored("u1") }, function(world)
			local selection = leasing(world, function() return false end)
			world.plan.set_llm_profile = { selection, selection, selection }
			world.plan.save_prefs = { "false" }
			helpers.assert_eq(delete(world), false)
			helpers.assert_true(logged(world, "Profile deletion intent cancellation refused: false."))
		end)
	end)

	helpers.it("refuses a shortcut owner that hands out no lease", function()
		run({ state = stored() }, function(world)
			world.plan.shortcut_lease = { function() return nil end }
			helpers.assert_eq(delete(world), false)
			helpers.assert_true(logged(world, "Profile deletion could not acquire the exact shortcut lease: nil."))
			helpers.assert_eq(#world.state.llm_user_profiles, 2)
		end)
	end)
end)

helpers.describe("profile deletion rollback state", function()
	helpers.it("restores the registry and selection that a boundary replaced", function()
		run({ state = stored("u2") }, function(world)
			local original = world.state.llm_user_profiles
			local function replacing()
				world.state.llm_user_profiles, world.state.llm_active_profile = {}, "raw"
				return true
			end
			world.plan.save_prefs = { "false", replacing }
			helpers.assert_eq(delete(world), false)
			helpers.assert_true(world.state.llm_user_profiles == original)
			helpers.assert_eq(world.state.llm_active_profile, "u2")
		end)
	end)

	helpers.it("shows the rollback boundaries the registry they restore", function()
		run({ state = stored() }, function(world)
			local original, seen = world.state.llm_user_profiles, {}
			local function looking() seen[#seen + 1] = world.state.llm_user_profiles == original; return true end
			world.plan.set_user_profiles = { "ok", looking, looking }
			world.plan.save_prefs = { "false" }
			helpers.assert_eq(delete(world), false)
			helpers.assert_eq(seen, { true, true })
		end)
	end)
end)

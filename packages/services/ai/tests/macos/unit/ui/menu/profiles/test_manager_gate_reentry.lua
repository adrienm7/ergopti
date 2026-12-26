--- tests/unit/ai/ui/menu/profiles/test_manager_gate_reentry.lua

--- ==============================================================================
--- MODULE: Profile Recovery Gates Under Re-entry
--- DESCRIPTION:
--- Each profile mutation asks its recovery gates at the moment it mutates, not
--- only when its menu row was drawn: a gate that refuses once ends that step, a
--- missing gate lets it pass, and a rollback left owed is retried first.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run
local CREATE, CLONE = "t:menu.profiles.create_profile", "t:menu.profiles.clone_builtin"
local EDIT, DELETE = "t:menu.profiles.edit_profile", "t:menu.profiles.delete_profile"
local USE = "t:menu.profiles.use_profile"
local SHORTCUT = "t:menu.profiles.shortcut_prefix"

local function stored()
	return Fixture.user_state({ { id = "u1", label = "Own" }, { id = "u2", label = "Two" } })
end

--- Opens one editor and returns the save it was handed.
local function opened(world, action)
	local save
	world.plan.editor_open = { function(_, given) save = given end }
	action()
	world.fire()
	world.journal = {}
	return save
end

local function create_save(world)
	return opened(world, world.row(world.menu(), CREATE).action)
end

local function edit_save(world)
	return opened(world, world.child("Own", EDIT).action)
end

--- Makes the switcher gate refuse exactly the calls for which `refuses` is true.
local function switcher_gate(world, refuses)
	local calls = 0
	world.deps.settle_llm_switcher_recovery = function()
		calls = calls + 1
		return not refuses(calls)
	end
end

local function only_first(call) return call == 1 end
local function after_first(call) return call > 1 end

helpers.describe("a gate that refuses at one step of a save", function()
	helpers.it("ends a creation at its first gate even if the next would pass", function()
		run(nil, function(world)
			local save = create_save(world)
			switcher_gate(world, only_first)
			helpers.assert_eq(save({ id = "n1", label = "N" }), false)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(#world.state.llm_user_profiles, 0)
		end)
	end)

	helpers.it("publishes no candidate when its own gate refuses", function()
		run(nil, function(world)
			local save = create_save(world)
			switcher_gate(world, after_first)
			helpers.assert_eq(save({ id = "n1", label = "N" }), false)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(#world.state.llm_user_profiles, 0)
			helpers.assert_eq(#world.notified, 0)
		end)
	end)

	helpers.it("ends an edit and a clone edit at their first gate", function()
		run({ state = stored() }, function(world)
			local save = edit_save(world)
			switcher_gate(world, only_first)
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			helpers.assert_eq(world.journal, {})
		end)
		run(nil, function(world)
			local save = opened(world, world.row(world.menu(), CLONE).action)
			local id = world.state.llm_user_profiles[1].id
			switcher_gate(world, only_first)
			helpers.assert_eq(save({ id = id, label = "Better" }), false)
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("ends a clone edit while an edit rollback gate refuses", function()
		run(nil, function(world)
			local save = opened(world, world.row(world.menu(), CLONE).action)
			local id = world.state.llm_user_profiles[1].id
			world.deps.settle_profile_edit_recovery = function() return false end
			helpers.assert_eq(save({ id = id, label = "Better" }), false)
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("publishes no edit when the gate inside the transaction refuses", function()
		run({ state = stored() }, function(world)
			local save = edit_save(world)
			switcher_gate(world, after_first)
			helpers.assert_eq(save({ id = "u1", label = "Better" }), false)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(#world.notified, 0)
		end)
	end)

	helpers.it("lets a candidate's own selection pass the candidate gate", function()
		run(nil, function(world)
			local save = create_save(world)
			world.plan.set_user_profiles = { function()
				world.deps.settle_profile_candidate_recovery = function() return false end
				return true
			end }
			helpers.assert_eq(save({ id = "n1", label = "N" }), true)
			helpers.assert_eq(world.selected.pid, "n1")
		end)
	end)
end)

helpers.describe("recovery gates that are absent or appear late", function()
	helpers.it("lets a selection pass when no gate is installed", function()
		run({ state = stored() }, function(world)
			world.deps.settle_profile_delete_recovery = nil
			world.deps.settle_profile_candidate_recovery = nil
			world.deps.settle_profile_edit_recovery = nil
			helpers.assert_eq(world.child("Own", USE).action(), true)
			helpers.assert_eq(world.state.llm_active_profile, "u1")
			helpers.assert_eq(world.messages("error"), {})
		end)
	end)

	helpers.it("retries an owed edit rollback before replacing another profile", function()
		run({ state = stored() }, function(world)
			local save = edit_save(world)
			world.plan.save_prefs = { "false", "false", "false" }
			helpers.assert_eq(save({ id = "u1", label = "A" }), false)
			world.deps.settle_profile_edit_recovery = nil
			world.journal = {}
			helpers.assert_eq(save({ id = "u1", label = "B" }), false)
			helpers.assert_eq(world.journal, { "set_user_profiles:2", "set_active_profile:basic",
				"save_prefs", "set_user_profiles:2", "set_active_profile:basic" })
			helpers.assert_eq(world.state.llm_user_profiles[1].label, "Own")
		end)
	end)

	helpers.it("retries an owed deletion rollback before deleting again", function()
		run({ state = stored() }, function(world)
			world.plan.save_prefs = { "false", "false", "false" }
			helpers.assert_eq(world.child("Own", DELETE).action(), false)
			world.deps.settle_profile_delete_recovery = nil
			helpers.assert_eq(world.child("Own", DELETE).action(), false)
			helpers.assert_eq(#world.leases, 1, "no second deletion starts over the debt")
			helpers.assert_eq(#world.state.llm_user_profiles, 2)
		end)
	end)

	helpers.it("binds no shortcut from a row drawn before a pause", function()
		run({ state = stored() }, function(world)
			local action = world.child("Own", SHORTCUT).action
			-- The row's own readiness check reads the pause twice and still sees
			-- it running; the pause lands before the command reads it.
			local reads = 0
			world.deps.script_control = { is_paused = function()
				reads = reads + 1
				return reads > 2
			end }
			helpers.assert_eq(action(), false)
			helpers.assert_eq(#world.shortcut_prompts, 0)
		end)
	end)
end)

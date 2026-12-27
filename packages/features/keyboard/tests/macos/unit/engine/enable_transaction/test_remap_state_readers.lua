--- tests/unit/keyboard/engine/enable_transaction/test_remap_state_readers.lua

--- ==============================================================================
--- MODULE: Remap State Readers
--- DESCRIPTION:
--- What the menu, the diagnostics and the input callbacks read about « Ergopti
--- uses Karabiner » from memory: the switch, the guardian, the lease and whether
--- the rules are in force. An unreadable lease never reads as a working one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

--- Replaces what the lease controller answers.
--- @param world table Enabled state world.
--- @param answer function Receives the caller's options; returns phase, snapshot.
--- @return table options Every options table a reader passed.
local function answer_status(world, answer)
	local options = {}
	world.lease.status = function(given)
		options[#options + 1] = given or false
		return answer(given)
	end
	return options
end

helpers.describe("the remap state read before the bridge starts", function()
	helpers.it("is off or unknown, and never touches the lease", function()
		World.with_world({ skip_init = true }, function(world)
			local remap = world.remap
			local asked = answer_status(world, function() return "active", { guardian_status = "ready" } end)
			helpers.assert_eq(remap.get_enabled(), false)
			helpers.assert_eq(remap.is_running(), false)
			helpers.assert_eq(remap.guardian_state(), "unknown")
			helpers.assert_eq(remap.lease_phase(), "unknown")
			helpers.assert_eq(remap.rules_in_force(), false)
			helpers.assert_nil(remap.virtual_keyboard_form())
			helpers.assert_eq(remap.owned_runtime_selected(), false)
			helpers.assert_eq(asked, {})
		end)
	end)
end)

helpers.describe("the guardian's state for the diagnostics", function()
	helpers.it("is the native status, and unknown for anything else", function()
		World.with_world({}, function(world)
			local cases = {
				{ "ready", function() return "active", { guardian_status = "ready" } end },
				{ "requires_approval", function() return "idle", { guardian_status = "requires_approval" } end },
				{ "unavailable", function() return "idle", { guardian_status = "unavailable" } end },
				{ "unknown", function() return "idle", { guardian_status = "probing" } end },
				{ "unknown", function() return "idle", {} end },
				{ "unknown", function() return "active", nil end },
				{ "unknown", function() return "active", "ready" end },
				{ "unknown", function() error("controller lost") end },
			}
			for index, case in ipairs(cases) do
				answer_status(world, case[2])
				helpers.assert_eq(world.remap.guardian_state(), case[1], "case " .. index)
			end
		end)
	end)

	helpers.it("is not used while the switch is off, whatever the guardian says", function()
		World.with_world({ initially_enabled = false }, function(world)
			answer_status(world, function() return "active", { guardian_status = "ready" } end)
			helpers.assert_eq(world.remap.guardian_state(), "not_used")
		end)
	end)
end)

helpers.describe("the lease phase and the rules in force", function()
	helpers.it("the phase is read quietly, and an unreadable one is unknown", function()
		World.with_world({}, function(world)
			local asked = answer_status(world, function() return "starting", {} end)
			helpers.assert_eq(world.remap.lease_phase(), "starting")
			helpers.assert_eq(asked, { { before_init = "uninitialized" } })
			answer_status(world, function() return nil end)
			helpers.assert_eq(world.remap.lease_phase(), "unknown")
			answer_status(world, function() error("controller lost") end)
			helpers.assert_eq(world.remap.lease_phase(), "unknown")
		end)
	end)

	helpers.it("the rules are in force only with an active lease or a ready own runtime", function()
		World.with_world({}, function(world)
			local remap = world.remap
			helpers.assert_eq(remap.rules_in_force(), true)
			world.calls.lease_phase = "paused"
			helpers.assert_eq(remap.rules_in_force(), false)
			local state = "ready"
			remap._owned.owner = { status = function() return { state = state, reason = "why", other = 1 } end }
			helpers.assert_eq(remap.owned_runtime_status(), { state = "ready", reason = "why" })
			helpers.assert_eq(remap.rules_in_force(), true, "the own runtime answers for itself")
			state = "admitted"
			world.calls.lease_phase = "active"
			helpers.assert_eq(remap.rules_in_force(), false, "an admitted runtime applies no rule yet")
			remap._owned.owner = nil
			helpers.assert_nil(remap.owned_runtime_status())
		end)
	end)

	helpers.it("the rules are not in force with the switch off or legacy rules in the way", function()
		World.with_world({ initially_enabled = false }, function(world)
			world.calls.lease_phase = "active"
			helpers.assert_eq(world.remap.rules_in_force(), false)
			helpers.assert_eq(world.remap.get_enabled(), false)
		end)
		World.with_world({}, function(world)
			world.calls.lease_phase = "prepared"
			world.calls.deploy_override = function()
				return false, "merge failed", 1, { kind = "legacy_conflicts", count = 1, descriptions = { "Old" },
					conflicts = { { profile_index = 1, rule_index = 1, description = "Old" } } }
			end
			world.remap.regenerate()
			helpers.assert_type(world.remap.legacy_rule_conflicts(), "table")
			world.calls.lease_phase = "active"
			helpers.assert_eq(world.remap.rules_in_force(), false)
		end)
	end)
end)

helpers.describe("what the bridge answers about its keyboard and itself", function()
	helpers.it("the ISO pair arrives swapped through an ISO virtual keyboard", function()
		World.with_world({}, function(world)
			helpers.assert_nil(world.remap.virtual_keyboard_form(), "nothing was deployed yet")
			helpers.assert_eq(world.remap.set_virtual_keyboard_source(function() return "iso" end), true)
			world.calls.lease_phase = "prepared"
			world.remap.regenerate()
			helpers.assert_eq(world.remap.virtual_keyboard_form(), "iso")
		end)
	end)

	helpers.it("the bridge runs until it is asked to stop", function()
		World.with_world({}, function(world)
			helpers.assert_eq(world.remap.is_running(), true)
			world.remap.revoke("quit")
			helpers.assert_eq(world.remap.is_running(), false)
			world.calls.finish_stop(true)
			helpers.assert_eq(world.remap.teardown_local(), true)
			helpers.assert_eq(world.remap.is_running(), false)
		end)
	end)

	helpers.it("a combination's chords are on unless the file turned them off", function()
		World.with_world({}, function(world)
			helpers.assert_eq(world.remap.get_mod_combos_enabled(), true)
		end)
	end)

	helpers.it("the keyboard map reads the navigation layer of the last build", function()
		World.with_world({}, function(world)
			helpers.assert_eq(world.remap.get_nav_layer(), {})
		end)
	end)
end)

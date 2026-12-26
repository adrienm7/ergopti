--- tests/unit/settings/preferences/test_program_binding_debt_mutation.lua

--- ==============================================================================
--- MODULE: Program Binding Retained Debt
--- DESCRIPTION:
--- The transaction works on its own copies of what the native ports hand out,
--- consults no native owner over a source that moved, and stays pending while an
--- inverse is owed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences.program_binding_fixture")

local SOURCE = '[gestures]\ntap_3 = "run_program"\n[gesture_parameters]\ntap_3__run_program = "prior"\n'

helpers.describe("program binding retained debt", function()
	helpers.it("publishes the update it validated, whatever its port does to that table later", function()
		Fixture.run({ source = SOURCE }, function(world)
			local answer = { section = "gesture_parameters", key = "tap_3__run_program", value = "next" }
			world.parameters.action_parameter_update = function() return answer end
			local owner = world.create("tap_3")
			answer.value = "changed behind the owner"
			helpers.assert_eq(owner.apply(), true)
			helpers.assert_eq(world.document().gesture_parameters.tap_3__run_program, "next")
		end)
	end)

	helpers.it("restores the prior assignment of a provider that hands out its own table", function()
		Fixture.run({ source = SOURCE, prefix = "tap_key__" }, function(world)
			local retained = { assignments = { slot_a = "none", slot_b = "none" } }
			world.assignments.slot_a = "none"
			world.on.assignments = function() return retained end
			world.on.publish = function() return false, "disk full" end
			local owner = world.create("tap_key__slot_a")
			helpers.assert_eq(owner.apply(), false)
			helpers.assert_eq(world.assignments, { slot_a = "none", slot_b = "none" })
		end)
	end)

	helpers.it("asks the native owners nothing when a retry finds the file moved", function()
		Fixture.run({ source = SOURCE }, function(world)
			local refusing = true
			world.on["release parameters"] = function(action, token)
				if refusing then return false end
				return action(token)
			end
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			refusing = false
			local snapshots = 0
			world.on.values = function() snapshots = snapshots + 1; return world.values end
			world.on.read = function() return "moved = 1\n", "ok" end
			helpers.assert_eq({ owner.retry_restore(), owner.pending(), snapshots }, { false, true, 0 })
			world.on.read, world.on.values = nil, nil
			helpers.assert_eq({ owner.retry_restore(), owner.pending() }, { true, false })
		end)
	end)

	helpers.it("stays pending while an inverse is owed without any lease", function()
		Fixture.run({ source = SOURCE }, function(world)
			world.on["commit click"] = function() error("native refusal") end
			local owner = world.create("tap_3")
			helpers.assert_eq(owner.apply(), false)
			local settled = owner.retry_restore()
			helpers.assert_eq(owner.pending(), not settled)
		end)
	end)
end)

--- tests/unit/keyboard/engine/guardian_recovery/test_rules_in_force.lua

--- ==============================================================================
--- MODULE: Whether The Karabiner Rules Are In Force
--- DESCRIPTION:
--- The tray names the script chords with the key that runs them now: the right
--- Option key while Ergopti's Karabiner rules are in force (the physical right
--- Command key acts as it), the physical right Command key otherwise.
---
--- ROOT CAUSE ENCODED: the tray named « Option droit + Entrée » whatever the
--- remap's state, so with the rules not in force it showed a chord that does
--- nothing while right Command + Enter paused (v1.1.1, 2026-12-03).
--- ==============================================================================

local helpers = require("tests.helpers")
local with_remap = require("tests.support.guardian_recovery_fixture").with_remap

helpers.describe("Karabiner rules in force (tray chord key)", function()
	helpers.it("are in force with the integration on and Ergopti's own runtime ready", function()
		with_remap({ enabled = true, initial_phase = "active" }, function(remap)
			helpers.assert_eq(remap.lease_phase(), "active")
			helpers.assert_true(remap.rules_in_force() == true)
		end)
	end)

	helpers.it("are not in force until Ergopti's own runtime is ready", function()
		with_remap({ enabled = true, initial_phase = "active" }, function(remap, calls)
			calls.runtime.admitted = false
			helpers.assert_true(remap.rules_in_force() == false)
		end)
	end)

	helpers.it("are not in force with « Ergopti uses Karabiner » off", function()
		with_remap({ enabled = false, initial_phase = "active" }, function(remap)
			helpers.assert_true(remap.get_enabled() == false)
			helpers.assert_true(remap.rules_in_force() == false)
		end)
	end)
end)

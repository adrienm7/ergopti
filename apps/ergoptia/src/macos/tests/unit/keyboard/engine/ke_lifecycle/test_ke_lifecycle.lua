--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_lifecycle.lua

--- ==============================================================================
--- MODULE: Karabiner Lease Status Facade Tests
--- DESCRIPTION:
--- Verifies that status reads derive exclusively from Ergopti's exact lease.
---
--- FEATURES & RATIONALE:
--- 1. Status reads assert zero shell calls, preventing menu construction from
---    silently turning the user's own Karabiner PID into ownership evidence.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads a fresh facade over a controllable in-memory lease phase.
--- @param phase string Controller phase returned by status().
--- @param hs_overrides table|nil Host API overrides.
--- @return table facade
--- @return table hs_stub
local function fresh_lifecycle(phase, hs_overrides)
	package.loaded["keyboard.adapters.karabiner.ke_lifecycle"] = nil
	package.loaded["keyboard.adapters.karabiner.lease_controller"] = {
		status = function() return phase, { phase = phase, token = "a" } end,
	}
	package.loaded["core.ui.engine.notifications"] = { notify = function() end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }

	local facade = helpers.load_with_stubs("keyboard.adapters.karabiner.ke_lifecycle", hs_overrides)
	local hs_stub = _G.hs
	hs_stub.__reset()
	return facade, hs_stub
end





-- =======================================
-- =======================================
-- ======= 1/ Lease-Derived Status =======
-- =======================================
-- =======================================

helpers.describe("KELifecycle status is exact-lease state, not process state", function()
	helpers.it("reports active without spawning any shell probe", function()
		local KE, hs_stub = fresh_lifecycle("active")

		helpers.assert_eq(KE.is_remapping_active(), true)
		helpers.assert_eq(KE.is_bridge_running(), true)
		helpers.assert_eq(KE.is_priming(), false)
		helpers.assert_eq(#hs_stub.__exec_calls, 0,
			"ordinary status reads must not probe shared Karabiner processes")
	end)

	helpers.it("distinguishes starting, paused and idle phases in memory", function()
		local starting = fresh_lifecycle("starting")
		helpers.assert_eq(starting.is_priming(), true)
		helpers.assert_eq(starting.is_remapping_active(), false)

		local paused = fresh_lifecycle("paused")
		helpers.assert_eq(paused.is_bridge_running(), true)
		helpers.assert_eq(paused.is_remapping_active(), false)

		local idle = fresh_lifecycle("idle")
		helpers.assert_eq(idle.is_bridge_running(), false)
	end)
end)


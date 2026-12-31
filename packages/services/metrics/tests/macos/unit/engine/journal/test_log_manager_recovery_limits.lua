--- tests/unit/metrics/engine/journal/test_log_manager_recovery_limits.lua

--- ==============================================================================
--- MODULE: Recovery Limit Tests
--- DESCRIPTION:
--- How long one slice of the statistics rebuild may keep the main thread.
---
--- FEATURES & RATIONALE:
--- 1. A slice that outlives its budget freezes the keyboard while the user types;
---    one that ends too early never finishes the statistics.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local BUDGET_NS = 8000000

--- A rebuild whose snapshot copy works for the given time, then offers to rest.
local function copying_for(spent_ns)
	return function(world)
		World.outdated(world)
		package.loaded["metrics.engine.reader.rebuild_snapshot"].open = function(_, _, _, _, offer_rest)
			world.clock = world.clock + spent_ns
			offer_rest()
			return nil, "end of the case"
		end
	end
end





-- =========================
-- =========================
-- ======= 1/ Budget =======
-- =========================
-- =========================

helpers.describe("the time one slice may take", function()
	for _, case in ipairs({ { BUDGET_NS - 1, false }, { BUDGET_NS, true } }) do
		helpers.it("gives the thread back after " .. case[1] .. " ns: " .. tostring(case[2]), function()
			World.with(copying_for(case[1]), function(manager)
				helpers.assert_eq(manager.is_recovering(), case[2])
			end)
		end)
	end
end)

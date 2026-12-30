--- tests/unit/metrics/engine/journal/test_log_manager_stop_inside_start.lua

--- ==============================================================================
--- MODULE: Stop Inside Start Tests
--- DESCRIPTION:
--- What stays shut when the metrics are switched off while they are still being
--- switched on.
---
--- FEATURES & RATIONALE:
--- 1. A start that finishes after the stop must not open the capture again: the
---    user would be recorded with the metrics off.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local PRESS = { capture = "c1", device = "7", keycode = 4, app = "A", timestamp = "2026-03-04 10:00:00.000" }

helpers.describe("a stop asked while the metrics start", function()
	helpers.it("keeps the capture shut when the first start then succeeds", function()
		World.with(function(world)
			world.capture = "c1"
			package.loaded["metrics.engine.journal.sqlite_writer"].open_db = function()
				package.loaded["metrics.engine.journal.log_manager"].stop()
				world.closed = false
				return true
			end
		end, function(manager)
			helpers.assert_eq(manager.log_physical_press(PRESS), false)
			-- Only the user switching the metrics on again opens it
			helpers.assert_eq(manager.ensure_ingest_running(), true)
			helpers.assert_eq(manager.log_physical_press(PRESS), true)
		end)
	end)

	helpers.it("keeps the capture shut when a later start still holds its timer", function()
		World.with(function(world)
			world.capture = "c1"
			World.replaying(world, 0)
			world.steps = { function() return "failed", "first attempt" end }
		end, function(manager, world)
			helpers.assert_eq(manager.log_physical_press(PRESS), true)
			world.steps = { function()
				world.stop_refused = true
				manager.stop()
				return "failed", "stopped"
			end }
			manager.ensure_ingest_running()
			helpers.assert_eq(manager.log_physical_press(PRESS), false)
		end)
	end)
end)

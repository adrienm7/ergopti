--- tests/unit/metrics/engine/journal/test_log_manager_unsaved_context.lua

--- ==============================================================================
--- MODULE: Unsaved Context Tests
--- DESCRIPTION:
--- What this Mac's typing context is after another computer's rows were counted
--- while it could not be set aside.
---
--- FEATURES & RATIONALE:
--- 1. A context left by the other computer joins the next key typed here to words
---    typed there.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

helpers.describe("a typing context that could not be set aside", function()
	helpers.it("is empty after another computer's rows were counted, never theirs", function()
		World.with(World.known_device, function(manager, world)
			world.stage_rows["SELECT ts, app, title, layout, events_json"] =
				{ { id = 1, ts = "2026-03-04 10:00:00.000", events_json = "[]", utc_offset_min = 0 } }
			local cyclic = {}
			cyclic.self = cyclic
			world.sync = function(on_applied)
				world.ctx = cyclic
				world.applied = on_applied("other")
				world.left = world.ctx
				return {}
			end
			manager.ingest_once()
			helpers.assert_eq({ world.applied, #world.entries }, { true, 1 })
			helpers.assert_eq(world.left, {})
		end)
	end)
end)

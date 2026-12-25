--- tests/unit/metrics/engine/journal/test_log_manager_lifecycle.lua

--- ==============================================================================
--- MODULE: Log Manager Start And Stop Outcome Tests
--- DESCRIPTION:
--- What stopping answers when something cannot be released, and what restarting
--- answers when the ingest timer refuses.
---
--- FEATURES & RATIONALE:
--- 1. Waiting entries must reach the journal before a stop reports success.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_manager = require("tests.unit.metrics.engine.journal.manager_fixture")

helpers.describe("log manager stop", function()
	helpers.it("writes the waiting rows, publishes the outbox and closes the cache", function()
		with_manager(function(manager, world)
			manager.log_shortcut("a", "A")
			world.rows.local_data_sql_outbox = { { value = "older" } }
			helpers.assert_eq(manager.stop({ process_exit = true }), true)
			helpers.assert_eq({ #world.appended, world.published[1], world.closed, world.reads },
				{ 1, "older", true, 0 })
		end)
	end)

	helpers.it("answers false while a row cannot reach the journal", function()
		with_manager(function(manager, world)
			manager.log_shortcut("a", "A")
			world.disk_full = true
			helpers.assert_eq(manager.stop(), false)
			world.disk_full = false
			helpers.assert_eq(manager.stop(), true)
			helpers.assert_eq(#world.appended, 1)
		end)
	end)

	helpers.it("answers false while the ingest timer will not stop", function()
		with_manager(function(manager, world)
			world.stop_refused = true
			helpers.assert_eq(manager.stop(), false)
			world.stop_refused = false
			helpers.assert_eq(manager.stop(), true)
		end)
	end)
end)

helpers.describe("log manager ingest restart", function()
	helpers.it("re-arms a stopped timer and reopens the cache", function()
		with_manager(function(manager, world)
			helpers.assert_eq(world.initialised, true)
			manager.stop()
			local opened = world.opened
			helpers.assert_eq(manager.ensure_ingest_running(), true)
			helpers.assert_eq({ world.native.running, world.opened }, { true, opened + 1 })
			local reads = world.reads
			world.native.callback()
			helpers.assert_eq(world.reads, reads + 1, "the armed timer ingests")
			helpers.assert_eq(manager.ensure_ingest_running(), true)
			helpers.assert_eq(world.opened, opened + 1)
		end)
	end)

	helpers.it("answers false, and ingests nothing, when the timer does not start", function()
		with_manager(function(manager, world)
			manager.stop()
			world.start_refused = true
			helpers.assert_eq(manager.ensure_ingest_running(), false)
			helpers.assert_eq(manager.ensure_ingest_running(), false)
			local reads = world.reads
			world.native.callback()
			helpers.assert_eq(world.reads, reads)
		end)
	end)
end)

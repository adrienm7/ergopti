--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_answer.lua

--- ==============================================================================
--- MODULE: A Purge Answers When The History File Is Done
--- DESCRIPTION:
--- The dashboard hears nothing while data.sql is being rewritten, then a purge
--- done, or one not finished when the rewrite was refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")

local TOMBSTONE = "SELECT 1 FROM events_system WHERE action="

helpers.describe("the answer to a purge", function()
	helpers.it("waits for the rewrite, then says a refused one is not finished", function()
		World.with(function(world)
			world.history_rewrite = "running"
		end, function(manager, world)
			world.rows[TOMBSTONE] = { {} }
			local replies = {}
			helpers.assert_eq(manager.request_metrics_maintenance("purge", function(ok, path, state)
				replies[#replies + 1] = { ok, path, state }
			end), true)
			helpers.assert_eq(replies, {}, "answered while data.sql still holds the text")
			world.history_rewrite = "refused"
			manager.ingest_once()
			helpers.assert_eq(replies, { { true, nil, "held" } })
			World.says(world, "warn Metrics purge not finished")
			helpers.assert_nil(World.logged(world, "Metrics purge done"))
		end)
	end)
end)

--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_answer.lua

--- ==============================================================================
--- MODULE: A Purge Answers When The History File Is Done
--- DESCRIPTION:
--- The dashboard hears nothing while data.sql is being rewritten, then a purge
--- done, done but for a saved copy that stays, or not applied yet when the
--- rewrite was refused: data.sql then still holds the text.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")

local TOMBSTONE = "SELECT 1 FROM events_system WHERE action="

helpers.describe("the answer to a purge", function()
	helpers.it("waits for the rewrite, then says a refused one is not applied yet", function()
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
			helpers.assert_eq(replies, { { false, nil, "recorded" } })
			World.says(world, "warn Metrics purge recorded")
			helpers.assert_nil(World.logged(world, "Metrics purge done"))
		end)
	end)

	helpers.it("still says a saved copy stays when the rewrite ends later", function()
		World.with(function(world)
			world.history_rewrite = "running"
		end, function(manager, world)
			package.loaded["metrics.adapters.private_copies"].forget_purged = function() return false end
			world.rows[TOMBSTONE] = { {} }
			world.rows["COUNT(*)"] = { { mark = "1:4" } }
			local replies = {}
			manager.request_metrics_maintenance("purge", function(ok, path, state)
				replies[#replies + 1] = { ok, path, state }
			end)
			-- The removal was tried for this purge and is not tried at each pass
			world.rows["SELECT value FROM meta WHERE key='metrics_purge_copies_removed'"] = { { value = "1:4" } }
			world.history_rewrite = "done"
			manager.ingest_once()
			helpers.assert_eq(replies, { { true, nil, "held" } })
		end)
	end)
end)

--- tests/unit/metrics/engine/journal/test_log_manager_late_settlement.lua

--- ==============================================================================
--- MODULE: What The Log Manager Settles Late
--- DESCRIPTION:
--- Two ends that come after the call that began them: a purge whose history
--- file is rewritten slice by slice, and a day change the cache takes back. The
--- first must answer the user by itself, the second must keep the word in
--- progress.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

helpers.describe("a purge whose history file is still being rewritten", function()
	helpers.it("is answered by the end of the rewrite, without waiting for the next ingest", function()
		World.with(function(world) world.history_rewrite = "running" end, function(manager, world)
			local rewrite, owner = package.loaded["metrics.engine.journal.purge_ledger"], nil
			local advance = rewrite.advance
			rewrite.advance = function(given) owner = given; return advance(given) end
			world.rows["SELECT 1 FROM events_system WHERE action="] = { {} }
			local replies = {}
			manager.request_metrics_maintenance("purge", function(...) replies[#replies + 1] = { ... } end)
			helpers.assert_eq(replies, {})
			local reads = world.reads
			world.history_rewrite = "done"
			owner.settled()
			helpers.assert_eq({ replies, world.reads }, { { { true } }, reads })
			helpers.assert_true(World.logged(world, "success Metrics purge done.") ~= nil)
		end)
	end)
end)

helpers.describe("a day change the cache takes back", function()
	helpers.it("puts back the typing in progress it had already closed", function()
		World.with(nil, function(manager, world)
			world.turns, world.rollover_accepts = { { {}, 0, "eof" } }, false
			manager.day_rollover()
			world.ctx, world.refuse = { Editor = { streak = 3 } }, "today_log_offset"
			package.loaded["metrics.engine.aggregator.aggregator"].settle_contexts = function()
				world.closed_words = world.ctx
				world.ctx = {}
				return true
			end
			world.rows.rollover_settlement_receipt = {}
			world.rows.ngram_ctx_json = { { value = "{}" } }
			local receipt = { path = "p", resolved = "r", dev = 1, ino = 2, offset = 3, batch = "b" }
			helpers.assert_eq(world.reset("2026-03-05", receipt), false)
			helpers.assert_eq(world.closed_words, { Editor = { streak = 3 } })
			helpers.assert_eq(world.ctx, { Editor = { streak = 3 } })
		end)
	end)
end)

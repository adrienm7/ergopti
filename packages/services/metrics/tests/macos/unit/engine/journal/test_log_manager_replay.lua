--- tests/unit/metrics/engine/journal/test_log_manager_replay.lua

--- ==============================================================================
--- MODULE: Local Ledger Replay Outcome Tests
--- DESCRIPTION:
--- What a fresh cache's replay publishes, what it keeps blocked when a step
--- refuses, and the lines a user's log carries about it.
---
--- FEATURES & RATIONALE:
--- 1. Ingest over an unfinished replay reuses ids, so it must stay blocked.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged, fire = World.logged, World.fire
local MB = 1024 * 1024

local function sql(world) return table.concat(world.db.sql, "\n") end

--- Starts a replay of one unfinished slice, then applies `change` to the world,
--- so that what the last slice writes is read on an empty statement list.
local function finish_replay(change, body, before)
	World.with(function(world)
		World.replaying(world, 1)
		if before then before(world) end
	end, function(manager, world)
		change(world)
		world.db.sql = {}
		fire(world)
		body(manager, world)
	end)
end





-- ==============================
-- ==============================
-- ======= 1/ Publication =======
-- ==============================
-- ==============================

helpers.describe("a finished replay", function()
	helpers.it("publishes the cursor, the date and the context, then admits ingest", function()
		finish_replay(function(world)
			world.cursor = { offset = 77, date = "2026-03-04" }
			world.rows.ngram_ctx_json = { { value = '{"word":"w"}' } }
			world.ctx = { word = "w" }
		end, function(manager, world)
			local written = sql(world)
			for _, fragment in ipairs({ "SET value='77' WHERE key='today_log_offset'",
				"SET value='2026-03-04' WHERE key='today_log_date'", [['{"word":"w"}' WHERE key='ngram_ctx_json']],
				"DELETE FROM meta WHERE key='local_ledger_replay';" }) do
				helpers.assert_true(written:find(fragment, 1, true) ~= nil, fragment)
			end
			helpers.assert_eq(world.offset, 77)
			helpers.assert_nil(logged(world, "Replay metadata publication refused"))
			helpers.assert_eq(world.db.sql[#world.db.sql] == "ROLLBACK;", false)
			manager.ingest_once()
			helpers.assert_eq(world.reads, 1)
		end)
	end)

	for _, case in ipairs({
		{ "the publication cannot begin", "BEGIN TRANSACTION;", "cannot begin replay publication" },
		{ "the commit is refused", "COMMIT;", "cannot commit replay publication" },
	}) do
		helpers.it("stays pending and says why when " .. case[1], function()
			finish_replay(function(world) world.refuse = case[2] end, function(manager, world)
				helpers.assert_true(logged(world, "Replay metadata publication refused:") ~= nil)
				helpers.assert_true(logged(world, case[3]) ~= nil, case[3])
				helpers.assert_eq(manager.ingest_once(), false)
				helpers.assert_eq(world.reads, 0)
			end)
		end)
	end

	helpers.it("stays pending when its marker cannot be removed", function()
		finish_replay(function(world) world.refuse = "DELETE FROM meta WHERE key='local_ledger_replay'" end,
			function(manager, world)
				helpers.assert_true(logged(world, "error The finished ledger replay could not be marked") ~= nil)
				manager.ingest_once()
				helpers.assert_eq(world.reads, 0)
			end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Refusals =======
-- ===========================
-- ===========================

helpers.describe("a refused replay step", function()
	helpers.it("names the byte and the cause, and keeps ingest blocked", function()
		finish_replay(function(world)
			world.steps = { function(options)
				options.state.offset = 1
				return "failed", "bad batch"
			end }
		end, function(manager, world)
			helpers.assert_true(logged(world, "error Local data.sql replay failed at byte 1: bad batch.") ~= nil)
			helpers.assert_true(logged(world, "Skipped aggregate recovery") ~= nil)
			helpers.assert_true(sql(world):find("today_log_offset", 1, true) == nil)
			manager.ingest_once()
			helpers.assert_eq(world.reads, 0)
		end)
	end)

	helpers.it("applies batches through the cache and rolls a refused one back", function()
		local answers = {}
		local function apply(options)
			answers[#answers + 1] = { options.exec("INSERT good;") }
			answers[#answers + 1] = { options.exec("INSERT bad;") }
			return "done", { offset = 0 }
		end
		finish_replay(function(world)
			world.refuse, world.steps = "INSERT bad;", { apply }
		end, function(_, world)
			helpers.assert_eq(answers, { { true }, { false, "refused" } })
			local written = sql(world)
			helpers.assert_true(written:find("INSERT good;\nINSERT bad;\nROLLBACK;", 1, true) ~= nil, written)
		end)
	end)

	helpers.it("restarts a pending replay from ingest", function()
		finish_replay(function(world)
			world.steps = { function() return "failed", "x" end }
		end, function(manager, world)
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_eq(manager.is_recovering(), false)
			helpers.assert_true(sql(world):find("DELETE FROM meta WHERE key='local_ledger_replay';", 1, true) ~= nil)
			manager.ingest_once()
			helpers.assert_eq(world.reads, 1, "the second attempt finished")
		end)
	end)

	helpers.it("blocks a re-arm whose replay state is gone", function()
		finish_replay(function(world)
			world.steps = { function() return "failed", "x" end }
		end, function(manager, world)
			world.rows.local_ledger_replay = nil
			helpers.assert_eq(manager.ensure_ingest_running(), false)
			helpers.assert_true(logged(world, "error Pending local replay has no durable resume state") ~= nil)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Progress =======
-- ===========================
-- ===========================

helpers.describe("a long replay", function()
	helpers.it("reports its megabytes and the bytes replayed by this start", function()
		local function reach(offset, status)
			return function(options)
				options.state.offset = offset
				return status, { offset = 0 }
			end
		end
		World.with(function(world)
			world.rows.local_ledger_replay = { { value = '{"version":1,"offset":5}' } }
			world.attributes = function() return { mode = "file", size = 100 * MB } end
			world.steps = { reach(33 * MB, "more"), reach(34 * MB, "more"), reach(70 * MB, "more"),
				reach(100 * MB, "done") }
		end, function(_, world)
			helpers.assert_true(logged(world, "info Local ledger replay: 33 of 100 MB.") ~= nil)
			helpers.assert_nil(logged(world, "Local ledger replay: 34 of"), "one line per 32 MB")
			helpers.assert_true(logged(world, "info Local ledger replay: 70 of 100 MB.") ~= nil)
			helpers.assert_true(logged(world, "success Replayed " .. 100 * MB .. " durable local-ledger byte(s) ("
				.. 100 * MB - 5 .. " this start) in 0 ms.") ~= nil)
		end)
	end)

	helpers.it("warns when its progress or its durable mode cannot be written", function()
		finish_replay(function() end, function(_, world)
			helpers.assert_true(logged(world, "warn Local ledger replay progress could not be saved") ~= nil)
			helpers.assert_true(logged(world, "warn The replay keeps flushing every batch: refused.") ~= nil)
		end, function(world)
			world.refuse = "PRAGMA synchronous = OFF;"
			world.steps[1] = function()
				world.refuse = "INSERT OR REPLACE INTO meta(key, value) VALUES('local_ledger_replay'"
				world.clock = world.clock + World.OVER_SLICE_NS
				return "more"
			end
			world.steps[2] = function() return "more" end
		end)
	end)

	helpers.it("warns about an unreadable saved state and restarts at byte 0", function()
		local seen
		World.with(function(world)
			world.rows.local_ledger_replay = { { value = "not json" } }
			world.steps = { function(options) seen = options.state.offset; return "done", { offset = 0 } end }
		end, function(_, world)
			helpers.assert_eq(seen, 0)
			helpers.assert_true(logged(world, "warn Local ledger replay state is unreadable") ~= nil)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 4/ Durable Commits =======
-- ==================================
-- ==================================

helpers.describe("a replay whose durable mode cannot be restored", function()
	helpers.it("stays pending, keeps the cache open at stop and recovers on retry", function()
		finish_replay(function(world) world.refuse = "synchronous = FULL" end, function(manager, world)
			helpers.assert_true(logged(world, "error Cannot restore the cache's durable commit mode") ~= nil)
			helpers.assert_eq(manager.is_recovering(), true)
			helpers.assert_eq(manager.stop(), false)
			helpers.assert_eq(world.closed == true, false)
			world.refuse = nil
			helpers.assert_eq(manager.stop(), true)
			helpers.assert_eq(world.closed, true)
		end)
	end)
end)

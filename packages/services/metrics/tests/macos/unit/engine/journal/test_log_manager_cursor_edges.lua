--- tests/unit/metrics/engine/journal/test_log_manager_cursor_edges.lua

--- ==============================================================================
--- MODULE: Replay Cursor And Rotation Reset Edge Tests
--- DESCRIPTION:
--- Where a replayed ledger resumes, which event ids it keeps taken, and the
--- reason a refused replay or day rotation leaves in the user's log.
---
--- FEATURES & RATIONALE:
--- 1. A reused event id is silently dropped from the cache, so keys go missing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged, fire = World.logged, World.fire
local RECEIPT = { path = "/p", resolved = "/r", dev = 1, ino = 2, offset = 3, batch = "b" }
local MAX_OF_UNION = "SELECT MAX(id) AS max_id FROM ("

--- Answers the highest id over the tables a well-formed union names.
local function event_tables(world, highest)
	local nrows = world.db.nrows
	function world.db:nrows(sql)
		if sql:sub(1, #MAX_OF_UNION) ~= MAX_OF_UNION then return nrows(self, sql) end
		local found = 0
		local body = sql:sub(#MAX_OF_UNION + 1, -2) .. " UNION ALL "
		for part in body:gmatch("(.-) UNION ALL ") do
			local name = part:match("^SELECT id FROM (events_[%a_]+) WHERE device_id='mine'$")
			if not name then error("syntax error near " .. part) end
			found = math.max(found, highest[name] or 0)
		end
		local done = false
		return function()
			if done then return nil end
			done = true
			return { max_id = found }
		end
	end
end

--- Runs the last slice of a pending replay with an empty statement list.
local function finish_replay(before, body)
	World.with(function(world)
		World.known_device(world)
		World.replaying(world, 1)
	end, function(manager, world)
		before(world)
		world.db.sql = {}
		fire(world)
		body(manager, world)
	end)
end

--- Rotates once so the manager hands its cache reset to the rotation owner.
local function with_reset(before, body)
	World.with(nil, function(manager, world)
		helpers.assert_eq(manager.day_rollover(), true)
		world.db.sql = {}
		world.rows.ngram_ctx_json = { { value = "{}" } }
		before(world)
		body(world, function() return world.reset("2026-03-05", RECEIPT) end)
	end)
end





-- ======================================
-- ======================================
-- ======= 1/ Resuming A Replay =========
-- ======================================
-- ======================================

helpers.describe("a replayed ledger", function()
	helpers.it("takes its ids up after the highest one of every event table", function()
		finish_replay(function(world)
			event_tables(world, { events_typing = 3, events_llm = 40, events_session = 7, events_clipboard = 9 })
		end, function(manager, world)
			helpers.assert_eq(package.loaded["metrics.engine.journal.sqlite_writer"].get_next_event_id(), 41)
			helpers.assert_nil(logged(world, "Replay metadata publication refused"))
		end)
	end)

	helpers.it("says that the cursor is what it could not publish", function()
		finish_replay(function(world) world.refuse = "today_log_offset" end, function(_, world)
			helpers.assert_true(logged(world, "Replay metadata publication refused:"):find(
				"cannot publish the replayed cursor", 1, true) ~= nil)
		end)
	end)

	helpers.it("saves its resume point as a key and a value", function()
		World.with(function(world) World.replaying(world, 2) end, function(_, world)
			world.db.sql = {}
			fire(world)
			helpers.assert_true(table.concat(world.db.sql, "\n"):find(
				"INSERT OR REPLACE INTO meta(key, value) VALUES('local_ledger_replay', '", 1, true) ~= nil)
		end)
	end)

	helpers.it("reads a rollover marker when no batch is known to be complete", function()
		World.with(nil, function(manager)
			local cursor = manager._local_ledger_replay_cursor("-- === day rollover 2026-03-03 -> 2026-03-04 ===\n")
			helpers.assert_eq({ cursor.date, cursor.offset, cursor.trailing_rollover }, { "2026-03-04", 0, true })
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Rotation Refusals =======
-- ====================================
-- ====================================

helpers.describe("a refused day rotation", function()
	helpers.it("does not roll back, nor quarantine, a transaction that never began", function()
		with_reset(function(world)
			local exec = world.db.exec
			function world.db:exec(sql)
				if sql == "BEGIN TRANSACTION;" or sql == "ROLLBACK;" then return 1 end
				return exec(self, sql)
			end
		end, function(world, reset)
			helpers.assert_eq(reset(), false)
			helpers.assert_nil(world.quarantines)
		end)
	end)

	for _, case in ipairs({
		{ "rollover context is missing", function(world) world.rows.ngram_ctx_json = nil end },
		{ "cannot reset rollover date: refused", function(world) world.refuse = "today_log_date" end },
	}) do
		helpers.it("logs: " .. case[1], function()
			with_reset(case[2], function(world, reset)
				helpers.assert_eq(reset(), false)
				local line = logged(world, "error Rollover cache reset remains pending:")
				helpers.assert_true(line ~= nil and line:find(case[1], 1, true) ~= nil, tostring(line))
			end)
		end)
	end

	helpers.it("says it keeps today.log because the ledger is not written", function()
		World.with(nil, function(manager, world)
			world.rows.local_data_sql_outbox = { { value = "older" } }
			world.ledger_refused = true
			helpers.assert_eq(manager.day_rollover(), false)
			helpers.assert_true(logged(world, "local data.sql outbox is not durable") ~= nil)
		end)
	end)

	helpers.it("says the tail read failed", function()
		World.with(nil, function(manager, world)
			world.turns = { { {}, 0, "failed" } }
			helpers.assert_eq(manager.day_rollover(), false)
			helpers.assert_true(logged(world, "warn day_rollover: tail read failed") ~= nil)
		end)
	end)
end)

helpers.describe("a refused ingest batch", function()
	helpers.it("gives the database's reason when its rollback is refused too", function()
		World.with(nil, function(manager, world)
			local exec = world.db.exec
			function world.db:exec(sql)
				if sql == "COMMIT;" or sql == "ROLLBACK;" then return 1 end
				return exec(self, sql)
			end
			world.turns = { { { { entry = { type = "shortcut" } } }, 30, "eof" } }
			manager.ingest_once()
			helpers.assert_eq(logged(world, "Ingest batch rollback failed"),
				"error Ingest batch rollback failed: refused.")
		end)
	end)

	helpers.it("names the step alone when the event counter is refused", function()
		World.with(function(world) world.counter_refused = true end, function(manager, world)
			world.turns = { { { { entry = { type = "shortcut" } } }, 30, "eof" } }
			manager.ingest_once()
			helpers.assert_eq(logged(world, "Ingest batch rolled back"),
				"error Ingest batch rolled back: cannot persist next event id.")
		end)
	end)
end)

--- tests/unit/metrics/engine/storage/test_fresh_cache_recovery.lua

--- ============================================================================
--- MODULE: Regression — fresh SQLite cache reconstruction
--- DESCRIPTION:
--- A normal macOS TMPDIR purge removes db.sqlite while data.sql and today.log
--- remain durable. The recovery cursor must resume after the last complete
--- ledger batch, otherwise the next ingest replays already-persisted JSONL and
--- duplicates every metric. A day rollover without a later batch starts the
--- new today.log at offset zero.
--- ============================================================================

local helpers = require("tests.helpers")

package.loaded["core.logger.engine.logger"] = nil
local _ = helpers.load_with_stubs("core.logger.engine.logger")
package.loaded["core.i18n.engine.i18n"] = { t = function(key) return key end }
package.loaded["core.timing.engine.timings"] = {
	ms = function() return 1000 end,
	sec = function() return 1 end,
}
package.loaded["metrics.engine.journal.timestamp"] = { now_ts = function() return "2026-07-18 12:00:00.000" end }
package.loaded["metrics.engine.journal.rotation"] = require("tests.support.keystats.journal_batch_stub").complete({
	init = function() end, is_initialized = function() return true end,
	append_log = function() end, read_new_entries = function() return {}, 0 end,
	get_offset = function() return 0 end, get_date = function() return "2026-07-18" end,
	set_offset = function() end, rollover = function() end,
})
package.loaded["metrics.engine.journal.sqlite_writer"] = {
	init = function() end, open_db = function() return true end, close_db = function() end,
	get_db = function() return nil end, build_inserts = function() return {} end,
	get_next_event_id = function() return 1 end, set_next_event_id = function() end,
	persist_next_event_id = function() end,
}
package.loaded["metrics.engine.aggregator.aggregator"] = {
	init = function() end, set_device_id = function() end, get_device_id = function() return nil end,
	reset_batch = function() end, reset_ngram_ctx = function() end, get_ngram_ctx = function() return {} end,
	set_ngram_ctx = function() end, walk_typing = function() end, walk_app_switch = function() end,
	walk_window_switch = function() end, walk_system_event = function() end, flush = function() end,
}
package.loaded["metrics.engine.reader.export"] = {
	init = function() end, sync_foreign_data_sql = function() end,
	get_native_app_category = function() return "other" end, get_device_short_id = function() return "test" end,
	get_sqlite_path = function() return nil end, get_db_rev = function() return 0 end,
}

local fixture_fs = { attributes = function() return nil end, dir = function() return function() return nil end end }
local LM = helpers.load_with_stubs("metrics.engine.journal.log_manager", {
	fs = fixture_fs,
	execute = function() return "" end,
})

helpers.describe("keystats/log_manager: ledger size admission", function()
	helpers.it("refuses an unreadable ledger without reporting an empty replay", function()
		local writes = 0
		local ok = LM._replay_local_data_sql({exec = function() writes = writes + 1 end},
			{version = 1, offset = 0})
		helpers.assert_eq(ok, false)
		helpers.assert_eq(writes, 0)
	end)

	helpers.it("rejects invalid sizes and a resumed offset beyond an empty ledger", function()
		local original = fixture_fs.attributes
		local writes = 0
		local db = {exec = function() writes = writes + 1 end}
		local success, err = xpcall(function()
			for _, size in ipairs({-1, 0/0, math.huge}) do
				fixture_fs.attributes = function() return {size = size} end
				helpers.assert_eq(LM._replay_local_data_sql(db, {version = 1, offset = 0}), false)
			end
			fixture_fs.attributes = function() return {size = 0} end
			helpers.assert_eq(LM._replay_local_data_sql(db, {version = 1, offset = 1}), false)
			helpers.assert_eq(LM._replay_local_data_sql(db, {version = 1, offset = 0}), true)
			helpers.assert_eq(writes, 0)
		end, debug.traceback)
		fixture_fs.attributes = original
		if not success then error(err) end
	end)
end)

helpers.describe("keystats/log_manager: fresh cache recovery cursor", function()
	helpers.it("uses the last complete batch offset and ignores a torn suffix", function()
		local ledger = [[-- header
-- === ingest batch 2026-07-18 09:00:00.000 (offset 0 -> 120, 2 entry(ies)) ===
BEGIN TRANSACTION;
INSERT OR IGNORE INTO events_typing VALUES ('device', 1);
COMMIT;
-- === ingest batch 2026-07-18 09:01:00.000 (offset 120 -> 240, 1 entry(ies)) ===
BEGIN TRANSACTION;
INSERT OR IGNORE INTO events_typing VALUES ('device', 2);
]]
		local complete = ledger:find("COMMIT;", 1, true) + #"COMMIT;" - 1
		local cursor = LM._local_ledger_replay_cursor(ledger, complete)
		helpers.assert_eq(cursor.offset, 120, "unfinished batch must not advance the today.log cursor")
		helpers.assert_eq(cursor.date, "2026-07-18")
	end)

	helpers.it("resets the cursor after a rollover with no new durable batch", function()
		local ledger = [[-- === ingest batch 2026-07-17 23:59:00.000 (offset 0 -> 99, 1 entry(ies)) ===
BEGIN TRANSACTION;
INSERT OR IGNORE INTO events_typing VALUES ('device', 1);
COMMIT;
-- === day rollover 2026-07-17 -> 2026-07-18 ===
]]
		local complete = ledger:find("COMMIT;", 1, true) + #"COMMIT;" - 1
		local cursor = LM._local_ledger_replay_cursor(ledger, complete)
		helpers.assert_eq(cursor.offset, 0, "new day must not inherit the prior file offset")
		helpers.assert_eq(cursor.date, "2026-07-18")
	end)

	helpers.it("ignores a rollover marker after a torn batch", function()
		local ledger = [[-- === ingest batch 2026-07-17 23:59:00.000 (offset 0 -> 99, 1 entry(ies)) ===
BEGIN TRANSACTION;
INSERT OR IGNORE INTO events_typing VALUES ('device', 1);
COMMIT;
-- === ingest batch 2026-07-18 00:00:00.000 (offset 99 -> 160, 1 entry(ies)) ===
BEGIN TRANSACTION;
INSERT OR IGNORE INTO events_typing VALUES ('device', 2);
-- === day rollover 2026-07-17 -> 2026-07-18 ===
]]
		local complete = ledger:find("COMMIT;", 1, true) + #"COMMIT;" - 1
		local cursor = LM._local_ledger_replay_cursor(ledger, complete)
		helpers.assert_eq(cursor.offset, 99, "unsafe rollover metadata must not reset a durable cursor")
		helpers.assert_eq(cursor.date, "2026-07-17")
	end)
end)

helpers.describe("keystats/log_manager: fresh cache id ownership", function()
	-- Boot-path ordering is reachable only through the source (init needs a live
	-- cache). A failed derived rebuild must not leave next_event_id at its seed:
	-- that recreated the legacy id restart which refuses every later rebuild.
	helpers.it("publishes the replayed id counter before the derived rebuild (issue104-fresh-cache-ids)", function()
		-- The replay is the recovery coroutine's first stage since L64 (it held
		-- the boot 138 s inside init); the order inside that stage is the contract.
		local src = assert(helpers.read_driver_unit("local function _ensure_ledger_header"))
		local recovery = src:match("local function _recover_aggregate_cache%(db, replay_state%)(.-)\nend\n")
		helpers.assert_true(recovery ~= nil, "the recovery coroutine body must be locatable")
		local replay = assert(recovery:find("_replay_local_data_sql(db, replay_state)", 1, true))
		local persist = recovery:find("_persist_recovery_state(db, cursor)", 1, true)
		local rebuild = assert(recovery:find("_publish_rebuilt_partitions(db)", 1, true))
		helpers.assert_true(persist ~= nil and replay < persist and persist < rebuild,
			"the replay cursor and id counter must be published before the aggregate rebuild can fail")
	end)
end)

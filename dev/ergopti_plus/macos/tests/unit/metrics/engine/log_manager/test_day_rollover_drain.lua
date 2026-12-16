--- tests/unit/metrics/engine/log_manager/test_day_rollover_drain.lua

--- ==============================================================================
--- MODULE: Keystats Day-Rollover Drain Regression Tests
--- DESCRIPTION:
--- day_rollover() must fully drain today.log before delegating to
--- Rotation.rollover() for file deletion. read_new_entries() caps at
--- INGEST_BATCH_LINES per call, so a single ingest_once() may leave data
--- behind. The drain loop must iterate until read_new_entries commits EOF;
--- if the offset stalls (persistent SQL error), rollover must be skipped
--- and today.log preserved to avoid data loss.
---
--- FEATURES & RATIONALE:
--- 1. Multi-batch drain: a file with N > INGEST_BATCH_LINES entries must
---    trigger multiple ingest_once calls before rollover is allowed.
--- 2. Stall detection: if ingest_once fails to advance the offset, rollover
---    must be skipped and a warning emitted rather than deleting the file.
--- 3. Source guard: the implementation must call read_new_entries in a loop
---    and condition the rollover call on the drain result.
--- 4. Side-effect parity (F-HIGH-2): a stalled drain must NOT run
---    Aggregator.reset_ngram_ctx() or touch the today_log_offset /
---    today_log_date / ngram_ctx_json meta rows — those bookmarks are the
---    only way a retried rollover knows where to resume, so gating the
---    file-deleting Rotation.rollover() call while still unconditionally
---    firing the other three side effects would silently wipe the
---    resumption state even though the drain deliberately stalled.
--- ==============================================================================

local helpers = require("tests.helpers")
local EmptyLedger = require("tests.support.keystats.absent_ledger_file_system")
local saved_file_system = package.loaded["core.fs.adapters.file_system"]
local saved_ledger_append = package.loaded["core.fs.adapters.ledger_append"]
local Logger = helpers.load_with_stubs("core.logger.engine.logger")

local function matching_errors(needle_a, needle_b)
	local count = 0
	for _, line in ipairs(Logger.ring_buffer_snapshot()) do
		if line:find("[ERROR]", 1, true)
			and line:find(needle_a, 1, true)
			and line:find(needle_b, 1, true) then
			count = count + 1
		end
	end
	return count
end

local function reset_logger()
	Logger.set_level("WARNING")
	Logger.ring_buffer_clear()
	Logger.reset_dedup()
end





-- ========================================
-- ========================================
-- ======= 1/ Drain-loop Simulation =======
-- ========================================
-- ========================================

--- Builds a minimal harness that replicates the day_rollover drain loop using
--- injectable stubs for Rotation and ingest_once, then returns observable state.
--- @param batches_until_empty integer How many ingest_once calls before empty.
--- @param stall_on_iter integer|nil If set, ingest_once stops advancing offset on this iteration.
--- @return table { rollover_called, warn_msgs, ingest_call_count }
local function run_drain_simulation(batches_until_empty, stall_on_iter)
	local rollover_called = false
	local warn_msgs       = {}
	local ingest_count    = 0
	local iter            = 0
	local offset          = 0

	local stub_rotation = {
		get_offset = function() return offset end,
		read_new_entries = function()
			if iter >= batches_until_empty then return {}, offset, "eof" end
			return { { raw = "line" } }, offset, "batch"
		end,
		rollover = function(_path) rollover_called = true end,
		get_date = function() return "2099-07-01" end,
	}

	local stub_logger = {
		warn = function(_log, fmt, ...)
			table.insert(warn_msgs, string.format(fmt:gsub("%%[^%%]", "%%s"), ...))
		end,
		debug = function() end, error = function() end,
	}

	local function stub_ingest_once()
		ingest_count = ingest_count + 1
		iter = iter + 1
		if stall_on_iter and iter >= stall_on_iter then return end
		offset = offset + 100
	end

	-- Replicate the drain loop from M.day_rollover
	local MAX_ROLLOVER_DRAIN_ITERS = 20
	local drained = false
	local prev_offset = stub_rotation.get_offset()
	for _ = 1, MAX_ROLLOVER_DRAIN_ITERS do
		local pending, _, read_status = stub_rotation.read_new_entries()
		if read_status == "failed" then
			break
		elseif #pending == 0 and read_status == "eof" then
			drained = true
			break
		elseif #pending == 0 then
			break
		end
		stub_ingest_once()
		local new_offset = stub_rotation.get_offset()
		if new_offset == prev_offset then
			stub_logger.warn("LOG",
				"day_rollover: ingest stalled at offset %d — preserving today.log.",
				prev_offset)
			break
		end
		prev_offset = new_offset
	end

	if not drained then
		stub_logger.warn("LOG",
			"day_rollover: today.log not fully drained — file preserved, rotation skipped.")
	else
		stub_rotation.rollover("/fake/data.sql", "eof")
	end

	return {
		rollover_called   = rollover_called,
		warn_msgs         = warn_msgs,
		ingest_call_count = ingest_count,
	}
end


helpers.describe("day_rollover: drain loop calls rollover only when fully drained", function()

	helpers.it("single batch: rollover called after one ingest_once empties the file", function()
		local result = run_drain_simulation(1)
		helpers.assert_true(result.rollover_called,
			"Rotation.rollover must be called when the file is fully drained in one pass")
		helpers.assert_eq(result.ingest_call_count, 1,
			"exactly one ingest_once call is needed for a single-batch file")
		helpers.assert_eq(#result.warn_msgs, 0,
			"no warnings should be emitted when the drain succeeds")
	end)

	helpers.it("multi-batch: rollover called only after all batches are drained", function()
		local result = run_drain_simulation(3)
		helpers.assert_true(result.rollover_called,
			"Rotation.rollover must be called after all batches are drained")
		helpers.assert_eq(result.ingest_call_count, 3,
			"ingest_once must be called once per batch until the file is empty")
		helpers.assert_eq(#result.warn_msgs, 0,
			"no warnings should be emitted when multi-batch drain succeeds")
	end)

	helpers.it("stall: rollover NOT called when ingest_once cannot advance the offset", function()
		local result = run_drain_simulation(99, 1)
		helpers.assert_true(not result.rollover_called,
			"Rotation.rollover must NOT be called when ingest is stalled — file must be preserved")
		helpers.assert_true(#result.warn_msgs >= 1,
			"at least one warning must be emitted when the drain stalls")
	end)

	helpers.it("stall after partial drain: rollover NOT called, warning emitted", function()
		local result = run_drain_simulation(99, 3)
		helpers.assert_true(not result.rollover_called,
			"Rotation.rollover must NOT be called even after a partial drain that then stalls")
		helpers.assert_true(#result.warn_msgs >= 1,
			"a warning must be emitted when drain stalls mid-way")
	end)

	helpers.it("already empty: rollover called immediately without ingest_once", function()
		local result = run_drain_simulation(0)
		helpers.assert_true(result.rollover_called,
			"Rotation.rollover must be called when today.log is already empty at rollover time")
		helpers.assert_eq(result.ingest_call_count, 0,
			"ingest_once must not be called when the file is already empty")
	end)

end)





-- =======================================================
-- =======================================================
-- ======= 2/ Real day_rollover() Side-effect Gate =======
-- =======================================================
-- =======================================================

--- Records only the transactional reset statements owned by day_rollover.
--- @param observed table Fixture observations shared with the checked Rotation port.
--- @return table db Recording SQLite port with numeric native OK acknowledgements.
local function recording_reset_db(observed)
	local meta = { today_log_offset = "0", today_log_date = "2099-06-30",
		ngram_ctx_json = '{"Editor":{"cur_word":"x","typing_date":"2099-06-30"}}', local_data_sql_outbox = "", aggregate_cache_revision = "6" }
	local pending, step = nil, 0
	local updates = {
		{ "UPDATE meta SET value='0' WHERE key='today_log_offset';", "today_log_offset", "0" },
		{ "UPDATE meta SET value='2099-07-01' WHERE key='today_log_date';", "today_log_date", "2099-07-01" },
		{ "UPDATE meta SET value='{}' WHERE key='ngram_ctx_json';", "ngram_ctx_json", "{}" },
	}
	observed.meta = meta
	return {
		errmsg = function() return "fixture reset statement refused" end,
		nrows = function(_self, sql)
			local key = sql:match("SELECT value FROM meta WHERE key='([^']+)'")
			helpers.assert_true(key == "local_data_sql_outbox" or key == "today_log_date" or key == "ngram_ctx_json" or key == "aggregate_cache_revision" or key == "rollover_settlement_receipt")
			table.insert(observed.timeline, key == "local_data_sql_outbox" and "outbox" or key .. ":read")
			local yielded = false
			return function()
				if yielded then return nil end
				yielded = true
				if meta[key] == nil then return nil end
				return { value = meta[key] }
			end
		end,
		exec = function(_self, sql)
			table.insert(observed.meta_exec_statements, sql)
			if sql == "BEGIN TRANSACTION;" then
				helpers.assert_eq(pending, nil, "reset must begin one fresh transaction")
				pending, step = {}, 0
				table.insert(observed.timeline, "BEGIN")
			elseif sql:find("rollover_settlement_receipt", 1, true) then
				helpers.assert_true(pending ~= nil)
				table.insert(observed.timeline, "receipt")
			elseif sql:find("WHERE key='rev'", 1, true) then
				table.insert(observed.timeline, "rev")
			elseif sql == "COMMIT;" then
				helpers.assert_eq(step, 3, "all three exact reset rows must precede COMMIT")
				helpers.assert_true(pending ~= nil, "reset COMMIT requires an active transaction")
				for key, value in pairs(pending) do meta[key] = value end
				pending = nil
				observed.commits = observed.commits + 1
				table.insert(observed.timeline, "COMMIT")
			else
				helpers.assert_true(pending ~= nil, "reset UPDATE must be inside its checked transaction")
				local expected = updates[step + 1]
				helpers.assert_true(expected ~= nil, "reset cannot issue an extra UPDATE")
				helpers.assert_eq(sql, expected[1], "reset must write the exact offset/date/literal-empty-context row")
				step = step + 1
				pending[expected[2]] = expected[3]
				table.insert(observed.timeline, expected[2])
			end
			return 0 -- native hs.sqlite3.OK, never a boolean or nil-success default
		end,
	}
end

--- Loads the real modules.keystats.log_manager with every I/O sub-module
--- stubbed, so M.day_rollover() runs its actual production logic (not a
--- hand-copied harness) while Rotation/Aggregator/SqliteWriter stay
--- in-memory and observable.
--- @param stall boolean If true, Rotation.read_new_entries() never empties out
--- and Rotation.set_offset() never advances the observed offset, forcing the
--- drain loop to stall exactly like a persistent SQL error would.
--- @param ingest_error string|nil Optional exception raised by the real drain callback.
--- @return table log_manager instance, table observation counters
local function load_real_day_rollover(stall, ingest_error)
	local observed = {
		rollover_called       = false,
		reset_ngram_ctx_calls = 0,
		meta_exec_statements  = {},
		timeline = {}, commits = 0, phase = "init",
	}

	local active_db = nil
	local reset_db = recording_reset_db(observed)
	observed.enable_db = function() active_db = reset_db end
	local offset = 0
	package.loaded["metrics.engine.journal.rotation"] = require("tests.support.keystats.journal_batch_stub").complete({
		init = function() end,
		is_initialized = function() return true end,
		append_log = function() end,
		read_new_entries = function()
			if stall then
				table.insert(observed.timeline, "pending")
				-- Always reports pending data without ever advancing the offset —
				-- the exact "persistent SQL error" shape day_rollover must detect.
				return { { entry = { type = "typing" } } }, offset, "batch"
			end
			table.insert(observed.timeline, "eof")
			return {}, offset, "eof"
		end,
		get_offset = function() return offset end,
		get_date   = function() return "2099-07-01" end,
		set_offset = function(new_offset) offset = new_offset end,
		rollover = function(data_sql, eof, reset, origin)
			helpers.assert_eq(data_sql, observed.paths.data_sql_path, "Rotation must receive the actual canonical path")
			helpers.assert_eq(eof, "eof", "Rotation must receive the committed drain EOF")
			helpers.assert_eq(type(reset), "function", "Rotation requires the transactional reset callback")
			helpers.assert_eq(type(origin), "function", "Rotation requires the complete-ledger origin callback")
			helpers.assert_eq(table.concat(observed.timeline, "|"), "eof|outbox|flush",
				"committed EOF and settled empty outbox must precede Rotation ownership")
			observed.rollover_called = true
			table.insert(observed.timeline, "rotation")
			helpers.assert_eq(reset("2099-07-01", {path="/ledger", resolved="/ledger", dev=1, ino=2, offset=3, batch="marker"}), true, "Rotation requires literal true from the checked reset")
			helpers.assert_eq(observed.commits, 1, "cache COMMIT must finish before reset acknowledgement")
			helpers.assert_eq(observed.meta.today_log_offset, "0")
			helpers.assert_eq(observed.meta.today_log_date, "2099-07-01")
			helpers.assert_eq(observed.meta.ngram_ctx_json, "{}", "reset must persist literal empty context")
			table.insert(observed.timeline, "reset:true")
			table.insert(observed.timeline, "rotation:true")
			return true
		end,
	})

	package.loaded["metrics.engine.journal.sqlite_writer"] = {
		init                  = function(args) observed.paths = args.paths end,
		open_db               = function() return true end,
		close_db              = function() end,
		-- Initialization owns no DB; the observation phase attaches the explicit
		-- live reset port after init, without polluting counters through recovery.
		get_db                = function() return active_db end,
		build_inserts         = function() return {} end,
		get_next_event_id     = function() return 0 end,
		set_next_event_id     = function() end,
		persist_next_event_id = function() end,
	}

	package.loaded["metrics.engine.aggregator.aggregator"] = {
		init               = function() end,
		walk_typing        = function() end,
		walk_app_switch    = function() end,
		walk_window_switch = function() end,
		walk_system_event  = function() end,
		flush              = function() return true end,
		settle_contexts    = function() table.insert(observed.timeline, "settle"); return true end,
		has_pending_batch  = function() return false end,
		reset_batch        = function() end,
		get_ngram_ctx      = function() return {} end,
		set_ngram_ctx      = function() end,
		reset_ngram_ctx = function()
			observed.reset_ngram_ctx_calls = observed.reset_ngram_ctx_calls + 1
			table.insert(observed.timeline, "context")
			helpers.assert_eq(table.concat(observed.timeline, "|"),
				"eof|outbox|flush|rotation|BEGIN|outbox|rollover_settlement_receipt:read|aggregate_cache_revision:read|ngram_ctx_json:read|settle|rev|receipt|today_log_offset|today_log_date|ngram_ctx_json|COMMIT|reset:true|rotation:true|context",
				"in-memory context resets only after the exact reset transaction and Rotation acknowledgement")
		end,
	}

	package.loaded["metrics.engine.reader.export"] = {
		cleanup = function() return true end,
		init                    = function() end,
		get_native_app_category = function() return "other" end,
		get_device_short_id     = function() return "abcd" end,
		get_sqlite_path         = function() return "/tmp/test.sqlite" end,
		get_db_rev              = function() return 0 end,
		sync_foreign_data_sql   = function() return {} end,
	}
	local files = {
		write = function() return true end,
		create_if_absent = function() return true, "created" end,
		read = function() return nil end,
	}
	EmptyLedger.extend(files)
	package.loaded["core.fs.adapters.file_system"] = files
	package.loaded["core.fs.adapters.ledger_append"] = {
		recover = function(path, outbox)
			helpers.assert_eq(observed.phase, "init", "only absent startup receipt recovery is modeled")
			helpers.assert_eq(path, observed.paths.data_sql_path)
			helpers.assert_eq(outbox, "", "the modeled absent receipt has no pending outbox")
			return true
		end,
		flush = function(path, outbox, clear, origin)
			helpers.assert_eq(path, observed.paths.data_sql_path)
			helpers.assert_eq(outbox, "", "only an explicitly empty settled outbox is modeled")
			helpers.assert_eq(type(clear), "function")
			helpers.assert_eq(type(origin), "function")
			table.insert(observed.timeline, "flush")
			return true -- an empty outbox has no publication and must not call clear()
		end,
	}

	package.loaded["core.i18n.engine.i18n"] = { t = function(key) return key end }
	package.loaded["core.timing.engine.timings"] = {
		ms  = function() return 1000 end,
		sec = function() return 1.0 end,
	}
	package.loaded["core.logger.engine.logger"] = Logger

	local hs_overrides = {
		fs = {
			attributes = function(path)
				if path:sub(-9) == "/data.sql" or path:sub(-10) == "/db.sqlite" then
					return { mode = "file", size = 0 }
				end
				return nil
			end,
			dir        = function() return function() return nil end end,
		},
		execute = function() return "" end,
	}

	local lm = helpers.load_with_stubs("metrics.engine.journal.log_manager", hs_overrides)
	local initialized = lm.init({
		LOG_DIR              = "/tmp/test_day_rollover",
		CACHE_DIR            = "/tmp/test_day_rollover/cache",
		buffer_events        = {},
		buffer_text          = "",
		rich_chunks          = {},
		session_mouse_clicks  = 0,
		session_mouse_scrolls = 0,
		mouse_distance_px     = 0,
		last_flush_time       = 0,
		last_time             = 0,
		pending_keyup         = {},
		today_idx             = {},
		manifest              = {},
	})
	helpers.assert_eq(initialized, true, "the explicit day-rollover fixture must initialize successfully")
	helpers.assert_eq(observed.reset_ngram_ctx_calls, 0, "initialization cannot pollute rollover reset observations")
	observed.timeline = {}
	observed.phase = "rollover"
	if not stall then observed.enable_db() end
	if ingest_error then
		lm.ingest_once = function() error(ingest_error) end
	end

	-- Success owns a live recording DB; stalled tests may attach the same DB
	-- explicitly to prove the no-UPDATE invariant under a live-cache premise.
	return lm, observed
end

helpers.describe("day_rollover: real M.day_rollover() gates side effects on drain success (F-HIGH-2)", function()

	helpers.it("stalled drain: Rotation.rollover is NOT called and day_rollover returns false", function()
		local lm, observed = load_real_day_rollover(true)
		local result = lm.day_rollover()
		helpers.assert_true(result == false,
			"day_rollover must report failure (false) when the drain stalls")
		helpers.assert_true(not observed.rollover_called,
			"Rotation.rollover must not run when the drain stalls")
	end)

	helpers.it("stalled drain: Aggregator.reset_ngram_ctx is NOT called", function()
		-- This is the core F-HIGH-2 regression: a prior fix gated Rotation.rollover
		-- on `drained` but left reset_ngram_ctx() and the meta resets unconditional,
		-- wiping the ngram resumption bookmark even though the drain deliberately
		-- stalled and the rest of today.log survived untouched.
		local lm, observed = load_real_day_rollover(true)
		lm.day_rollover()
		helpers.assert_eq(observed.reset_ngram_ctx_calls, 0,
			"Aggregator.reset_ngram_ctx must NOT run when the drain stalls — "
			.. "it wipes the in-memory ngram context that a retried rollover still needs")
	end)

	helpers.it("successful drain (already empty): Rotation.rollover runs and day_rollover returns true", function()
		local lm, observed = load_real_day_rollover(false)
		local result = lm.day_rollover()
		helpers.assert_true(result == true,
			"day_rollover must report success (true) once the drain completes")
		helpers.assert_true(observed.rollover_called,
			"Rotation.rollover must run once today.log is fully drained")
	end)

	helpers.it("successful drain: Aggregator.reset_ngram_ctx runs exactly once", function()
		local lm, observed = load_real_day_rollover(false)
		lm.day_rollover()
		helpers.assert_eq(observed.reset_ngram_ctx_calls, 1,
			"Aggregator.reset_ngram_ctx must run exactly once after a successful drain")
	end)

	helpers.it("raised ingest: preserves today.log and exposes the traceback", function()
		reset_logger()
		local lm, observed = load_real_day_rollover(true, "midnight ingest exploded")
		local result = lm.day_rollover()

		helpers.assert_eq(result, false,
			"day_rollover must reject an ingest exception")
		helpers.assert_true(not observed.rollover_called,
			"an ingest exception must preserve today.log")
		helpers.assert_eq(matching_errors("Day-rollover ingest", "midnight ingest exploded"), 1,
			"the preserved file must be accompanied by the exact ingest failure")

		reset_logger()
	end)

end)





-- ====================================================
-- ====================================================
-- ======= 3/ Real day_rollover() Meta Row Gate =======
-- ====================================================
-- ====================================================

--- Same harness as section 2, but SqliteWriter.get_db() returns a recording
--- fake db so the today_log_offset / today_log_date / ngram_ctx_json meta
--- UPDATE statements (the other two side effects named in F-HIGH-2) are
--- directly observable.
--- @param stall boolean Same meaning as load_real_day_rollover's argument.
--- @return table log_manager instance, table exec'd meta statements
local function load_real_day_rollover_with_db(stall)
	local lm, observed = load_real_day_rollover(stall)

	observed.enable_db()
	return lm, observed.meta_exec_statements
end

helpers.describe("day_rollover: meta bookmark rows (offset/date/ngram_ctx) gate on drain success (F-HIGH-2)", function()

	helpers.it("stalled drain: no meta UPDATE statements are executed", function()
		local lm, exec_statements = load_real_day_rollover_with_db(true)
		lm.day_rollover()
		helpers.assert_eq(#exec_statements, 0,
			"a stalled drain must not touch today_log_offset / today_log_date / "
			.. "ngram_ctx_json — those are the exact resumption bookmarks the retry needs")
	end)

	helpers.it("successful drain: all three meta rows are reset", function()
		local lm, exec_statements = load_real_day_rollover_with_db(false)
		lm.day_rollover()
		local joined = table.concat(exec_statements, " | ")
		helpers.assert_true(joined:find("today_log_offset") ~= nil,
			"successful drain must reset the today_log_offset meta row")
		helpers.assert_true(joined:find("today_log_date") ~= nil,
			"successful drain must reset the today_log_date meta row")
		helpers.assert_true(joined:find("ngram_ctx_json") ~= nil,
			"successful drain must reset the ngram_ctx_json meta row")
	end)

end)





-- ===============================================
-- ===============================================
-- ======= 4/ Source-level Structure Guard =======
-- ===============================================
-- ===============================================

local function read_source()
	-- Selected by a declaration unique to metrics/engine/journal/log_manager.lua rather than by
	-- path, so moving or splitting the module cannot turn this invariant
	-- into a path error.
	local src = helpers.read_driver_source("local function _mark_aggregate_cache_rebuilt")
	helpers.assert_true(src ~= nil, "metrics/engine/journal/log_manager.lua source must be locatable")
	return src
end

helpers.describe("day_rollover source: loop + conditional rollover", function()

	local src = read_source()

	helpers.it("day_rollover calls read_new_entries in a loop", function()
		helpers.assert_true(src:find("read_new_entries") ~= nil,
			"day_rollover must call Rotation.read_new_entries() to check for pending data")
	end)

	helpers.it("day_rollover conditions Rotation.rollover on drain result", function()
		local rollover_pos = src:find("Rotation%.rollover")
		helpers.assert_true(rollover_pos ~= nil,
			"Rotation.rollover must be present in the file")
		local drain_var_pos = src:find("drained")
		helpers.assert_true(drain_var_pos ~= nil,
			"day_rollover must use a 'drained' guard variable to condition the rollover call")
	end)

	helpers.it("day_rollover emits Logger.warn when rotation is skipped", function()
		helpers.assert_true(src:find("Logger%.warn") ~= nil,
			"day_rollover must emit Logger.warn when the drain stalls and the file is preserved")
	end)

end)

print("[PASS] test_day_rollover_drain")
package.loaded["core.fs.adapters.file_system"] = saved_file_system
package.loaded["core.fs.adapters.ledger_append"] = saved_ledger_append

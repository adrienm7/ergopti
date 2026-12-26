--- tests/unit/metrics/engine/log_manager/test_ledger_a_partitions.lua

--- ==============================================================================
--- MODULE: Ledger Device Partition Tests
--- DESCRIPTION:
--- What rebuilding one device's statistics keeps apart from the others, and what
--- a refused cleanup of its old totals leaves in place.
---
--- FEATURES & RATIONALE:
--- 1. Rows walked over totals that were not cleared are counted twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")
local Ledger = require("tests.support.metrics.ledger_a_world")

local logged = World.logged

--- Fails the test instead of looping when a refused delete is retried for ever.
local LOOP_BOUND = 50

--- Gives one derived table more than one batch of rows for every device.
local function large_partition(world)
	local open = world.open
	world.open = function()
		local opened = open()
		local nrows, probes = opened.db.nrows, 0
		function opened.db:nrows(sql)
			if sql:find("^SELECT 1 AS left_over FROM agg_app_day ") then
				probes = probes + 1
				if probes > LOOP_BOUND then error("the cleanup never ended") end
				local done = false
				return function()
					if not done then done = true; return { left_over = 1 } end
				end
			end
			return nrows(self, sql)
		end
		return opened
	end
end

--- Refuses the statements starting with `prefix`.
local function refusing(prefix)
	return function(world) world.refuse_stage = function(sql) return sql:sub(1, #prefix) == prefix end end
end





-- ========================================
-- ========================================
-- ======= 1/ Another Device's Rows =======
-- ========================================
-- ========================================

helpers.describe("the rebuild of a device whose rows just arrived", function()
	helpers.it("counts them under that device and leaves this Mac's typing context", function()
		Ledger.foreign({ typing = Ledger.rows(70) }, function(_, world)
			helpers.assert_eq({ world.verdict, world.published_rows, world.current_device }, { true, 70, "mine" })
			helpers.assert_eq({ world.walk_devices[1], world.walk_devices[70] }, { "other", "other" })
			helpers.assert_eq({ world.walk_ctx[1], world.ctx }, { "empty", { word = "live" } })
			helpers.assert_true(world.publications[1].sql:find('\'{"word":"live"}\' WHERE key=\'ngram_ctx_json\'',
				1, true) ~= nil)
		end)
	end)

	helpers.it("hands the live context back when its walk fails", function()
		Ledger.foreign({ typing = Ledger.rows(2) }, function(_, world)
			helpers.assert_eq({ world.verdict, #world.publications }, { false, 0 })
			helpers.assert_eq({ world.current_device, world.ctx }, { "mine", { word = "live" } })
		end, function(world) world.flush_refused = true end)
	end)

	helpers.it("drops a context it could not save when the walk fails", function()
		Ledger.foreign({ typing = Ledger.rows(2) }, function(_, world)
			helpers.assert_eq({ world.verdict, world.ctx }, { false, {} })
		end, function(world)
			world.flush_refused = true
			local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
			local cyclic = {}
			cyclic.self = cyclic
			aggregator.get_ngram_ctx = function() return cyclic end
		end)
	end)

	helpers.it("is refused, untouched, once the writer was replaced", function()
		Ledger.foreign({ typing = Ledger.rows(1) }, function(_, world)
			helpers.assert_eq(world.verdict, false)
			helpers.assert_true(logged(world, "the canonical writer handle changed before the rebuild") ~= nil)
			helpers.assert_eq(table.concat(world.db.sql, "\n"):find("BEGIN IMMEDIATE", 1, true), nil)
		end, function(world)
			local writer = package.loaded["metrics.engine.journal.sqlite_writer"]
			local sync = world.sync
			world.sync = function(on_applied)
				local get_db = writer.get_db
				writer.get_db = function() return {} end
				local synced = sync(on_applied)
				writer.get_db = get_db
				return synced
			end
			world.db.sql = {}
		end)
	end)

	for _, id in ipairs({ ".", "..", "/other", "\\other", "oth\0er", "\0other", "a/b" }) do
		helpers.it("refuses the folder name " .. string.format("%q", id), function()
			Ledger.foreign({ typing = Ledger.rows(1) }, function(_, world)
				helpers.assert_eq(logged(world, "Foreign partition rebuild failed"), "warn Foreign partition rebuild failed"
					.. " at typing rollover facts of the foreign partition 1 of 1: raw device has no canonical folder identity.")
				helpers.assert_eq(#world.publications, 0)
			end, function(world)
				world.foreign_id = id
				world.attributes = function() return { mode = "file", size = 0 } end
			end)
		end)
	end

	helpers.it("ignores stored rows that name no device", function()
		World.with(function(world)
			Ledger.stage(world, {})
			World.outdated(world)
			world.rows["SELECT DISTINCT device_id"] = { {}, { device_id = "" }, { device_id = 7 } }
		end, function(_, world)
			helpers.assert_eq(#world.publications, 1)
			helpers.assert_true(world.publications[1].device:find("mine", 1, true) ~= nil)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Clearing Old Totals =======
-- ======================================
-- ======================================

helpers.describe("a refused cleanup of the old totals", function()
	for _, case in ipairs({
		{ "cannot begin", "BEGIN TRANSACTION;" }, { "cannot commit", "COMMIT;" },
	}) do
		helpers.it("counts nothing on top of them when it " .. case[1], function()
			Ledger.rebuild({ typing = Ledger.rows(1) }, function(_, world)
				helpers.assert_eq({ #world.entries, #world.publications }, { 0, 0 })
			end, refusing(case[2]))
		end)
	end

	-- A case: what is refused, the database's own words, and what the log names
	for _, case in ipairs({
		{ "a DELETE", "DELETE FROM", "disk I/O error", "disk I/O error" },
		{ "the COMMIT", "COMMIT;", "disk I/O error", "disk I/O error" },
		{ "a DELETE without a reason", "DELETE FROM", nil, "cannot clear agg_app_day" },
		{ "the COMMIT without a reason", "COMMIT;", nil, "cannot commit derived cleanup" },
		{ "a large cleanup's begin", "BEGIN TRANSACTION;", nil, "cannot begin derived cleanup", true },
		{ "a large cleanup's delete", "DELETE FROM agg_app_day ", nil, "cannot clear agg_app_day", true },
		{ "a large cleanup's commit", "COMMIT;", nil, "cannot commit derived cleanup", true },
	}) do
		helpers.it("names '" .. case[4] .. "' when " .. case[1] .. " is refused", function()
			Ledger.rebuild({ typing = Ledger.rows(1) }, function(_, world)
				local line = logged(world, "error Cannot clear derived device rows:")
				helpers.assert_true(line ~= nil and line:find(case[4], 1, true) ~= nil, tostring(line))
				helpers.assert_eq({ #world.entries, world.stage.open }, { 0, false })
			end, function(world)
				if case[5] then large_partition(world) end
				refusing(case[2])(world)
				world.stage_errmsg = case[3]
			end)
		end)
	end

	helpers.it("reports a rollback the database refuses as well", function()
		Ledger.rebuild({ typing = Ledger.rows(1) }, function(_, world)
			helpers.assert_eq(logged(world, "Derived row cleanup rollback failed"),
				"error Derived row cleanup rollback failed: SQLite result 1.")
		end, function(world)
			large_partition(world)
			world.refuse_stage = function(sql) return sql == "COMMIT;" or sql == "ROLLBACK;" end
			world.stage_errmsg = nil
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ The Rebuild Fence =======
-- ====================================
-- ====================================

helpers.describe("the fence before a rebuild", function()
	for _, case in ipairs({
		{ "rebuild fence refused: refused", function(world) world.refuse = "BEGIN IMMEDIATE;" end },
		{ "source changed", function(world) world.source_changed = true end },
		{ "cannot observe fenced source", function(world)
			local witnesses = 0
			package.loaded["metrics.engine.reader.rebuild_snapshot"].witness = function()
				witnesses = witnesses + 1
				if witnesses < 3 then return {} end
			end
		end },
	}) do
		helpers.it("says " .. case[1], function()
			Ledger.foreign({ typing = Ledger.rows(1) }, function(_, world)
				helpers.assert_true(logged(world, case[1]) ~= nil, case[1])
				helpers.assert_eq(world.verdict, false)
			end, case[2])
		end)
	end
end)





-- ===========================================
-- ===========================================
-- ======= 4/ A Ledger Not Yet Written =======
-- ===========================================
-- ===========================================

--- The batch of row 1 still waiting in the cache for an empty ledger.
local function waiting_batch()
	return "BEGIN TRANSACTION;\nINSERT OR IGNORE INTO events_typing(device_id,id,ts) VALUES ('mine',1,'t');\nCOMMIT;\n"
end

--- Rebuilds rows whose ledger is still empty, `outbox` waiting to reach it.
local function unwritten(outbox, body)
	Ledger.rebuild({ typing = Ledger.rows(1), outbox = outbox }, body, function(world)
		world.attributes = function() return { mode = "file", size = 0 } end
	end)
end

helpers.describe("rows that wait to reach the ledger", function()
	helpers.it("are rebuilt when the waiting batch holds them all", function()
		unwritten(waiting_batch(), function(_, world) helpers.assert_eq(#world.publications, 1) end)
	end)

	for _, case in ipairs({
		{ "is torn after its end", waiting_batch() .. "X" },
		{ "crosses a day change", waiting_batch() .. "-- === day rollover 2026-03-04 -> 2026-03-05 ===\n" },
		{ "cannot be read", "BEGIN TRANSACTION;\n/* note */\nCOMMIT;\n" .. waiting_batch() },
		{ "holds other rows", (waiting_batch():gsub("'mine',1,", "'mine',2,")) },
	}) do
		helpers.it("are refused when the waiting batch " .. case[1], function()
			unwritten(case[2], function(_, world) helpers.assert_eq(#world.publications, 0) end)
		end)
	end

	helpers.it("deletes no total when the database refuses the transaction", function()
		Ledger.rebuild({ typing = Ledger.rows(1) }, function(_, world)
			helpers.assert_eq(table.concat(world.stage_sql, "\n"):find("DELETE FROM", 1, true), nil)
		end, refusing("BEGIN TRANSACTION;"))
	end)
end)

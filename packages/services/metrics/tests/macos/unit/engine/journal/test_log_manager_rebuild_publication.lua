--- tests/unit/metrics/engine/journal/test_log_manager_rebuild_publication.lua

--- ==============================================================================
--- MODULE: Aggregate Rebuild Admission And Publication Tests
--- DESCRIPTION:
--- Which ledgers let a rebuild start, what each refused publication step says, and
--- what a foreign partition rebuild may certify.
---
--- FEATURES & RATIONALE:
--- 1. A rebuild that runs on unproved facts counts a day twice or drops it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged
local TYPING = "SELECT ts, app, title, layout, events_json"
local MAX_ID = "SELECT MAX(id) AS max_id FROM events_typing WHERE"
local OUTBOX_IDS = "SELECT id FROM events_typing WHERE"
local LEDGER = "/virtual/metrics/by_device/mine/data.sql"

local function insert(id)
	return "INSERT OR IGNORE INTO events_typing (device_id, id, app) VALUES ('mine', " .. id .. ", 'x');\n"
end

local function batch(body) return "BEGIN TRANSACTION;\n" .. body .. "COMMIT;\n" end

local MARKER = "-- === day rollover 2026-03-03 -> 2026-03-04 ===\n"

--- Starts an outdated cache holding typing ids up to max_id.
local function rebuild(max_id, ledger, body, before)
	World.with(function(world)
		World.known_device(world)
		World.outdated(world)
		world.stage_rows = { [MAX_ID] = { { max_id = max_id } } }
		world.attributes = function(path)
			if path == LEDGER then return ledger and { mode = "file", size = #ledger } or nil end
			return { mode = "file", size = 1 }
		end
		world.read = function(path) if path == LEDGER then return ledger end end
		if before then before(world) end
	end, body)
end

local function refused(world, detail)
	helpers.assert_true(logged(world, "error Aggregate cache recovery failed at typing rollover facts of the local") ~= nil)
	helpers.assert_true(logged(world, detail) ~= nil, detail)
	helpers.assert_eq(#world.publications, 0)
end

local function outbox(world, content, ids)
	world.stage_rows.local_data_sql_outbox = { { value = content } }
	local rows = {}
	for index, id in ipairs(ids) do rows[index] = { id = id } end
	world.stage_rows[OUTBOX_IDS] = rows
end





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

helpers.describe("retained typing without a canonical ledger", function()
	for _, case in ipairs({ { "is missing", nil }, { "is empty", "" } }) do
		helpers.it("refuses the rebuild when the ledger " .. case[1], function()
			rebuild(1, case[2], function(_, world)
				refused(world, "retained typing has no canonical ledger or complete local outbox")
			end)
		end)
	end

	for _, case in ipairs({
		{ "holds every row", true, batch(insert(1) .. insert(2)), { 1, 2 } },
		{ "misses a row", false, batch(insert(1)), { 1, 2 } },
		{ "ends inside a batch", false, batch(insert(1)) .. "BEGIN TRANSACTION;\n", { 1 } },
		{ "carries a rollover", false, batch(insert(1)) .. MARKER .. batch(insert(2)), { 1, 2 } },
	}) do
		helpers.it((case[2] and "rebuilds" or "refuses") .. " when the outbox " .. case[1], function()
			rebuild(2, nil, function(_, world)
				helpers.assert_eq(#world.publications, case[2] and 1 or 0)
			end, function(world) outbox(world, case[3], case[4]) end)
		end)
	end

	helpers.it("refuses a ledger that cannot be read whole", function()
		rebuild(1, batch(insert(1)), function(_, world)
			refused(world, "canonical typing ledger could not be read completely")
		end, function(world) world.read = function() return "short" end end)
	end)

	for _, id in ipairs({ ".", "..", "a/b", "a\\b", "a\0b" }) do
		helpers.it("never reads a folder for the device " .. string.format("%q", id), function()
			rebuild(1, batch(insert(1)), function(_, world)
				helpers.assert_true(logged(world, "raw device has no canonical folder identity") ~= nil)
				helpers.assert_eq(#world.publications, 0)
			end, function(world)
				world.rows["SELECT DISTINCT device_id"] = { { device_id = id } }
			end)
		end)
	end
end)

helpers.describe("typing rows against the ledger's rollovers", function()
	local marked = batch(insert(1)) .. MARKER .. batch(insert(2))

	helpers.it("refuses rows ahead of the ledger that the outbox does not own", function()
		rebuild(3, marked, function(_, world)
			refused(world, "typing ahead of canonical rollover facts is not owned by the local outbox")
		end)
	end)

	helpers.it("admits rows ahead of the ledger that the outbox owns", function()
		rebuild(3, marked, function(_, world)
			helpers.assert_eq(#world.publications, 1)
		end, function(world) outbox(world, batch(insert(3)), { 3 }) end)
	end)

	helpers.it("warns where typing ids restart, and still rebuilds", function()
		rebuild(5, batch(insert(5)) .. MARKER .. batch(insert(5)), function(_, world)
			helpers.assert_true(logged(world, "warn Typing ids restart at ledger byte") ~= nil)
			helpers.assert_true(logged(world, "(id 5 after rollover bound 5)") ~= nil)
			helpers.assert_eq(#world.publications, 1)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Publication =======
-- ==============================
-- ==============================

helpers.describe("a refused publication", function()
	for _, case in ipairs({
		{ "cannot observe the source", "failed at cannot observe the source revision",
			function(world) world.blind = true end },
		{ "finds the source changed at the fence", "failed at rebuild fence:",
			function(world) world.source_changed = true end },
		{ "cannot commit the fence", "cannot commit rebuild fence: refused", function(world) world.refuse = "COMMIT;" end },
		{ "cannot revoke the old certificate", "cannot revoke old certificate",
			function(world) world.refuse = "VALUES('aggregate_cache_revision','0')" end },
		{ "sees the source change after the fence", "failed at source changed between the fence and the snapshot",
			function(world)
				local snapshot = package.loaded["metrics.engine.reader.rebuild_snapshot"]
				local calls = 0
				snapshot.same = function() calls = calls + 1; return calls == 1 end
			end },
		{ "cannot publish", "failed at publication of the local partition 1 of 1: disk full",
			function(world) world.publish = function() return false, nil, false, "disk full" end end },
		{ "cannot drop the staged rows", "cannot drop the published staging rows of the local partition 1 of 1 from ngram_chars",
			function(world) world.stage_refuse = "DELETE FROM temp.ngram_chars " end },
		{ "cannot close its copy", "failed at the reconstruction snapshot could not be closed",
			function(world) world.close_refused = true end },
		{ "cannot encode the typing context", "failed at cannot encode the rebuilt typing context:",
			function(world)
				world.stage_rows[TYPING] = { { id = 1, ts = "2026-03-04 10:00:00.000", events_json = "[]" } }
				package.loaded["metrics.engine.aggregator.aggregator"].walk_typing = function()
					local cyclic = {}
					cyclic.self = cyclic
					world.ctx = cyclic
				end
			end },
	}) do
		helpers.it("says why when the rebuild " .. case[1], function()
			rebuild(nil, nil, function(manager, world)
				helpers.assert_true(logged(world, case[2]) ~= nil, case[2])
				helpers.assert_true(logged(world, "raw events remain durable for retry.") ~= nil)
				helpers.assert_nil(logged(world, "success Rebuilt aggregate cache"))
				helpers.assert_eq(manager.is_recovering(), false)
			end, case[3])
		end)
	end

	for _, case in ipairs({
		{ "the fence cannot be rolled back", function(world)
			local calls = 0
			package.loaded["metrics.engine.reader.rebuild_snapshot"].same = function() calls = calls + 1 end
			world.refuse = "ROLLBACK;"
		end },
		{ "the publication poisons it", function(world)
			world.publish = function() return false, nil, true, "uncertain" end
		end },
		{ "the snapshot poisons it", function(world)
			world.open = function() return nil, "uncertain", true end
		end },
	}) do
		helpers.it("quarantines the cache when " .. case[1], function()
			rebuild(nil, nil, function(_, world)
				helpers.assert_eq(world.quarantines, 1)
			end, case[2])
		end)
	end
end)





-- ====================================
-- ====================================
-- ======= 3/ Foreign Partition =======
-- ====================================
-- ====================================

--- Ingests once with another computer's rows waiting to be rebuilt.
local function foreign(revision, before, body)
	World.with(World.known_device, function(manager, world)
		world.rows.aggregate_cache_revision = { { value = revision } }
		world.sync = function(on_applied)
			world.applied = on_applied("other")
			return {}
		end
		before(world)
		world.db.sql = {}
		manager.ingest_once()
		body(world)
	end)
end

helpers.describe("the rebuild of another computer's partition", function()
	for _, case in ipairs({ { "a current cache", "6", true }, { "an older cache", "5", false } }) do
		helpers.it("certifies " .. case[1] .. ": " .. tostring(case[3]), function()
			foreign(case[2], function() end, function(world)
				helpers.assert_eq({ world.applied, #world.publications, world.publications[1].device },
					{ true, 1, "'other'" })
				local sql = world.publications[1].sql
				helpers.assert_eq(sql:find("WHERE key='aggregate_cache_revision'", 1, true) ~= nil, case[3])
				helpers.assert_true(sql:find("DELETE FROM meta WHERE key='aggregate_unread:other';", 1, true) ~= nil)
				helpers.assert_nil(logged(world, "Foreign partition rebuild failed"))
			end)
		end)
	end

	helpers.it("warns with the cause and keeps no half-walked totals", function()
		local pending = {}
		foreign("6", function(world)
			local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
			aggregator.walk_typing = function() pending[#pending + 1] = "row" end
			aggregator.reset_batch = function() pending = {} end
			world.stage_rows[TYPING] = { { id = 1, ts = "2026-03-04 10:00:00.000", events_json = "[]" },
				{ id = 2, ts = "2026-03-04 10:00:00.000", events_json = "[1]" } }
		end, function(world)
			helpers.assert_true(logged(world, "warn Foreign partition rebuild failed at walk of the foreign partition") ~= nil)
			helpers.assert_eq({ world.applied, #pending }, { false, 0 })
		end)
	end)
end)

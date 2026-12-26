--- tests/unit/metrics/engine/journal/test_log_manager_tick_reports.lua

--- ==============================================================================
--- MODULE: Slow Tick, Dashboard Request And Cursor Reset Tests
--- DESCRIPTION:
--- The slow-tick line of every way an ingest ends, what the dashboard's Export
--- and Purge answer, and what a new key or a refused rotation reset leaves.
---
--- FEATURES & RATIONALE:
--- 1. The dashboard shows only the receipt: it must match what the store holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged
local MS = 1000 * 1000

local function turn(status, entry)
	return { entry and { { entry = entry, raw = "row" } } or {}, 30, status }
end

--- Makes the foreign phase of the next tick take 600 ms.
local function slow(world, change)
	world.sync = function()
		world.clock = world.clock + 600 * MS
		if change then change() end
		return {}
	end
end





-- =============================
-- =============================
-- ======= 1/ Slow Ticks =======
-- =============================
-- =============================

helpers.describe("a slow ingest tick", function()
	for _, case in ipairs({
		{ "its batch is published", turn("eof", { type = "shortcut" }) },
		{ "today.log has nothing new", turn("eof") },
		{ "today.log cannot be read", turn("failed") },
		{ "a row cannot be built", turn("eof", { type = "typing", poison = true }) },
		{ "its rows store nothing", turn("eof", { type = "typing", mute = true }) },
		{ "its transaction is refused", turn("eof", { type = "shortcut" }), "COMMIT;" },
		{ "the ledger refuses its batch", turn("eof", { type = "shortcut" }), nil, "ledger_refused" },
		{ "an earlier batch is still waiting", turn("eof"), nil, "ledger_refused", "older" },
	}) do
		helpers.it("is reported when " .. case[1], function()
			World.with(nil, function(manager, world)
				slow(world)
				world.turns, world.refuse = { case[2] }, case[3]
				if case[4] then world[case[4]] = true end
				if case[5] then world.rows.local_data_sql_outbox = { { value = case[5] } } end
				manager.ingest_once()
				helpers.assert_true(logged(world, "warn Slow ingest tick 600 ms") ~= nil)
			end)
		end)
	end

	helpers.it("is reported when the writer was quarantined under it", function()
		World.with(nil, function(manager, world)
			slow(world, function() world.closed = true end)
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_true(logged(world, "error Ingest stopped after its SQLite writer was quarantined.") ~= nil)
			helpers.assert_true(logged(world, "warn Slow ingest tick 600 ms") ~= nil)
		end)
	end)

	helpers.it("names its slow apply phase, its sizes and its metadata commands", function()
		World.with(function()
			local calls = 0
			package.loaded["diagnostics.adapters.metadata_command_stats"] = { snapshot = function()
				calls = calls + 1
				return calls * 2, calls * 40
			end }
		end, function(manager, world)
			package.loaded["metrics.engine.aggregator.aggregator"].flush = function()
				world.clock = world.clock + 700 * MS
				return true
			end
			world.turns = { turn("eof", { type = "shortcut" }) }
			manager.ingest_once()
			local line = logged(world, "warn Slow ingest tick 700 ms")
			helpers.assert_true(line ~= nil)
			for _, fragment in ipairs({ "apply=700", "metadata_commands=2 in 40 ms", "entries=1 statements=1" }) do
				helpers.assert_true(line:find(fragment, 1, true) ~= nil, fragment .. " in " .. line)
			end
		end)
	end)

	helpers.it("tells no listener when nothing was imported and the ledger refuses", function()
		World.with(nil, function(manager, world)
			local heard = 0
			helpers.assert_eq(manager.on_ingest_done(function() heard = heard + 1 end), true)
			world.rows.local_data_sql_outbox = { { value = "older" } }
			world.ledger_refused = true
			manager.ingest_once()
			helpers.assert_eq(heard, 0)
			helpers.assert_eq(manager.get_mac_serial(), "")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Dashboard Requests =======
-- =====================================
-- =====================================

local TOMBSTONE = "SELECT 1 FROM events_system WHERE action="
local ONE = { { mark = "1:4" } }

local function request(manager, kind, replies)
	return manager.request_metrics_maintenance(kind, function(ok, path, state)
		replies[#replies + 1] = { ok, path, state }
	end)
end

--- Counts how often the private copies of the history are removed.
local function watch_copies(removed)
	local calls = {}
	package.loaded["metrics.adapters.private_copies"].forget_purged = function()
		calls[#calls + 1] = true
		return removed
	end
	return calls
end

helpers.describe("a purge from the store or from another computer", function()
	-- How many purge rows the store holds, and the last one inserted
	local HANDLED = "SELECT value FROM meta WHERE key='metrics_purge_copies_removed'"

	helpers.it("removes this Mac's saved copies for a purge row it did not ask for", function()
		World.with(nil, function(manager, world)
			local calls = watch_copies(true)
			world.rows["COUNT(*)"] = ONE
			manager.ingest_once()
			helpers.assert_eq(#calls, 1)
		end)
	end)

	helpers.it("removes them once: a purge already handled is left alone", function()
		World.with(nil, function(manager, world)
			local calls = watch_copies(true)
			world.rows["COUNT(*)"] = ONE
			world.rows[HANDLED] = { { value = "1:4" } }
			manager.ingest_once()
			helpers.assert_eq(#calls, 0)
		end)
	end)

	helpers.it("removes them for another computer's purge dated before the one handled", function()
		World.with(nil, function(manager, world)
			local calls = watch_copies(true)
			-- Its row arrives second, so the newest instant in the store has not moved
			world.rows["MAX(json_extract"] = { { utc = "2026-03-04 10:00:00.000" } }
			world.rows["COUNT(*)"] = { { mark = "2:9" } }
			world.rows[HANDLED] = { { value = "2026-03-04 10:00:00.000" } }
			manager.ingest_once()
			helpers.assert_eq(#calls, 1)
		end)
	end)

	helpers.it("says a purge is done while a copy stays", function()
		World.with(nil, function(manager, world)
			watch_copies(false)
			world.rows[TOMBSTONE] = { {} }
			world.rows["COUNT(*)"] = { { mark = "1:4" } }
			local replies = {}
			helpers.assert_eq(request(manager, "purge", replies), true)
			helpers.assert_eq(replies, { { true, nil, "held" } })
		end)
	end)

	helpers.it("says a purge is recorded when the writer stops before it applied", function()
		World.with(nil, function(manager, world)
			world.ingest_blocked = true
			local replies = {}
			manager.ingest_once = function() end
			helpers.assert_eq(request(manager, "purge", replies), true)
			manager.stop()
			helpers.assert_eq(replies, { { false, nil, "recorded" } })
		end)
	end)
end)

helpers.describe("the saved typing context after a purge made elsewhere", function()
	helpers.it("empties the saved typing context, which holds the words being typed", function()
		World.with(nil, function(manager, world)
			watch_copies(true)
			world.rows["COUNT(*)"] = ONE
			world.db.sql = {}
			manager.ingest_once()
			local emptied, recorded
			for index, sql in ipairs(world.db.sql) do
				if sql == "UPDATE meta SET value='{}' WHERE key='ngram_ctx_json';" then emptied = index end
				if sql:find("'metrics_purge_copies_removed'", 1, true) and sql:find("INSERT", 1, true) then
					recorded = index
				end
			end
			helpers.assert_true(emptied ~= nil, "a restart would bring the purged words back")
			helpers.assert_true(recorded ~= nil and emptied < recorded, "recorded only once it is empty")
		end)
	end)

	helpers.it("tries again at the next tick while the saved context cannot be emptied", function()
		World.with(nil, function(manager, world)
			local calls = watch_copies(true)
			world.rows["COUNT(*)"] = ONE
			world.refuse = "value='{}' WHERE key='ngram_ctx_json'"
			world.db.sql = {}
			manager.ingest_once()
			for _, sql in ipairs(world.db.sql) do
				helpers.assert_true(sql:find("INSERT OR REPLACE INTO meta", 1, true) == nil, sql)
			end
			helpers.assert_eq(#calls, 1)
		end)
	end)
end)

helpers.describe("the new-trigger accounting after a purge", function()
	local Roi = require("metrics.engine.privacy.trigger_roi")
	local CONTEXT = { app = "Editor", window = 1, title = "t", timestamp = "2026-03-04 10:00:00.000" }
	local function unknown() return false end
	local DAY_MS = 24 * 60 * 60 * 1000

	--- Types a word `times` times, then purges on another computer.
	local function purged(times, body)
		World.with(nil, function(manager, world, state)
			watch_copies(true)
			state.trigger_roi = Roi.new(0, true)
			for _ = 1, times do Roi.text(state.trigger_roi, "qzjwkv ", CONTEXT, unknown) end
			Roi.hotstring(state.trigger_roi, "wkv", "replacement", false, 0, "Editor", CONTEXT.timestamp)
			world.rows["COUNT(*)"] = ONE
			manager.ingest_once()
			body(state.trigger_roi)
		end)
	end

	helpers.it("counts no word typed before it toward a suggestion", function()
		purged(2, function(roi)
			Roi.text(roi, "qzjwkv ", CONTEXT, unknown)
			helpers.assert_eq(roi.pending, {})
			helpers.assert_eq({ roi.saved, roi.fired }, { 0, 0 })
		end)
	end)

	helpers.it("never names a trigger used only before it", function()
		purged(3, function(roi)
			Roi.tick(roi, 31 * DAY_MS, "Editor", CONTEXT.timestamp)
			helpers.assert_eq(roi.pending, {})
		end)
	end)
end)

helpers.describe("a dashboard Purge", function()
	for _, case in ipairs({
		{ "succeeds once its tombstone is stored", true, true, "success Metrics purge done." },
		-- The store is purged whatever stays behind: the page must drop its data
		{ "answers purged and reports a saved read that stays", true, false,
			"error A copy of the purged history could not be removed", true },
		{ "is refused when the ingest settles without it", false, true,
			"error Metrics purge refused; the store is unchanged." },
	}) do
		helpers.it(case[1], function()
			World.with(nil, function(manager, world)
				package.loaded["metrics.engine.studio_snapshot"].retire = function() return case[3] end
				world.rows[TOMBSTONE] = case[2] and { {} } or nil
				world.rows["COUNT(*)"] = case[2] and { { mark = "1:4" } } or nil
				local replies = {}
				helpers.assert_eq(request(manager, "purge", replies), true)
				local purged = case[5]
				if purged == nil then purged = case[2] and case[3] end
				helpers.assert_eq(replies, { { purged, nil, case[5] == true and "held" or nil } })
				helpers.assert_eq(world.appended[1].action, "metrics_purge")
				helpers.assert_true(logged(world, case[4]) ~= nil, case[4])
			end)
		end)
	end

	helpers.it("waits while its batch has not reached the ledger", function()
		World.with(nil, function(manager, world)
			world.ledger_refused = true
			world.rows.local_data_sql_outbox = { { value = "older" } }
			local replies = {}
			request(manager, "purge", replies)
			helpers.assert_eq(replies, {})
			helpers.assert_eq(request(manager, "export", replies), false, "one request at a time")
		end)
	end)
end)

helpers.describe("a dashboard Export", function()
	helpers.it("copies the settled store and answers its path", function()
		World.with(nil, function(manager, world)
			local replies = {}
			helpers.assert_eq(request(manager, "export", replies), true)
			helpers.assert_eq(replies[1][1], true)
			local path = replies[1][2]
			local prefix = require("metrics.engine.maintenance").EXPORT_PREFIX
			helpers.assert_true(path:find("/" .. prefix, 1, true) ~= nil and path:match("%.sqlite$") ~= nil, path)
			helpers.assert_true(table.concat(world.db.sql, "\n"):find("VACUUM INTO '" .. path .. "'", 1, true) ~= nil)
		end)
	end)

	for _, case in ipairs({
		{ "the copy is refused", function(world) world.refuse = "VACUUM INTO" end, "Metrics export refused" },
		{ "there is no destination folder", function()
			package.loaded["core.fs.adapters.file_system"].exists = function() return false end
		end, "error Metrics export has no destination folder" },
	}) do
		helpers.it("answers false without a path when " .. case[1], function()
			World.with(nil, function(manager, world)
				case[2](world)
				local replies = {}
				request(manager, "export", replies)
				helpers.assert_eq(replies, { { false } })
				helpers.assert_true(logged(world, case[3]) ~= nil, case[3])
			end)
		end)
	end

	helpers.it("refuses an unknown kind or a missing callback", function()
		World.with(nil, function(manager, world)
			helpers.assert_eq(manager.request_metrics_maintenance("wipe", function() end), false)
			helpers.assert_eq(manager.request_metrics_maintenance("export"), false)
			helpers.assert_true(logged(world, "error Metrics maintenance needs a known kind") ~= nil)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Keys And Rotation =======
-- ====================================
-- ====================================

helpers.describe("a vault opened after sealed rows were left out", function()
	local function stale(world) world.rows["substr(key"] = { { key = "aggregate_unread:mine" } } end

	helpers.it("rebuilds before any further row is read", function()
		World.with(stale, function(manager, world)
			manager.reread_sealed()
			world.open = function()
				world.clock = world.clock + World.OVER_SLICE_NS
				coroutine.yield()
				return nil, "later"
			end
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_eq({ manager.is_recovering(), world.reads }, { true, 0 })
			helpers.assert_true(logged(world, "info A key was added") ~= nil)
		end)
	end)

	helpers.it("asks again when the old totals cannot be revoked", function()
		World.with(stale, function(manager, world)
			manager.reread_sealed()
			world.refuse = "SET value='0' WHERE key='aggregate_cache_revision'"
			manager.ingest_once()
			helpers.assert_eq(world.reads, 1)
			world.refuse = nil
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_true(logged(world, "info A key was added") ~= nil)
		end)
	end)
end)

helpers.describe("a refused rotation reset", function()
	local RECEIPT = { path = "/p", resolved = "/r", dev = 1, ino = 2, offset = 3, batch = "b" }

	local function reset_with(before, body)
		World.with(nil, function(manager, world)
			manager.day_rollover()
			before(world)
			world.db.sql = {}
			body(world.reset("2026-03-05", RECEIPT), world)
		end)
	end

	helpers.it("touches nothing when the typing context cannot be saved", function()
		reset_with(function(world)
			local cyclic = {}
			cyclic.self = cyclic
			world.ctx = cyclic
		end, function(answer, world)
			helpers.assert_eq({ answer, #world.db.sql }, { false, 0 })
		end)
	end)

	helpers.it("says why an older cache's certificate could not be revoked", function()
		reset_with(function(world)
			world.rows.aggregate_cache_revision = { { value = "5" } }
			world.refuse = "SET value='0' WHERE key='aggregate_cache_revision'"
		end, function(answer, world)
			helpers.assert_eq(answer, false)
			helpers.assert_true(logged(world, "cannot revoke old aggregate certification: refused") ~= nil)
		end)
	end)
end)





-- ============================================
-- ============================================
-- ======= 4/ Cache Of The Old Encoding =======
-- ============================================
-- ============================================

local PROGRESS = { revision = "6", devices = { "mine" }, cutoffs = {}, index = 1, stage = "typing" }

local function progress(change)
	local copy = {}
	for key, value in pairs(PROGRESS) do copy[key] = value end
	for key, value in pairs(change) do copy[key] = value end
	return require("hs.json").encode(copy)
end

--- Starts over a cache of the old token encoding holding the saved progress.
local function old_encoding(stored, body)
	World.with(function(world)
		world.rows.aggregate_cache_revision = { { value = "2" } }
		world.rows.aggregate_recovery_progress = { { value = stored() } }
		world.attributes = function(path)
			if not path:find(".bak", 1, true) then return { mode = "file", size = 1 } end
		end
	end, function(_, world) body(world) end)
end

helpers.describe("a cache of the old token encoding", function()
	for _, case in ipairs({
		{ "is not copied again while its rebuild is under way", false, {} },
		{ "is copied when the saved progress is from another revision", true, { revision = "5" } },
		{ "is copied when the saved progress lists no device", true, { devices = "mine" } },
		{ "is copied when the saved progress has no bounds", true, { cutoffs = 1 } },
		{ "is copied when the saved progress points past its devices", true, { index = 2 } },
		{ "is copied when the saved progress names an unknown stage", true, { stage = "other" } },
	}) do
		helpers.it(case[1], function()
			old_encoding(function() return progress(case[3]) end, function(world)
				helpers.assert_eq(logged(world, "warn Aggregate recovery progress is unreadable") ~= nil, case[2])
				helpers.assert_eq(logged(world, "info Metrics cache kept as") ~= nil, case[2])
			end)
		end)
	end

	helpers.it("reports a refused copy", function()
		World.with(function(world)
			world.rows.aggregate_cache_revision = { { value = "2" } }
			world.attributes = function(path)
				if not path:find(".bak", 1, true) then return { mode = "file", size = 1 } end
			end
			world.refuse = "VACUUM INTO"
		end, function(_, world)
			helpers.assert_true(logged(world, "error Cannot keep the metrics cache before its rebuild: refused.") ~= nil)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 5/ Re-entrant Drain =======
-- ===================================
-- ===================================

helpers.describe("a tick arriving while the journal is being written", function()
	helpers.it("writes the waiting row once", function()
		World.with(nil, function(manager, world)
			manager.log_shortcut("a", "A")
			world.on_append = function()
				world.on_append = nil
				manager.ingest_once()
			end
			World.fire(world)
			World.fire(world)
			helpers.assert_eq(#world.appended, 1)
		end)
	end)
end)

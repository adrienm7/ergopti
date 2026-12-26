--- tests/unit/metrics/engine/log_manager/test_ledger_a_replay.lua

--- ==============================================================================
--- MODULE: Ledger Replay And Ingest Safety Tests
--- DESCRIPTION:
--- That replaying the stored ledger into a new cache ends in the durable write
--- mode, publishes only what it replayed, and that a damaged record never ends
--- up in the ledger.
---
--- FEATURES & RATIONALE:
--- 1. A publication over a failed step starts ids again and drops keystrokes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")
local Ledger = require("tests.support.metrics.ledger_a_world")

local logged, fire = World.logged, World.fire
local DURABLE = "PRAGMA synchronous = FULL;"
local CANNOT_VERIFY = "error Local data.sql size or replay state could not be verified."

local function count(world, statement)
	local n = 0
	for _, sql in ipairs(world.db.sql) do
		if sql == statement then n = n + 1 end
	end
	return n
end

local function sql(world) return table.concat(world.db.sql, "\n") end

--- Runs a direct replay after a normal start.
local function direct(body, setup)
	World.with(nil, function(manager, world)
		world.db.sql, world.logs = {}, {}
		if setup then setup(world) end
		body(manager, world, function()
			return manager._replay_local_data_sql(world.db, { version = 1, offset = 0 })
		end)
	end)
end





-- =============================
-- =============================
-- ======= 1/ Durability =======
-- =============================
-- =============================

helpers.describe("the write mode after a replay", function()
	helpers.it("is restored once", function()
		World.with(function(world) World.replaying(world, 1) end, function(_, world)
			world.db.sql = {}
			fire(world)
			helpers.assert_eq(count(world, DURABLE), 1)
		end)
	end)

	helpers.it("blocks the publication while it cannot be restored", function()
		World.with(function(world) World.replaying(world, 1) end, function(manager, world)
			world.db.sql, world.refuse = {}, DURABLE
			fire(world)
			helpers.assert_eq(sql(world):find("today_log_offset", 1, true), nil)
			helpers.assert_eq(manager.ingest_once(), false)
		end)
	end)

	for _, case in ipairs({
		{ "a failing step", function() return "failed", "disk I/O error" end, nil },
		{ "a refused restore", function() return "done", { offset = 5 } end, DURABLE },
	}) do
		helpers.it("is asked for after " .. case[1] .. ", which the caller is told", function()
			direct(function(_, world, replay)
				local ok = replay()
				helpers.assert_eq(ok, false)
				helpers.assert_eq(count(world, DURABLE), 1)
			end, function(world)
				world.steps[1] = case[2]
				world.refuse = case[3]
			end)
		end)
	end

	helpers.it("rolls a refused batch back and names the database's answer", function()
		direct(function(_, world, replay)
			helpers.assert_eq(replay(), false)
			helpers.assert_eq(count(world, "ROLLBACK;"), 1)
			helpers.assert_eq(logged(world, "Local data.sql replay failed"),
				"error Local data.sql replay failed at byte 0: SQLite result 1.")
		end, function(world)
			world.db.errmsg = function() end
			world.refuse = "BAD BATCH"
			world.steps[1] = function(options) return "failed", select(2, options.exec("BAD BATCH")) end
		end)
	end)

	helpers.it("lasts a whole replay outside the recovery and reports its duration", function()
		local started = 0
		direct(function(_, world, replay)
			package.loaded["core.logger.engine.logger"].start = function() started = started + 1 end
			helpers.assert_eq(replay(), true)
			helpers.assert_eq(started, 1, "the closing line has its opening one")
			helpers.assert_true(logged(world, "in 1000000 ms.") ~= nil, tostring(logged(world, "Replayed")))
		end, function(world)
			world.steps[1] = function()
				world.clock = world.clock + 1000000 * 1000 * 1000
				return "done", { offset = 1 }
			end
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Steps And Progress =======
-- =====================================
-- =====================================

helpers.describe("the steps of a replay", function()
	helpers.it("may run one slice long inside the recovery, not at all outside it", function()
		local deadlines = {}
		World.with(function(world)
			World.replaying(world, 0)
			world.steps[1] = function(options)
				deadlines[1] = options.deadline - world.clock
				return "done", { offset = 0 }
			end
		end, function(manager, world)
			world.steps[1] = function(options)
				deadlines[2] = options.deadline - world.clock
				return "done", { offset = 0 }
			end
			manager._replay_local_data_sql(world.db, { version = 1, offset = 0 })
			helpers.assert_eq(deadlines, { 8 * 1000 * 1000, 0 })
		end)
	end)

	for _, case in ipairs({ { "every 32 MB", 32 * 1024 * 1024, true }, { "not before", 1024, false } }) do
		helpers.it("reports progress " .. case[1], function()
			direct(function(_, world, replay)
				replay()
				helpers.assert_eq(logged(world, "Local ledger replay: ") ~= nil, case[3])
			end, function(world)
				world.steps[1] = function(options) options.state.offset = case[2]; return "more" end
			end)
		end)
	end
end)

helpers.describe("a resume point and a ledger that cannot be trusted", function()
	for _, case in ipairs({
		{ "is missing", function() return nil end },
		{ "has no size", function() return { mode = "file" } end },
	}) do
		helpers.it("refuses a ledger that " .. case[1], function()
			direct(function(manager, world)
				local ok, cursor = manager._replay_local_data_sql(world.db, { version = 1, offset = case[3] or 0 })
				helpers.assert_eq({ ok, cursor.offset }, { false, 0 })
				helpers.assert_true(logged(world, CANNOT_VERIFY) ~= nil)
			end, function(world) world.attributes = case[2] end)
		end)
	end

	-- A purge or a repair can replace the ledger by a shorter one: refusing it
	-- kept the replay pending for ever, and nothing typed was ingested any more
	helpers.it("replays a ledger that shrank from its start", function()
		direct(function(manager, world)
			local state = { version = 1, offset = 9 }
			local ok = manager._replay_local_data_sql(world.db, state)
			helpers.assert_eq({ ok, state.offset <= 1 }, { true, true })
			helpers.assert_eq(logged(world, CANNOT_VERIFY), nil)
		end, function(world) world.attributes = function() return { mode = "file", size = 1 } end end)
	end)

	helpers.it("publishes a cursor at zero for an empty ledger", function()
		World.with(function(world)
			World.replaying(world, 0)
			world.attributes = function() return { mode = "file", size = 0 } end
			local exec = world.db.exec
			function world.db:exec(statement)
				if statement:find("today_log_offset", 1, true) then world.published_offset = statement end
				return exec(self, statement)
			end
		end, function(_, world)
			helpers.assert_eq(world.published_offset, "UPDATE meta SET value='0' WHERE key='today_log_offset';")
		end)
	end)

	for _, case in ipairs({
		{ "raises", function() error("cannot encode") end }, { "answers no text", function() return nil end },
	}) do
		helpers.it("refuses a fresh cache whose resume point " .. case[1], function()
			World.with(function(world)
				world.attributes = function(path)
					if path:find("db.sqlite", 1, true) then return nil end
					return { mode = "file", size = 1 }
				end
				local json = require("hs.json")
				local encode = json.encode
				world.hs = { json = { decode = json.decode, encode = function(value)
					if type(value) == "table" and value.version and value.offset == 0 then return case[2]() end
					return encode(value)
				end } }
			end, function(_, world)
				helpers.assert_eq(world.initialised, false)
			end)
		end)
	end

	helpers.it("saves and reads its resume point with well formed statements", function()
		World.with(function(world)
			World.replaying(world, 1)
			Ledger.strict_meta(world)
			local exec = world.db.exec
			function world.db:exec(statement)
				if not Ledger.well_formed(statement) then return 1 end
				return exec(self, statement)
			end
		end, function(manager, world)
			helpers.assert_eq({ world.initialised, manager.is_recovering() }, { true, true })
			helpers.assert_nil(logged(world, "could not be saved"))
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Older Caches =======
-- ===============================
-- ===============================

--- Starts over a cache of the old token encoding with the stored resume point.
local function old_cache(progress, body)
	local copies = {}
	World.with(function(world)
		World.outdated(world)
		world.rows.aggregate_cache_revision = { { value = "2" } }
		world.rows.aggregate_recovery_progress = progress and { { value = progress } } or nil
		Ledger.strict_meta(world)
		world.attributes = function(path)
			if path:find(".bak", 1, true) then return nil end
			return { mode = "file", size = 1 }
		end
		local exec = world.db.exec
		function world.db:exec(statement)
			if statement:find("^VACUUM INTO") then copies[#copies + 1] = statement end
			return exec(self, statement)
		end
	end, function(_, world) body(#copies, world) end)
end

helpers.describe("the copy kept before an old cache is rebuilt", function()
	helpers.it("is made when no rebuild was under way, without a warning", function()
		old_cache(nil, function(copies, world)
			helpers.assert_eq(copies, 1)
			helpers.assert_nil(logged(world, "Aggregate recovery progress is unreadable"))
		end)
	end)

	helpers.it("is made when the stored resume point names no device", function()
		old_cache('{"revision":"6","devices":["d"],"cutoffs":{},"stage":"typing"}', function(copies)
			helpers.assert_eq(copies, 1)
		end)
	end)

	helpers.it("is not made over a rebuild already under way", function()
		old_cache('{"revision":"6","devices":["d"],"cutoffs":{},"index":1,"stage":"typing"}', function(copies)
			helpers.assert_eq(copies, 0)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 4/ Pace And Ledger =======
-- ==================================
-- ==================================

--- Arms a battery recovery whose first slices take `slice_ns` each.
local function on_battery(slice_ns, body)
	World.with(function(world)
		World.replaying(world, 4)
		world.battery = true
		if slice_ns then world.steps[1] = function() world.clock = world.clock + slice_ns; return "more" end end
	end, body)
end

helpers.describe("a recovery on battery", function()
	helpers.it("never pauses more than 30 seconds", function()
		on_battery(1000 * 1000 * 1000, function(_, world)
			helpers.assert_eq(fire(world), 30)
		end)
	end)

	helpers.it("reads the power source again after five seconds exactly", function()
		on_battery(nil, function(_, world)
			world.clock = world.clock + 5 * 1000 * 1000 * 1000 - World.OVER_SLICE_NS
			fire(world)
			helpers.assert_eq(world.power_reads, 2)
		end)
	end)
end)

helpers.describe("the local record waiting for the ledger", function()
	helpers.it("is nothing when the cache holds no text for it", function()
		World.with(nil, function(manager, world)
			world.rows.local_data_sql_outbox = { {} }
			helpers.assert_eq(manager.ledger_for_rewrite().is_idle(), true)
			manager.ingest_once()
			helpers.assert_eq(#world.published, 0)
		end)
	end)

	helpers.it("is not doubled by a refused event, whose reason is logged", function()
		World.with(nil, function(manager, world)
			local exec = world.db.exec
			function world.db:exec(statement)
				if statement:find("^INSERT shortcut") then return 1 end
				return exec(self, statement)
			end
			world.db.errmsg = function() end
			world.turns = { { { { entry = { type = "shortcut" } } }, 30, "eof" } }
			manager.ingest_once()
			helpers.assert_eq(logged(world, "Ingest batch rolled back"),
				"error Ingest batch rolled back: cannot persist ingest event: SQLite result 1.")
			helpers.assert_eq(#world.published, 0)
		end)
	end)

	helpers.it("quarantines a cache that can neither commit nor roll back a rotation", function()
		World.with(nil, function(manager, world)
			manager.day_rollover()
			world.rows.ngram_ctx_json = { { value = "{}" } }
			local exec = world.db.exec
			function world.db:exec(statement)
				if statement == "COMMIT;" or statement == "ROLLBACK;" then return 1 end
				return exec(self, statement)
			end
			world.db.errmsg = function() end
			helpers.assert_eq(world.reset("2026-03-05",
				{ path = "/p", resolved = "/r", dev = 1, ino = 2, offset = 3, batch = "b" }), false)
			helpers.assert_eq(world.quarantines, 1)
			helpers.assert_eq(logged(world, "Rollover reset rollback failed"),
				"error Rollover reset rollback failed: SQLite result 1.")
		end)
	end)

	helpers.it("is followed by a rollover marker after blank lines", function()
		World.with(nil, function(manager)
			local batch = "-- === ingest batch 2026-03-04 10:00:00.000 (offset 0 -> 40, 1 entry(ies)) ===\n"
				.. "BEGIN TRANSACTION;\nCOMMIT;\n"
			local cursor = manager._local_ledger_replay_cursor(
				batch .. "  \n-- === day rollover 2026-03-04 -> 2026-03-05 ===\n", #batch)
			helpers.assert_eq({ cursor.date, cursor.offset, cursor.trailing_rollover }, { "2026-03-05", 0, true })
		end)
	end)
end)

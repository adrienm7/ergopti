--- tests/unit/metrics/engine/journal/test_log_manager_unfinished_cleanup.lua

--- ==============================================================================
--- MODULE: Unfinished Cleanup Tests
--- DESCRIPTION:
--- What an interrupted rebuild still owes, what a running history survives, and
--- which purge work a start and a tick hand over.
---
--- FEATURES & RATIONALE:
--- 1. A cleanup believed owed for ever keeps the metrics off; one that is forgotten
---    leaves a private copy of what the user typed on the disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged, fire = World.logged, World.fire
local HANDLED = "SELECT value FROM meta WHERE key='metrics_purge_copies_removed'"

--- Parks a rebuild inside its private copy, whose cleanup answers world.cleaned.
--- @param last function|nil What the copy does once resumed.
local function parked(last)
	return function(world)
		World.outdated(world)
		world.cleaned = false
		world.open = function(register)
			register(function() return world.cleaned end)
			world.clock = world.clock + World.OVER_SLICE_NS
			coroutine.yield()
			return last()
		end
	end
end

local function scheduler() return package.loaded["core.events.timer_scheduler"] end





-- ==============================
-- ==============================
-- ======= 1/ Owed Copies =======
-- ==============================
-- ==============================

helpers.describe("a private copy that could not be removed", function()
	helpers.it("is all a stop still owes once the rebuild has failed", function()
		World.with(parked(function() error("copy damaged") end), function(manager, world)
			fire(world)
			helpers.assert_true(logged(world, "copy damaged") ~= nil)
			helpers.assert_eq(manager.is_recovering(), true)
			world.cleaned = true
			-- The slice that rang has no timer left to give back
			scheduler().cancel = function() return false end
			helpers.assert_eq({ manager.stop(), manager.is_recovering() }, { true, false })
		end)
	end)

	helpers.it("is all a second stop asks for after the first gave the timer back", function()
		World.with(parked(function() end), function(manager, world)
			helpers.assert_eq(manager.stop(), false)
			helpers.assert_nil(logged(world, "recovery timer cleanup remains pending"))
			world.cleaned = true
			scheduler().cancel = function() return false end
			helpers.assert_eq({ manager.stop(), manager.is_recovering() }, { true, false })
		end)
	end)
end)

helpers.describe("a rebuild under way", function()
	helpers.it("keeps the day's journal: nothing is read nor rotated", function()
		World.with(parked(function() end), function(manager, world)
			helpers.assert_eq({ manager.day_rollover() }, { false, manager.ROLLOVER_WAITS_FOR_RECOVERY })
			helpers.assert_eq({ world.reads, #world.rollovers }, { 0, 0 })
		end)
	end)
end)

helpers.describe("a rebuild that changed no commit mode", function()
	helpers.it("does not wait for that mode to be restored, and reports no error", function()
		World.with(function(world)
			World.known_device(world)
			World.outdated(world)
			world.refuse = "synchronous = FULL"
		end, function(manager, world)
			helpers.assert_eq(manager.is_recovering(), false)
			helpers.assert_nil(logged(world, "error "))
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Kept Running ========
-- ================================
-- ================================

helpers.describe("a history already running", function()
	helpers.it("signs its reports with the name of the log manager", function()
		World.with(nil, function(manager)
			local signed
			package.loaded["core.logger.engine.logger"].error = function(tag) signed = tag end
			manager.request_metrics_maintenance("unknown")
			helpers.assert_eq(signed, "keystats.log_manager")
		end)
	end)

	helpers.it("says when the words an older version saved are still there", function()
		local context = require("metrics.adapters.saved_context")
		local scrub_all = context.scrub_all
		local ok, failure = pcall(World.with, function()
			context.scrub_all = function() return false end
		end, function(_, world)
			helpers.assert_eq(world.initialised, true)
			helpers.assert_true(logged(world, "error The typed words an older version saved could not be removed.") ~= nil)
		end)
		context.scrub_all = scrub_all
		assert(ok, failure)
	end)

	helpers.it("survives a second start whose warning cannot be written", function()
		World.with(nil, function(manager, world, state)
			package.loaded["core.logger.engine.logger"].warn = function() error("log disk full") end
			helpers.assert_eq(manager.init(state), false)
			local line = logged(world, "error M.init() raised; initialization was rejected: ")
			helpers.assert_true(line ~= nil and line:find("log disk full", 1, true) ~= nil, tostring(line))
			helpers.assert_eq(world.closed, false)
			manager.log_shortcut("a", "A")
			fire(world)
			helpers.assert_eq(#world.appended, 1)
		end)
	end)

	helpers.it("starts on the journal alone when the opened cache is gone at once", function()
		World.with(function()
			package.loaded["metrics.engine.journal.sqlite_writer"].get_db = function() end
		end, function(manager, world)
			helpers.assert_eq(world.initialised, true)
			manager.log_shortcut("a", "A")
			fire(world)
			helpers.assert_eq(#world.appended, 1)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Purge Work ========
-- ==============================
-- ==============================

helpers.describe("the purge work the history hands over", function()
	helpers.it("covers its store, its kept copies and its rewritten files at start", function()
		local asked, swept
		World.with(function(world)
			World.known_device(world)
			package.loaded["metrics.adapters.private_copies"] = { start = function(...) asked = { ... } end }
			package.loaded["metrics.engine.journal.purge_ledger"].sweep = function(path) swept = path end
		end, function(manager)
			helpers.assert_eq({ asked[1], asked[2] }, { "/virtual/cache/mine/db.sqlite", manager.kept_cache_copies() })
			helpers.assert_eq(asked[3], require("metrics.engine.journal.purge_sources").rewritten_files({
				data_sql_path = "/virtual/metrics/by_device/mine/data.sql",
				today_log_path = "/virtual/metrics/by_device/mine/today.log",
				by_device_dir = "/virtual/metrics/by_device/mine/", metrics_dir = "/virtual/metrics/",
			}))
			helpers.assert_eq(swept, "/virtual/metrics/by_device/mine/data.sql")
		end)
	end)

	helpers.it("stops the purge that ran while the metrics were off", function()
		local name, canceled = "metrics.engine.journal.purge_offline", 0
		helpers.with_stub_scope({ name }, function()
			World.with(nil, function(manager)
				package.loaded[name] = { cancel = function() canceled = canceled + 1 end }
				helpers.assert_eq(manager.stop(), true)
				manager.ensure_ingest_running()
				helpers.assert_eq(canceled, 1)
			end)
		end)
	end)

	helpers.it("removes the unprotected files of a purge at each tick, once the ledger is written", function()
		World.with(nil, function(manager, world)
			local published
			package.loaded["metrics.engine.journal.purge_ledger"].clean_pending_sources = function(owner)
				published = { #world.published, owner.db == world.db }
			end
			world.rows.local_data_sql_outbox = { { value = "older" } }
			manager.ingest_once()
			helpers.assert_eq(published, { 1, true })
		end)
	end)

	helpers.it("is given up at a stop and reported when a copy stays", function()
		World.with(nil, function(manager, world)
			local canceled = 0
			package.loaded["metrics.engine.journal.purge_ledger"].cancel = function() canceled = canceled + 1 end
			package.loaded["metrics.adapters.private_copies"] = { forget_purged = function() return false end }
			world.rows["SELECT 1 FROM events_system WHERE action="] = { {} }
			world.rows["COUNT(*)"] = { { mark = "1:4" } }
			manager.request_metrics_maintenance("purge", function() end)
			helpers.assert_true(logged(world, "warn Metrics purge not finished: a copy of the history remains.") ~= nil)
			manager.stop()
			helpers.assert_eq(canceled, 1)
		end)
	end)
end)

helpers.describe("a tick without a finished purge", function()
	helpers.it("removes no copy when the store holds no purge any more", function()
		World.with(nil, function(manager, world)
			local removed = 0
			package.loaded["metrics.adapters.private_copies"].forget_purged = function() removed = removed + 1 end
			world.rows["COUNT(*)"] = { {} }
			world.rows[HANDLED] = { { value = "1:4" } }
			manager.ingest_once()
			helpers.assert_eq({ removed, world.reads }, { 0, 1 })
		end)
	end)

	helpers.it("copies no store for an Export just because a rewrite has ended", function()
		World.with(nil, function(manager, world)
			local owner, replies = nil, 0
			package.loaded["metrics.engine.journal.purge_ledger"].advance = function(given) owner = given return "done" end
			manager.ingest_once()
			world.ledger_refused = true
			world.rows.local_data_sql_outbox = { { value = "older" } }
			manager.request_metrics_maintenance("export", function() replies = replies + 1 end)
			owner.settled()
			helpers.assert_eq(replies, 0)
			world.ledger_refused = false
			manager.ingest_once()
			helpers.assert_eq(replies, 1)
		end)
	end)
end)

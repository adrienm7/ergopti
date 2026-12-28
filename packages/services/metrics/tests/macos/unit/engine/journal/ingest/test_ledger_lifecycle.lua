--- tests/unit/metrics/engine/journal/ingest/test_ledger_lifecycle.lua

--- ==============================================================================
--- MODULE: Log Manager Stop And Restart Tests
--- DESCRIPTION:
--- What survives a stop, a restart and a failed start: the drain of typed rows,
--- the physical sink, the owed cleanups and the replay.
---
--- FEATURES & RATIONALE:
--- 1. A drain timer kept after its cleanup leaves every later key in memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")
local Recovery = require("tests.support.metrics.log_manager_recovery_world")

local PRESS = { capture = "c1", device = "7", keycode = 4, app = "Editor", timestamp = "2026-03-04 10:00:00.000" }

local function armed(world)
	local total = 0
	for _, handle in ipairs(world.timers) do
		if handle.timer then total = total + 1 end
	end
	return total
end

helpers.describe("typed rows after a stop and restart", function()
	helpers.it("are drained by a new timer", function()
		World.with(nil, function(manager, world)
			manager.append_log({ type = "shortcut" })
			helpers.assert_eq(manager.stop(), true)
			helpers.assert_eq(manager.ensure_ingest_running(), true)
			manager.append_log({ type = "shortcut" })
			helpers.assert_eq(armed(world), 1)
			Recovery.fire(world)
			helpers.assert_eq(#world.appended, 2)
		end)
	end)

	helpers.it("are drained by a new timer after a failed start", function()
		World.with(function(world) world.start_refused = true end, function(manager, world, state)
			manager.append_log({ type = "shortcut" })
			helpers.assert_eq(manager.init(state), false)
			world.start_refused = false
			helpers.assert_eq(manager.init(state), true)
			local before = armed(world)
			manager.append_log({ type = "shortcut" })
			helpers.assert_eq(armed(world), before + 1)
		end)
	end)

	helpers.it("accepts a physical press after the timer was checked again", function()
		World.with(function(world) world.capture = "c1" end, function(manager)
			helpers.assert_eq(manager.log_physical_press(PRESS), true)
			helpers.assert_eq(manager.ensure_ingest_running(), true)
			helpers.assert_eq(manager.log_physical_press(PRESS), true)
		end)
	end)

	helpers.it("does not announce a timer that was already running", function()
		World.with(nil, function(manager, world)
			helpers.assert_eq(manager.ensure_ingest_running(), true)
			helpers.assert_nil(World.logged(world, "Ingest timer re-armed"))
			manager.stop()
			manager.ensure_ingest_running()
			World.says(world, "done SQLite cache re-opened after stop/start cycle.")
			World.says(world, "done Ingest timer re-armed after stop/start cycle.")
		end)
	end)
end)

helpers.describe("a restart with a replay owed", function()
	local function stopped(body)
		World.with(function(world) Recovery.replaying(world, 2) end, function(manager, world)
			manager.stop()
			body(manager, world)
		end)
	end

	helpers.it("resumes the replay", function()
		stopped(function(manager, world)
			world.steps = {}
			helpers.assert_eq(manager.ensure_ingest_running(), true)
			World.says(world, "success Replayed 0 durable local-ledger byte(s)")
		end)
	end)

	helpers.it("publishes nothing from the cache at quit", function()
		World.with(function(world) Recovery.replaying(world, 2) end, function(manager, world)
			world.rows.local_data_sql_outbox = { { value = "older batch" } }
			helpers.assert_eq(manager.stop({ process_exit = true }), true)
			helpers.assert_eq(world.published, {})
		end)
	end)

	helpers.it("stays stopped while the cache cannot reopen", function()
		stopped(function(manager, world)
			package.loaded["metrics.engine.journal.sqlite_writer"].open_db = function() return false end
			local ok, answer = pcall(manager.ensure_ingest_running)
			helpers.assert_eq({ ok, answer }, { true, false })
			World.says(world, "error Cannot re-open the SQLite cache")
		end)
	end)
end)

helpers.describe("what a stop answers and reports", function()
	helpers.it("completes while the vault is waiting and nothing is queued", function()
		World.with(nil, function(manager, world)
			world.vault_waiting = true
			helpers.assert_eq(manager.stop(), true)
			World.says(world, "debug Log manager stopped")
		end)
	end)

	helpers.it("says which rows it could not write", function()
		World.with(nil, function(manager, world)
			world.disk_full = true
			manager.append_log({ type = "shortcut" })
			helpers.assert_eq(manager.stop(), false)
			World.says(world, "error Deferred log cleanup remains pending")
			World.says(world, "debug Log manager cleanup remains pending")
		end)
	end)

	helpers.it("warns of nothing at quit when the cache is already closed", function()
		World.with(nil, function(manager, world)
			world.closed = true
			helpers.assert_eq(manager.stop({ process_exit = true }), true)
			helpers.assert_nil(World.logged(world, "Pending data.sql outbox kept"))
		end)
	end)
end)

helpers.describe("the cleanup a failed start still owes", function()
	--- Counts the cache closes of a start refused by its timer.
	local function refused(body)
		local closes = { count = 0 }
		World.with(function(world)
			world.start_refused = true
			local writer = package.loaded["metrics.engine.journal.sqlite_writer"]
			local close = writer.close_db
			writer.close_db = function() closes.count = closes.count + 1; return close() end
		end, function(manager, world, state) body(manager, world, state, closes) end)
	end

	helpers.it("is not repeated once it succeeded", function()
		refused(function(manager, world, state, closes)
			world.start_refused = false
			helpers.assert_eq({ closes.count, manager.init(state), closes.count }, { 1, true, 1 })
		end)
	end)

	helpers.it("runs once when it had to be retried", function()
		World.with(function(world)
			world.start_refused, world.stop_refused = true, true
		end, function(manager, world, state)
			world.stop_refused, world.start_refused = false, false
			local closes = 0
			local writer = package.loaded["metrics.engine.journal.sqlite_writer"]
			local close = writer.close_db
			writer.close_db = function() closes = closes + 1; return close() end
			package.loaded["metrics.engine.journal.rotation"].is_initialized = function() error("broken", 0) end
			helpers.assert_eq(manager.init(state), false)
			helpers.assert_eq(closes, 2)
			package.loaded["metrics.engine.journal.rotation"].is_initialized = function() return true end
			helpers.assert_eq({ manager.init(state), closes }, { true, 2 })
		end)
	end)

	helpers.it("is not repeated by a later refused start once it succeeded", function()
		World.with(function(world) world.start_refused, world.stop_refused = true, true end,
			function(manager, world)
				world.stop_refused = false
				local closes = 0
				local writer = package.loaded["metrics.engine.journal.sqlite_writer"]
				local close = writer.close_db
				writer.close_db = function() closes = closes + 1; return close() end
				helpers.assert_eq({ manager.init(nil), closes }, { false, 1 })
				helpers.assert_eq({ manager.init(nil), closes }, { false, 1 })
			end)
	end)

	helpers.it("names the failed-start timer it could not stop", function()
		World.with(function(world) world.start_refused, world.stop_refused = true, true end, function(_, world)
			World.says(world, "error Failed-init ingest timer cleanup remains pending")
			World.says(world, "M.init() raised; initialization was rejected with cleanup still pending")
		end)
	end)

	helpers.it("is still owed after it raised", function()
		refused(function(manager, world, state, closes)
			local ledger = package.loaded["core.fs.adapters.ledger_append"]
			ledger.cleanup = function() error("lock lost", 0) end
			pcall(manager.init, state)
			ledger.cleanup = function() return true end
			world.start_refused = false
			local before = closes.count
			helpers.assert_eq({ manager.init(state), closes.count }, { true, before + 1 })
		end)
	end)
end)

helpers.describe("the calls kept for the old dashboard", function()
	helpers.it("call back only a function, and answer that nothing was rebuilt", function()
		World.with(nil, function(manager)
			local calls = {}
			package.loaded["core.logger.engine.logger"].callback = function(_, label, fn, value)
				calls[#calls + 1] = { label, type(fn), value }
			end
			manager.merge_day_to_db_async("d", {}, {})
			manager.rebuild_today_from_raw_log_async()
			manager.rebuild_index_if_needed_async()
			helpers.assert_eq(calls, {})
			helpers.assert_eq(manager.rebuild_today_from_raw_log(), false)
		end)
	end)
end)

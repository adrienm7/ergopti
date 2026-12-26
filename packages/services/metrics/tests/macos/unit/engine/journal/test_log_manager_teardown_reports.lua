--- tests/unit/metrics/engine/journal/test_log_manager_teardown_reports.lua

--- ==============================================================================
--- MODULE: Teardown And Refused Start Report Tests
--- DESCRIPTION:
--- What stopping and a refused start answer and log when a native resource will
--- not be released.
---
--- FEATURES & RATIONALE:
--- 1. An unreleased resource must never be reported as a clean stop.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged

local function port(name) return package.loaded[name] end

local function refuse_readers()
	port("metrics.engine.reader.export").cleanup = function() return false end
end

local function refuse_ledger()
	port("core.fs.adapters.ledger_append").cleanup = function() return false end
end

local function refuse_close()
	port("metrics.engine.journal.sqlite_writer").close_db = function() return false end
end





-- ===========================
-- ===========================
-- ======= 1/ Stopping =======
-- ===========================
-- ===========================

helpers.describe("stopping with a resource that will not release", function()
	for _, case in ipairs({
		{ "Foreign ledger verification cleanup remains pending.", refuse_readers },
		{ "Canonical ledger native cleanup remains pending.", refuse_ledger },
		{ "Database cleanup remains pending: false.", refuse_close },
	}) do
		helpers.it("answers false and logs: " .. case[1], function()
			World.with(case[2], function(manager, world)
				helpers.assert_eq(manager.stop(), false)
				helpers.assert_true(logged(world, "error " .. case[1]) ~= nil, case[1])
			end)
		end)
	end

	helpers.it("names a deferred drain timer it cannot cancel", function()
		World.with(nil, function(manager, world)
			manager.log_shortcut("a", "A")
			port("core.events.timer_scheduler").cancel = function() return false end
			helpers.assert_eq(manager.stop(), false)
			helpers.assert_true(logged(world, "error Deferred timer cleanup remains pending: false.") ~= nil)
		end)
	end)

	for _, case in ipairs({
		{ "stop returned false", function(world) world.stop_refused = true end },
		{ "running state was true", function(world) world.native.stop = function() return true end end },
	}) do
		helpers.it("says why the ingest timer is still pending: " .. case[1], function()
			World.with(nil, function(manager, world)
				case[2](world)
				helpers.assert_eq(manager.stop(), false)
				helpers.assert_true(logged(world, "error Ingest timer cleanup remains pending: " .. case[1]) ~= nil)
			end)
		end)
	end

	helpers.it("warns at process exit only when the last batch stays in the cache", function()
		for _, refused in ipairs({ false, true }) do
			World.with(nil, function(manager, world)
				world.rows.local_data_sql_outbox = { { value = "older" } }
				world.ledger_refused = refused
				helpers.assert_eq(manager.stop({ process_exit = true }), true)
				helpers.assert_eq(logged(world, "warn Pending data.sql outbox kept in the cache") ~= nil, refused)
				helpers.assert_eq(#world.published, refused and 0 or 1)
			end)
		end
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Refused Start =======
-- ================================
-- ================================

--- Accepts one entry while the cache opens, so a drain timer exists, then lets
--- the ingest timer refuse to start.
local function refused_start(world, change)
	world.native.start = function() return false end
	port("metrics.engine.journal.sqlite_writer").open_db = function()
		port("metrics.engine.journal.log_manager").append_log({ type = "shortcut" })
		return true
	end
	if change then change(world) end
end

helpers.describe("a refused start", function()
	helpers.it("releases everything and says the start was rejected", function()
		World.with(function(world) refused_start(world) end, function(_, world)
			helpers.assert_eq({ world.initialised, world.closed }, { false, true })
			helpers.assert_true(logged(world,
				"error Cannot start ingest timer; exact cleanup remains owned: start returned false.") ~= nil)
			helpers.assert_true(logged(world, "error M.init() raised; initialization was rejected: ") ~= nil)
			helpers.assert_nil(logged(world, "cleanup still pending"))
		end)
	end)

	for _, case in ipairs({
		{ "Failed-init deferred timer cleanup remains pending: false.", function()
			port("core.events.timer_scheduler").cancel = function() return false end
		end },
		{ "Foreign ledger verification cleanup remains pending.", refuse_readers },
		{ "Canonical ledger native cleanup remains pending.", refuse_ledger },
		{ "Failed-init database cleanup remains pending: false.", refuse_close },
		{ "Failed-init database close waits for recovery cleanup.", function(world)
			World.outdated(world)
			world.open = function(register)
				register(function() return false end)
				world.clock = world.clock + World.OVER_SLICE_NS
				coroutine.yield()
			end
		end },
	}) do
		helpers.it("keeps the cleanup owed and logs: " .. case[1], function()
			World.with(function(world) refused_start(world, case[2]) end, function(manager, world, state)
				helpers.assert_true(logged(world, "error " .. case[1]) ~= nil, case[1])
				helpers.assert_true(logged(world, "initialization was rejected with cleanup still pending") ~= nil)
				helpers.assert_eq(manager.init(state), false)
				helpers.assert_true(logged(world, "refused while prior initialization cleanup remains pending") ~= nil)
			end)
		end)
	end

	helpers.it("says when the ingest timer cannot be created", function()
		World.with(function(world)
			world.hs = { timer = {
				absoluteTime = function() return world.clock end,
				new = function() error("no timer") end,
			} }
		end, function(_, world)
			helpers.assert_true(logged(world, "error Cannot create ingest timer:") ~= nil)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Calls Before Init =======
-- ====================================
-- ====================================

helpers.describe("a public call before init", function()
	helpers.it("is ignored and named in the debug log", function()
		helpers.with_stub_scope({ "core.logger.engine.logger", "metrics.engine.journal.log_manager" }, function()
			helpers.load_with_stubs("core.logger.engine.logger")
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			local world = {}
			World.record_logs(world)
			local manager = helpers.load_with_stubs("metrics.engine.journal.log_manager")
			for _, name in ipairs({ "defer_entry_builder", "flush_buffer", "defer_typing_builder",
				"defer_flush_buffer", "log_app_switch", "log_system_event", "log_physical_press",
				"log_physical_release", "log_physical_media", "log_shortcut", "log_clipboard_event",
				"log_modifier_press", "log_modifier_hold", "log_karabiner_press", "log_karabiner_release",
				"log_passive_period", "tag_awake_focus", "log_focus_first_key", "increment_manifest_stat",
				"day_rollover" }) do
				manager[name]("a", "b")
				helpers.assert_true(logged(world, "debug '" .. name .. "' called before M.init()") ~= nil, name)
			end
			helpers.assert_eq(manager.request_metrics_maintenance("export", function() end), false)
			helpers.assert_true(logged(world, "debug 'request_metrics_maintenance' called before") ~= nil)
		end)
	end)
end)

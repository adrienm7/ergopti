--- tests/unit/ai/engine/settings/entries/test_api_key_migration_ownership_behaviour.lua

--- ==============================================================================
--- MODULE: API Key Migration Ownership Behaviour
--- DESCRIPTION:
--- Who may start the migration, what a shutdown cancels and deletes, and what an
--- answer that arrives after the shutdown may still do.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.key_migration_world")

local case, bare_case = World.case, World.bare_case

helpers.describe("api_key_migration: initialization", function()
	bare_case("starts only once, after its initialization", function(migration, world)
		helpers.assert_eq(migration.status(), "uninitialized")
		helpers.assert_eq(migration.start(), false)
		helpers.assert_eq(world.logged("error", "is uninitialized, not initialized"), 1)
		helpers.assert_eq(migration.init(world.ports), true)
		helpers.assert_eq(migration.status(), "initialized")
		helpers.assert_eq(#world.timers, 0, "the initialization arms nothing")
		helpers.assert_eq(migration.init(world.ports), false)
		helpers.assert_eq(migration.start(), true)
		helpers.assert_eq(migration.start(), false)
		helpers.assert_eq(#world.timers, 1)
	end)

	bare_case("an owner stopped before its initialization can still be initialized", function(migration, world)
		helpers.assert_eq(migration.shutdown(), true)
		helpers.assert_eq(migration.status(), "uninitialized")
		helpers.assert_eq(migration.init(world.ports), true)
	end)

	for label, ports in pairs({ none = false, malformed = "ports", ["without timings"] = {} }) do
		bare_case("takes the production ports and delays, ports " .. label, function(migration, world)
			local names = { entries = "ai.engine.settings.api_entries", store = "ai.engine.settings.api_token_store",
				scheduler = "core.events.timer_scheduler" }
			local saved = {}
			for port, name in pairs(names) do saved[name], package.loaded[name] = package.loaded[name], world.ports[port] end
			local called, initialized = pcall(migration.init, ports or nil)
			for _, name in pairs(names) do package.loaded[name] = saved[name] end
			helpers.assert_eq({ called, initialized }, { true, true })
			local Timings = require("core.timing.engine.timings")
			migration.start()
			world.attempt_with_lock("unlocked")
			helpers.assert_eq(world.probes[1].timeout_ms, Timings.ms("llm", "api_key_migration_probe_timeout_ms"))
			helpers.assert_eq(world.stores[1].timeout_ms, Timings.ms("llm", "api_key_migration_store_timeout_ms"))
			local delay_ms, longest = Timings.ms("llm", "api_key_migration_retry_ms"), Timings.ms("llm", "api_key_migration_retry_max_ms")
			for index = 2, 12 do
				world.answer_store(nil, "refused")
				helpers.assert_eq(world.timers[index].delay_s, delay_ms / 1000)
				delay_ms = math.min(delay_ms * 2, longest)
				world.attempt_with_lock("unlocked")
			end
			helpers.assert_eq(delay_ms, longest, "the loop reached the longest delay")
		end)
	end
end)

helpers.describe("api_key_migration: a shutdown while waiting", function()
	case("cancels the armed timer once", function(migration, world)
		helpers.assert_eq(migration.shutdown(), true)
		helpers.assert_eq(migration.status(), "stopped")
		helpers.assert_eq(world.retired, { world.timers[1] })
		helpers.assert_eq(world.logged("warn", "The daemon stopped before"), 0)
		helpers.assert_eq(migration.shutdown(), true)
		helpers.assert_eq(#world.retired, 1)
	end)

	case("reports a timer the scheduler could not cancel", function(migration, world)
		world.cancel_answer = false
		helpers.assert_eq(migration.shutdown(), false)
		helpers.assert_eq(migration.status(), "stopped")
	end)

	case("a timer that fires anyway reads nothing", function(migration, world)
		migration.shutdown()
		world.attempt()
		helpers.assert_eq(world.listings, 0)
		helpers.assert_eq(migration.status(), "stopped")
	end)

	case("leaves the operations of an ended attempt alone", function(migration, world)
		world.attempt_with_lock("locked")
		migration.shutdown()
		helpers.assert_eq(world.cancelled, {}, "the probe had answered")
	end)

	case("leaves a store that already answered alone", function(migration, world)
		world.attempt_with_lock("unlocked")
		world.answer_store(nil, "refused")
		migration.shutdown()
		helpers.assert_eq(world.cancelled, {})
	end)
end)

helpers.describe("api_key_migration: a shutdown during an attempt", function()
	case("cancels the probe once and ignores its late answer", function(migration, world)
		world.attempt()
		helpers.assert_eq(migration.shutdown(), true)
		helpers.assert_eq(world.cancelled, { "probe" })
		helpers.assert_eq(world.retired, {}, "the fired timer is not cancelled")
		helpers.assert_eq(world.logged("warn", "The daemon stopped before"), 1)
		migration.shutdown()
		helpers.assert_eq(world.cancelled, { "probe" })
		world.probes[1].answer("unlocked")
		world.probes[1].answer("locked")
		helpers.assert_eq(#world.stores, 0)
		helpers.assert_eq(#world.timers, 1)
		helpers.assert_eq(migration.status(), "stopped")
	end)

	case("deletes the stored key, then the one a late answer brings", function(migration, world)
		world.attempt_with_lock("unlocked")
		world.answer_store("ref-a")
		migration.shutdown()
		helpers.assert_eq(world.cancelled, { "store:b" })
		helpers.assert_eq(world.cleared, { "ref-a" })
		world.answer_store("ref-b")
		helpers.assert_eq(world.cleared, { "ref-a", "ref-b" })
		helpers.assert_eq(#world.published, 0)
		helpers.assert_eq(migration.status(), "stopped")
	end)

	case("a late refusal deletes nothing and arms nothing", function(migration, world)
		world.attempt_with_lock("unlocked")
		world.answer_store("ref-a")
		migration.shutdown()
		world.answer_store(nil, "cancelled")
		helpers.assert_eq(world.cleared, { "ref-a" })
		helpers.assert_eq(#world.timers, 1)
		helpers.assert_eq(migration.status(), "stopped")
	end)

	case("fences an operation that answers while it is being cancelled", function(migration, world)
		world.attempt_with_lock("unlocked")
		world.answer_store("ref-a")
		world.on_cancel = function() world.answer_store("ref-b") end
		migration.shutdown()
		helpers.assert_eq(#world.published, 0, "nothing is published during a shutdown")
		helpers.assert_eq(world.cleared, { "ref-b", "ref-a" }, "both keys go, each once")
		helpers.assert_eq(migration.status(), "stopped")
	end)

	case("a cancellation that raises does not keep the stored key", function(migration, world)
		world.attempt_with_lock("unlocked")
		world.answer_store("ref-a")
		world.on_cancel = function() error("child already gone") end
		helpers.assert_eq(migration.shutdown(), true)
		helpers.assert_eq(world.cleared, { "ref-a" })
	end)
end)

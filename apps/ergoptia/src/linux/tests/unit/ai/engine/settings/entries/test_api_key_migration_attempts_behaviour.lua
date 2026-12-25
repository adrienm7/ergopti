--- tests/unit/ai/engine/settings/entries/test_api_key_migration_attempts_behaviour.lua

--- ==============================================================================
--- MODULE: API Key Migration Attempts Behaviour
--- DESCRIPTION:
--- What one background attempt stores, publishes and deletes, and how long the
--- next one waits after each kind of failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.key_migration_world")

local case = World.case

helpers.describe("api_key_migration: a successful attempt", function()
	case("stores each key in turn and publishes both references with their keys", function(migration, world)
		helpers.assert_eq(migration.status(), "waiting")
		helpers.assert_eq(world.timers[1].delay_s, 0)
		world.attempt()
		helpers.assert_eq(migration.status(), "running")
		helpers.assert_eq(world.probes[1].timeout_ms, 111)
		helpers.assert_eq(#world.stores, 0, "nothing is stored before the lock is known")
		world.probes[1].answer("unlocked")
		helpers.assert_eq(#world.stores, 1, "the second key waits for the first")
		helpers.assert_eq({ world.stores[1].id, world.stores[1].token, world.stores[1].timeout_ms }, { "a", "ka", 222 })
		world.answer_store("ref-a")
		helpers.assert_eq({ world.stores[2].id, world.stores[2].token }, { "b", "kb" })
		helpers.assert_eq(#world.published, 0, "the file waits for every key")
		world.answer_store("ref-b")
		helpers.assert_eq(world.published, { { stored = { a = "ref-a", b = "ref-b" }, tokens = { a = "ka", b = "kb" } } })
		helpers.assert_eq(migration.status(), "done")
		helpers.assert_eq(world.logged("success", "2 plaintext API key(s) moved"), 1)
		helpers.assert_eq(#world.timers, 1, "no further attempt is armed")
		helpers.assert_eq(world.cleared, {}, "the published keys stay")
	end)

	case("a shutdown after the move keeps the published keys", function(migration, world)
		world.store_both()
		helpers.assert_eq(migration.shutdown(), true)
		helpers.assert_eq(world.cleared, {})
	end)

	case("ends at once when no key is left", function(migration, world)
		world.keys = {}
		world.attempt()
		helpers.assert_eq(migration.status(), "done")
		helpers.assert_eq(#world.probes, 0)
		helpers.assert_eq(world.logged("start", "Moving"), 0)
	end)

	case("fails for good when the keys cannot be listed", function(migration, world)
		world.listing_error = "unreadable entries"
		world.attempt()
		helpers.assert_eq(migration.status(), "failed")
		helpers.assert_eq(world.logged("error", "unreadable entries"), 1)
		helpers.assert_eq(#world.probes, 0)
		helpers.assert_eq(#world.timers, 1, "no retry is armed")
	end)
end)

helpers.describe("api_key_migration: the delay before the next attempt", function()
	case("doubles after each refused store, up to the longest delay", function(migration, world)
		for index, delay_s in ipairs({ 60, 120, 150, 150 }) do
			world.attempt_with_lock("unlocked")
			world.answer_store(nil, "no service")
			helpers.assert_eq(world.timers[index + 1].delay_s, delay_s)
			helpers.assert_eq(world.logged("start", "(attempt " .. index .. ")"), 1)
			helpers.assert_eq(migration.status(), "waiting")
		end
		helpers.assert_eq(#world.timers, 5)
		helpers.assert_eq(world.logged("warn", "2 API key(s) stay in plaintext for now"), 4)
		helpers.assert_eq(world.logged("warn", "the key of 'a': no service); next attempt in 60 s."), 1)
		helpers.assert_eq(world.logged("warn", "next attempt in 120 s."), 1)
	end)

	case("doubles after a refused publication", function(migration, world)
		world.publication = { false, "source changed" }
		world.store_both()
		helpers.assert_eq(migration.status(), "waiting")
		helpers.assert_eq(world.timers[2].delay_s, 60)
		helpers.assert_eq(world.logged("warn", "(source changed)"), 1)
		world.store_both()
		helpers.assert_eq(world.timers[3].delay_s, 120)
	end)

	case("stays the same while the keyring is locked", function(migration, world)
		for index = 1, 3 do
			world.attempt_with_lock("locked")
			helpers.assert_eq(world.timers[index + 1].delay_s, 60)
			helpers.assert_eq(migration.status(), "waiting")
		end
		helpers.assert_eq(#world.stores, 0, "no prompt opens")
		helpers.assert_eq(world.logged("warn", "(the keyring is locked)"), 3)
		world.attempt_with_lock("unlocked")
		world.answer_store(nil, "no service")
		helpers.assert_eq(world.timers[5].delay_s, 60, "the locked attempts did not lengthen the delay")
	end)
end)

helpers.describe("api_key_migration: the lock state", function()
	case("an unknown state still tries the store and says why", function(_, world)
		world.attempt_with_lock("unknown", "no gdbus")
		helpers.assert_eq(#world.stores, 1)
		helpers.assert_eq(world.logged("debug", "Keyring lock state unknown (no gdbus)"), 1)
	end)

	case("an unlocked keyring is not reported as unknown", function(_, world)
		world.attempt_with_lock("unlocked")
		helpers.assert_eq(world.logged("debug", "lock state unknown"), 0)
	end)
end)

helpers.describe("api_key_migration: the keys no file names", function()
	case("a refused second store deletes the first key, once", function(migration, world)
		world.attempt_with_lock("unlocked")
		world.answer_store("ref-a")
		world.answer_store(nil, "refused")
		helpers.assert_eq(world.cleared, { "ref-a" })
		helpers.assert_eq(world.clears[1].timeout_ms, 222)
		helpers.assert_eq(#world.published, 0)
		migration.shutdown()
		helpers.assert_eq(world.cleared, { "ref-a" }, "the shutdown has nothing left to delete")
	end)

	case("a refused publication deletes both keys, once", function(migration, world)
		world.publication = { false, "source changed", false }
		world.store_both()
		helpers.assert_eq(world.cleared, { "ref-a", "ref-b" })
		migration.shutdown()
		helpers.assert_eq(world.cleared, { "ref-a", "ref-b" })
	end)

	case("an unacknowledged publication keeps both keys and tries again", function(migration, world)
		world.publication = { false, "unacknowledged", true }
		world.store_both()
		helpers.assert_eq(world.cleared, {})
		helpers.assert_eq(migration.status(), "waiting")
		migration.shutdown()
		helpers.assert_eq(world.cleared, {}, "the file may name them")
	end)

	case("a save that moved every key first ends the migration and its copies", function(migration, world)
		world.publication = { false, "nothing left", false, true }
		world.store_both()
		helpers.assert_eq(migration.status(), "done")
		helpers.assert_eq(world.cleared, { "ref-a", "ref-b" })
		helpers.assert_eq(#world.timers, 1)
		helpers.assert_eq(world.logged("success", "already moved"), 1)
	end)

	case("reports only a deletion the service refused", function(_, world)
		world.publication = { false, "source changed" }
		world.store_both()
		world.clears[1].answer(true)
		helpers.assert_eq(world.logged("warn", "A key moved for nothing"), 0)
		world.clears[2].answer(false, "locked")
		helpers.assert_eq(world.logged("warn", "under 'ref-b': locked."), 1)
	end)
end)

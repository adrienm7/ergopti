--- tests/unit/ai/engine/remote/test_api_entries_restore.lua

--- ==============================================================================
--- MODULE: Remote API entries, deferred restore at startup
--- DESCRIPTION:
--- The persisted entries are restored by one owned timer after the boot path.
--- These cases follow that timer through refusal, early delivery and re-entry,
--- then what the restore publishes and how a legacy migration reports itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine_core_ports_fixture")
local entry, state, with_core = Fixture.entry, Fixture.state, Fixture.with_core
local STATE, JOURNAL = Fixture.STATE_KEY, Fixture.JOURNAL_KEY
local LEGACY_ENTRIES, LEGACY_ACTIVE = Fixture.LEGACY_ENTRIES_KEY, Fixture.LEGACY_ACTIVE_KEY

--- A store with one committed entry.
local function committed_store()
	return { [STATE] = state({ entry("a", "keychain:a") }, "a") }
end

helpers.describe("what the restore of the API entries publishes", function()
	helpers.it("installs the entries, replays the parked warmup and prewarms the active key", function()
		with_core({ store = committed_store() }, function(_, world)
			helpers.assert_eq(world.published, { { entry("a", "keychain:a") } })
			helpers.assert_eq(world.remote.get_active_entry_id(), "a")
			helpers.assert_eq(world.replays, { "remote API identity restore" })
			helpers.assert_eq(world.prewarms, 1)
			helpers.assert_eq(#world.encrypts, 0)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("deletes the accounts of the state and of the journal, each once, in order", function()
		with_core({ store = { [STATE] = state({}, "", { "m", "b" }), [JOURNAL] = { "z", "b" } } }, function(_, world)
			world.finish_deletes()
			helpers.assert_eq(world.deleted(), { "b", "m", "z" })
			helpers.assert_eq(world.store[STATE], state({}, ""))
			helpers.assert_nil(world.store[JOURNAL])
		end)
	end)

	helpers.it("keeps the restored entries when the parked warmup cannot be replayed", function()
		with_core({ store = committed_store(), defer_load = true }, function(core, world)
			world.controller.retry_deferred_warmup = function() return false end
			helpers.assert_eq(core.load_api_entries(), true)
			helpers.assert_eq(world.logged("error",
				"Deferred warmup replay after remote API identity restore was refused."), 1)
			helpers.assert_eq(world.prewarms, 1, "the key is still resolved ahead of use")
		end)
	end)

	helpers.it("still runs the Keychain cleanup when the key prewarm raises", function()
		with_core({ store = { [STATE] = state({}, "", { "old" }) }, defer_load = true }, function(core, world)
			world.remote.prewarm_active_entry_decrypt = function() error("prewarm exploded") end
			helpers.assert_eq(core.load_api_entries(), true)
			helpers.assert_eq(world.logged("error", "API token prewarm raised: "), 1)
			helpers.assert_eq(world.logged("error", "prewarm exploded"), 1)
			helpers.assert_eq(world.deleted(), { "old" })
		end)
	end)

	helpers.it("carries the journal's debt into the next committed state", function()
		with_core({ store = { [JOURNAL] = { "z" } } }, function(_, world)
			world.deletes[1].fail("locked")
			world.persist()
			helpers.assert_eq(world.store[STATE], state({}, "", { "z" }))
		end)
	end)
end)

helpers.describe("reading the API entries again", function()
	helpers.it("forgets a committed state that is gone when the entries are read again", function()
		with_core({ store = committed_store() }, function(core, world)
			world.store[STATE] = nil
			helpers.assert_eq(core.load_api_entries(), true)
			helpers.assert_eq(world.remote.get_entries(), {})
			world.set_remote({ entry("a", "new") }, "a")
			world.persist()
			helpers.assert_nil(world.store[STATE], "no state is committed before the key is stored")
			helpers.assert_eq(world.store[JOURNAL], { "a" })
		end)
	end)

	helpers.it("publishes nothing over a profile warmup it cannot stop", function()
		with_core({ store = committed_store(), defer_load = true }, function(core, world)
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_true(core.set_runtime_llm_enabled(true))
			helpers.assert_true(core.set_active_profile("advanced"))
			world.cancel_refusals = 1
			helpers.assert_eq(core.load_api_entries(), false)
			helpers.assert_eq(#world.published, 0)
			helpers.assert_eq(world.logged("error",
				"cancellation for remote API identity restore remains unsettled"), 1)
			helpers.assert_eq(world.logged("error",
				"Remote API identity restore fenced a deferred profile warmup with cleanup debt."), 1)
			helpers.assert_eq(core.load_api_entries(), true)
			helpers.assert_eq(#world.published, 1)
		end)
	end)

	helpers.it("migrates nothing when no legacy entry exists", function()
		with_core({}, function(_, world)
			helpers.assert_nil(world.store[STATE])
			helpers.assert_eq(world.logged("info", "Legacy API token migration"), 0)
		end)
	end)
end)

helpers.describe("the migration of the legacy API entries", function()
	local function legacy_store()
		return { [LEGACY_ENTRIES] = { entry("a", "secret") }, [LEGACY_ACTIVE] = "a" }
	end

	helpers.it("announces a committed migration", function()
		with_core({ store = legacy_store(), auto_encrypt = true, auto_delete = true }, function(_, world)
			helpers.assert_eq(world.store[STATE], state({ entry("a", "keychain:a") }, "a"))
			helpers.assert_nil(world.store[LEGACY_ENTRIES])
			helpers.assert_eq(world.logged("info", "Legacy API token migration committed to Keychain."), 1)
			helpers.assert_eq(world.logged("error", "Legacy API token migration"), 0)
		end)
	end)

	helpers.it("starts from an active id left without its entries too", function()
		with_core({ store = { [LEGACY_ACTIVE] = "" } }, function(_, world)
			helpers.assert_eq(world.store[STATE], state({}, ""))
			helpers.assert_nil(world.store[LEGACY_ACTIVE])
		end)
	end)

	helpers.it("reports a committed migration that left a legacy copy", function()
		with_core({ store = legacy_store(), auto_encrypt = true, auto_delete = true,
			refuse = function(op, key) return op == "delete" and key == LEGACY_ENTRIES end }, function(_, world)
			helpers.assert_eq(world.logged("error",
				"Legacy API token migration committed with cleanup debt: legacy_cleanup_failed"), 1)
			helpers.assert_eq(world.logged("error", "Legacy API token migration failed"), 0)
			helpers.assert_eq(world.logged("info", "Legacy API token migration"), 0)
		end)
	end)

	helpers.it("reports a failed migration and keeps the legacy entries for the next start", function()
		with_core({ store = legacy_store() }, function(_, world)
			world.encrypts[1].fail("denied")
			helpers.assert_eq(world.logged("error",
				"Legacy API token migration failed and will retry on next load: denied"), 1)
			helpers.assert_eq(world.logged("error", "cleanup debt"), 0)
			helpers.assert_eq(world.store[LEGACY_ENTRIES], { entry("a", "secret") })
			helpers.assert_nil(world.store[STATE])
		end)
	end)
end)

helpers.describe("the timer that restores the API entries", function()
	helpers.it("waits for the next run-loop turn and runs once", function()
		with_core({ store = committed_store(), defer_load = true }, function(core, world)
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.load_timer.delay, 0)
			helpers.assert_eq(#world.published, 0, "requiring the core reads no entry")
			helpers.assert_eq(core.configuration_idle(), false)
			helpers.assert_true(world.load_timer.fire())
			helpers.assert_eq(#world.published, 1)
			helpers.assert_eq(core.configuration_idle(), true)
			helpers.assert_true(core.start_background_network_bootstrap())
			helpers.assert_eq(#world.timers, 2, "only the bootstrap timer is added")
		end)
	end)

	helpers.it("is not armed twice while it is pending", function()
		with_core({ defer_load = true }, function(core, world)
			helpers.assert_true(core.start_background_network_bootstrap())
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(#world.cancels, 0, "the pending restore is kept")
			helpers.assert_true(world.load_timer.fire())
			helpers.assert_eq(#world.published, 1)
		end)
	end)

	for _, case in ipairs({
		{ name = "is refused", refuse = function(op, key) return op == "read" and key == STATE end },
		{ name = "raises", raises = true },
	}) do
		helpers.it("is armed again by the bootstrap after a restore that " .. case.name, function()
			with_core({ store = committed_store(), defer_load = true }, function(core, world)
				local set_entries = world.remote.set_entries
				world.refuse = case.refuse
				if case.raises then world.remote.set_entries = function() error("publication exploded") end end
				helpers.assert_true(world.load_timer.fire())
				helpers.assert_eq(world.logged("error", "Persisted API-entry load did not complete."), 1)
				helpers.assert_eq(#world.published, 0)

				world.refuse, world.remote.set_entries = nil, set_entries
				helpers.assert_true(core.start_background_network_bootstrap())
				helpers.assert_eq(#world.timers, 3, "the restore and the bootstrap")
				helpers.assert_eq(world.timers[2].delay, 0)
				helpers.assert_true(world.timers[2].fire())
				helpers.assert_eq(#world.published, 1)
			end)
		end)
	end

	helpers.it("refuses a bootstrap that starts from inside the restore", function()
		with_core({ defer_load = true }, function(core, world)
			local set_entries, nested = world.remote.set_entries, nil
			world.remote.set_entries = function(value)
				nested = core.start_background_network_bootstrap()
				set_entries(value)
			end
			helpers.assert_true(world.load_timer.fire())
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#world.timers, 1, "no sibling is armed")
			helpers.assert_eq(world.logged("error", "Persisted API-entry load acquisition is still in flight."), 1)
			helpers.assert_eq(world.logged("error",
				"Background LLM bootstrap refused — persisted API entries are not owned."), 1)
			helpers.assert_true(core.start_background_network_bootstrap(), "the finished restore is no obstacle")
		end)
	end)
end)

helpers.describe("a refused arming of the restore timer", function()
	for _, case in ipairs({
		{ mode = "raise", detail = "native arming exploded" },
		{ mode = "nothing", detail = "did not commit: nil." },
		{ mode = "settled", detail = "Persisted API-entry load timer did not commit: table" },
	}) do
		helpers.it("can be armed again after an arming that ended in " .. case.mode, function()
			with_core({ store = committed_store(), after_mode = case.mode, defer_load = true }, function(core, world)
				helpers.assert_eq(world.logged("error", case.detail), 1)
				helpers.assert_eq(core.configuration_idle(), true, "a refused arming owns nothing")
				helpers.assert_eq(#world.cancels, 0)
				local before = #world.timers
				helpers.assert_true(core.start_background_network_bootstrap())
				helpers.assert_eq(#world.timers, before + 2)
				helpers.assert_true(world.timers[before + 1].fire())
				helpers.assert_eq(#world.published, 1)
			end)
		end)
	end

	helpers.it("ignores a delivery that arrives before the arming returned, and stops that timer", function()
		with_core({ store = committed_store(), after_mode = "early", defer_load = true }, function(core, world)
			helpers.assert_eq(#world.published, 0)
			helpers.assert_eq(#world.cancels, 1)
			helpers.assert_nil(world.load_timer.handle.timer)
			helpers.assert_eq(core.configuration_idle(), true)
			world.load_timer.fn()
			helpers.assert_eq(#world.published, 0, "the stopped timer restores nothing later either")
		end)
	end)

	helpers.it("stops a live timer whose arming was refused", function()
		with_core({ after_mode = "debt", defer_load = true }, function(core, world)
			helpers.assert_eq(#world.cancels, 1)
			helpers.assert_eq(core.configuration_idle(), true)
		end)
	end)
end)

helpers.describe("a restore timer that was refused but is still live", function()
	helpers.it("arms no sibling while the refused timer cannot be stopped", function()
		with_core({ store = committed_store(), after_mode = "debt", cancel_refusals = 2, defer_load = true },
			function(core, world)
				helpers.assert_eq(core.configuration_idle(), false, "the live timer stays owned")
				world.load_timer.fn()
				helpers.assert_eq(#world.published, 0, "an uncommitted timer restores nothing")

				helpers.assert_eq(core.start_background_network_bootstrap(), false)
				helpers.assert_eq(world.logged("error", "Persisted API-entry load cleanup remains pending."), 1)
				helpers.assert_eq(#world.timers, 1)
				helpers.assert_true(core.start_background_network_bootstrap())
				helpers.assert_eq(#world.timers, 3)
				helpers.assert_true(world.timers[2].fire())
				helpers.assert_eq(#world.published, 1)
			end)
	end)

	helpers.it("retries the stop of a timer that was delivered too early", function()
		with_core({ after_mode = "early", cancel_refusals = 1, defer_load = true }, function(core, world)
			helpers.assert_eq(core.configuration_idle(), false)
			helpers.assert_true(core.start_background_network_bootstrap())
			helpers.assert_eq(#world.cancels, 2)
			helpers.assert_true(world.timers[2].fire())
			helpers.assert_eq(#world.published, 1)
		end)
	end)

	helpers.it("refuses the bootstrap when its new arming is refused too", function()
		with_core({ after_mode = "settled", defer_load = true }, function(core, world)
			world.after_mode = "settled"
			helpers.assert_eq(core.start_background_network_bootstrap(), false)
			helpers.assert_eq(#world.timers, 2, "no probe is armed without its restore")
			helpers.assert_true(core.start_background_network_bootstrap())
		end)
	end)

	helpers.it("refuses a bootstrap that starts from inside its new arming", function()
		with_core({ after_mode = "settled", defer_load = true }, function(core, world)
			local nested
			world.during_after = function() nested = core.start_background_network_bootstrap() end
			helpers.assert_true(core.start_background_network_bootstrap())
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#world.timers, 3, "one restore and one bootstrap")
		end)
	end)

	helpers.it("is done when a nested restore already ran while the refused timer was being stopped", function()
		with_core({ after_mode = "debt", cancel_refusals = 1, defer_load = true }, function(core, world)
			world.during_cancel = function(handle)
				handle.timer = nil
				helpers.assert_true(core.start_background_network_bootstrap())
				helpers.assert_true(world.timers[2].fire())
			end
			helpers.assert_eq(core.start_background_network_bootstrap(), true)
			helpers.assert_eq(#world.timers, 3, "the restore is not armed again")
			helpers.assert_eq(#world.published, 1)
		end)
	end)

	helpers.it("yields to a restore armed while the refused timer was being stopped", function()
		with_core({ after_mode = "debt", cancel_refusals = 1, defer_load = true }, function(core, world)
			local nested
			world.during_cancel = function() nested = core.start_background_network_bootstrap() end
			helpers.assert_eq(core.start_background_network_bootstrap(), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(#world.timers, 3, "only the nested pair is armed")
			helpers.assert_eq(world.logged("error",
				"Persisted API-entry load cleanup was superseded during native settlement."), 1)
			world.load_timer.fn()
			helpers.assert_eq(#world.published, 0)
			helpers.assert_true(world.timers[2].fire())
			helpers.assert_eq(#world.published, 1)
		end)
	end)
end)

--- tests/unit/ai/engine/remote/test_api_keychain_cleanup_queue.lua

--- ==============================================================================
--- MODULE: Keychain cleanup queue
--- DESCRIPTION:
--- A Keychain account that no saved entry uses stays on record until its
--- deletion is proven. These cases hold every deletion and check the order, the
--- waiters, which accounts are spared, and what is still owed after a failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.llm_core_fixture")

local STATE, JOURNAL = Fixture.STATE_KEY, Fixture.JOURNAL_KEY

local function entry(id, token)
	return { id = id, provider = "openai", model = "gpt", token = token or ("keychain:" .. id) }
end

local function state(entries, pending)
	return { version = 1, entries = entries, active_id = "", pending_keychain_deletes = pending or {} }
end

--- Loads a store, whose load starts the cleanup, and hands over the core.
local function with_store(store, body)
	Fixture.with_core({ store = store }, function(core, world)
		helpers.assert_eq(core.load_api_entries(), true)
		body(core, world)
	end)
end

--- Joins or starts a cleanup and records each outcome it reports.
local function join(core)
	local outcomes = {}
	core.retry_pending_api_token_deletes(function(ok, reason)
		outcomes[#outcomes + 1] = tostring(ok) .. " " .. tostring(reason)
	end)
	return outcomes
end

local function accounts(world)
	local names = {}
	for _, job in ipairs(world.deletes) do names[#names + 1] = job.account end
	return names
end





-- ===========================
-- ===========================
-- ======= 1/ Deletion =======
-- ===========================
-- ===========================

helpers.describe("Keychain cleanup", function()
	helpers.it("has nothing to do before any state was loaded", function()
		Fixture.with_core(nil, function(core, world)
			helpers.assert_eq(join(core), { "true nil" })
			helpers.assert_eq(#world.deletes, 0)
			helpers.assert_eq(world.settings_log, {})
			helpers.assert_eq(core.configuration_idle(), false, "only the held load timer is pending")
			world.timers[1].fire()
			helpers.assert_eq(core.configuration_idle(), true)
		end)
	end)

	helpers.it("deletes the owed accounts one at a time, in order, each once", function()
		with_store({ [STATE] = state({ entry("kept") }, { "c", "a" }), [JOURNAL] = { "b", "a", "b" } },
			function(core, world)
				local outcomes = join(core)
				helpers.assert_eq(accounts(world), { "a" })
				world.deletes[1].answer(true, nil)
				helpers.assert_eq(accounts(world), { "a", "b" })
				world.deletes[2].answer(true, nil)
				helpers.assert_eq(accounts(world), { "a", "b", "c" })
				helpers.assert_eq(outcomes, {}, "nothing is reported before the last deletion")
				helpers.assert_eq(world.store[STATE].pending_keychain_deletes, { "c", "a" },
					"every account stays owed until all of them are gone")
				world.deletes[3].answer(true, nil)
				helpers.assert_eq(outcomes, { "true nil" })
				helpers.assert_eq(world.store[STATE], state({ entry("kept") }))
				helpers.assert_nil(world.store[JOURNAL])
				helpers.assert_eq(join(core), { "true nil" })
				helpers.assert_eq(#world.deletes, 3, "nothing is owed any more")
			end)
	end)

	helpers.it("ignores a second answer to the same deletion", function()
		with_store({ [STATE] = state({}, { "a", "b", "c" }) }, function(core, world)
			local outcomes = join(core)
			world.deletes[1].answer(true, nil)
			world.deletes[1].answer(true, nil)
			world.deletes[1].answer(false, "late")
			helpers.assert_eq(accounts(world), { "a", "b" })
			helpers.assert_eq(outcomes, {})
		end)
	end)

	helpers.it("clears a journal kept before any state was saved without creating one", function()
		with_store({ [JOURNAL] = { "old" } }, function(core, world)
			helpers.assert_eq(accounts(world), { "old" })
			world.deletes[1].answer(true, nil)
			helpers.assert_nil(world.store[JOURNAL])
			helpers.assert_nil(world.store[STATE])
			helpers.assert_eq(join(core), { "true nil" })
			helpers.assert_eq(#world.deletes, 1)
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Waiters =======
-- ==========================
-- ==========================

helpers.describe("Keychain cleanup waiters", function()
	helpers.it("share the running cleanup and each hear its result once", function()
		with_store({ [STATE] = state({}, { "a" }) }, function(core, world)
			local first, second = join(core), join(core)
			core.retry_pending_api_token_deletes()
			helpers.assert_eq(#world.deletes, 1)
			helpers.assert_eq(core.configuration_idle(), false)
			world.deletes[1].answer(true, nil)
			helpers.assert_eq(first, { "true nil" })
			helpers.assert_eq(second, { "true nil" })
		end)
	end)

	helpers.it("still hear the result when an earlier waiter raises", function()
		with_store({ [STATE] = state({}, { "a" }) }, function(core, world)
			core.retry_pending_api_token_deletes(function() error("waiter failed") end)
			local outcomes = join(core)
			world.deletes[1].answer(true, nil)
			helpers.assert_eq(outcomes, { "true nil" })
		end)
	end)

	helpers.it("may start the next cleanup from their own callback", function()
		with_store({ [STATE] = state({}, { "a" }) }, function(core, world)
			local nested
			core.retry_pending_api_token_deletes(function() nested = join(core) end)
			world.deletes[1].answer(false, "locked")
			helpers.assert_eq(#world.deletes, 2, "the failed cleanup is over, so a new one starts")
			world.deletes[2].answer(true, nil)
			helpers.assert_eq(nested, { "true nil" })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Used Account =======
-- ===============================
-- ===============================

helpers.describe("Keychain accounts still in use", function()
	helpers.it("are never deleted, only taken off the list", function()
		with_store({ [STATE] = state({ entry("a", "keychain:a#r1"), entry("b") }, { "a", "a#r1", "b" }) },
			function(core, world)
				local outcomes = join(core)
				helpers.assert_eq(accounts(world), { "a" }, "the superseded account alone")
				world.deletes[1].answer(true, nil)
				helpers.assert_eq(#world.deletes, 1)
				helpers.assert_eq(outcomes, { "true nil" })
				helpers.assert_eq(world.store[STATE].pending_keychain_deletes, {})
			end)
	end)

	helpers.it("leave the journal after the accounts that were deleted", function()
		local store = { [STATE] = state({ entry("kept") }), [JOURNAL] = { "kept", "old" } }
		Fixture.with_core({ store = store }, function(core, world)
			local journals = {}
			world.fault = function(op, key, value)
				if key == JOURNAL and op ~= "read" then journals[#journals + 1] = Fixture.copy(value) or "erased" end
			end
			core.load_api_entries()
			world.deletes[1].answer(true, nil)
			helpers.assert_eq(accounts(world), { "old" })
			helpers.assert_eq(journals, { { "kept" }, "erased" })
			helpers.assert_eq(world.store[STATE].pending_keychain_deletes, {})
		end)
	end)

	helpers.it("include the one named after an entry whose token is still readable", function()
		-- An interrupted move to the Keychain: the entry is still in the older format
		with_store({ [Fixture.ENTRIES_KEY] = { entry("a", "sk-a") }, [JOURNAL] = { "a" } }, function(_, world)
			helpers.assert_eq(#world.deletes, 0)
			helpers.assert_eq(#world.encrypts, 1, "the interrupted move starts again")
			world.encrypts[1].succeed()
			helpers.assert_eq(#world.deletes, 0)
			helpers.assert_eq(world.store[STATE], state({ entry("a", "keychain:" .. world.encrypts[1].account) }))
		end)
	end)

	helpers.it("report a list that cannot be saved", function()
		for key, reason in pairs({ [STATE] = "settings_readback_failed", [JOURNAL] = "cleanup_journal_failed" }) do
			Fixture.with_core({ store = { [STATE] = state({ entry("a") }, { "a" }), [JOURNAL] = { "a" } } },
				function(core, world)
					world.fault = function(op, name)
						if name == key and op ~= "read" then return "refuse" end
					end
					core.load_api_entries()
					helpers.assert_eq(join(core), { "false " .. reason })
					helpers.assert_eq(#world.deletes, 0, "an account in use is spared even then")
				end)
		end
	end)
end)





-- ===========================
-- ===========================
-- ======= 4/ Failures =======
-- ===========================
-- ===========================

helpers.describe("Failed Keychain cleanup", function()
	helpers.it("reports the reason, keeps every account owed and starts over on retry", function()
		for answered, reported in pairs({ locked = "locked", none = "keychain_delete_failed" }) do
			with_store({ [STATE] = state({}, { "a", "b" }) }, function(core, world)
				local outcomes = join(core)
				world.deletes[1].answer(true, nil)
				world.deletes[2].answer(false, answered ~= "none" and answered or nil)
				helpers.assert_eq(outcomes, { "false " .. reported })
				helpers.assert_eq(world.store[STATE].pending_keychain_deletes, { "a", "b" })
				core.retry_pending_api_token_deletes()
				helpers.assert_eq(accounts(world), { "a", "b", "a" })
			end)
		end
	end)

	helpers.it("reports deletions that cannot be recorded", function()
		for key, reason in pairs({ [STATE] = "settings_readback_failed", [JOURNAL] = "cleanup_journal_failed" }) do
			with_store({ [STATE] = state({}, { "a" }), [JOURNAL] = { "a" } }, function(core, world)
				local outcomes = join(core)
				world.fault = function(op, name)
					if name == key and op ~= "read" then return "refuse" end
				end
				world.deletes[1].answer(true, nil)
				helpers.assert_eq(outcomes, { "false " .. reason })
				world.fault = nil
				core.retry_pending_api_token_deletes()
				helpers.assert_eq(accounts(world), { "a", "a" }, "the account is still owed")
			end)
		end
	end)

	helpers.it("reports a deletion that could not start and names its account", function()
		Fixture.with_core({ store = { [STATE] = state({}, { "a" }) } }, function(core, world)
			world.on_delete = function() error("no helper") end
			core.load_api_entries()
			helpers.assert_eq(join(core), { "false keychain_delete_launch_failed" })
			local errors = Fixture.logged(world, "error")
			helpers.assert_contains(errors, "launch raised for 'a'")
			helpers.assert_contains(errors, "no helper")
			helpers.assert_eq(world.store[STATE].pending_keychain_deletes, { "a" })
		end)
	end)

	helpers.it("reports once when a start answers and then raises", function()
		with_store({ [STATE] = state({}, { "a", "b" }) }, function(core, world)
			local outcomes = join(core)
			world.on_delete = function(job)
				job.answer(true, nil)
				error("late failure")
			end
			world.deletes[1].answer(true, nil)
			helpers.assert_eq(outcomes, { "true nil" })
		end)
	end)

	helpers.it("records nothing from a deletion that outlives the failed cleanup", function()
		Fixture.with_core({ store = { [STATE] = state({}, { "a", "b" }) } }, function(core, world)
			world.on_delete = function(job)
				if job.account == "a" then
					job.answer(true, nil)
					error("late failure")
				end
			end
			core.load_api_entries()
			helpers.assert_eq(accounts(world), { "a", "b" })
			world.deletes[2].answer(true, nil)
			helpers.assert_eq(world.store[STATE].pending_keychain_deletes, { "a", "b" })
		end)
	end)
end)

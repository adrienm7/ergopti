--- tests/unit/ai/engine/remote/test_api_persistence_accounts.lua

--- ==============================================================================
--- MODULE: Remote API persistence, Keychain accounts and refused steps
--- DESCRIPTION:
--- A new secret goes to an account no committed or pending state still names, a
--- tombstone is durable before the Keychain receives it, and every refused step
--- reports its own reason while the last committed state stays in place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine_core_ports_fixture")
local entry, state, with_core, assert_result =
	Fixture.entry, Fixture.state, Fixture.with_core, Fixture.assert_result
local STATE, JOURNAL = Fixture.STATE_KEY, Fixture.JOURNAL_KEY

--- A store whose entry "a" is committed under its own account.
local function committed_store()
	return { [STATE] = state({ entry("a", "keychain:a") }, "a") }
end

local function refuse_legacy_clear(op, key)
	return op == "delete" and key == Fixture.LEGACY_ENTRIES_KEY
end

helpers.describe("the account of a replaced API key", function()
	helpers.it("skips every account a failed cleanup still owes", function()
		with_core({ store = { [STATE] = state({}, "", { "a", "a#r1" }) } }, function(_, world)
			world.deletes[1].fail("locked")
			world.set_remote({ entry("a", "secret") }, "a")
			world.persist()
			helpers.assert_eq(world.encrypts[1].account, "a#r2")
			helpers.assert_eq(world.encrypts[1].cleartext, "secret")
		end)
	end)

	helpers.it("skips an account the cleanup journal still names", function()
		with_core({ store = { [JOURNAL] = { "a" } } }, function(_, world)
			world.deletes[1].fail("locked")
			world.set_remote({ entry("a", "secret") }, "a")
			world.persist()
			helpers.assert_eq(world.encrypts[1].account, "a#r1")
			helpers.assert_eq(world.store[JOURNAL], { "a", "a#r1" },
				"the journal keeps the older debt beside the new account")
		end)
	end)

	helpers.it("skips an account whose journal record could not be cleared", function()
		with_core({}, function(_, world)
			world.set_remote({ entry("a", "secret") }, "a")
			world.persist()
			world.refuse = function(op, key) return op == "delete" and key == JOURNAL end
			world.encrypts[1].fail("denied")
			world.finish_deletes()
			world.refuse = nil
			helpers.assert_eq(world.store[JOURNAL], { "a" })
			world.persist()
			helpers.assert_eq(world.encrypts[2].account, "a#r1")
		end)
	end)

	helpers.it("never gives two entries of one save the same account", function()
		with_core({ store = { [STATE] = state({}, "", { "a" }) } }, function(_, world)
			world.deletes[1].fail("locked")
			world.set_remote({ entry("a", "one"), entry("a#r1", "two") }, "a")
			world.persist()
			world.encrypts[1].succeed()
			helpers.assert_eq(world.encrypts[1].account, "a#r1")
			helpers.assert_eq(world.encrypts[2].account, "a#r1#r1")
		end)
	end)

	helpers.it("creates no account for a local server without a key", function()
		with_core({}, function(_, world)
			local keyless = entry("local", "")
			keyless.base_url = "http://127.0.0.1:8000/v1"
			world.set_remote({ keyless }, "local")
			assert_result(world.persist(), true, nil, true)
			helpers.assert_eq(#world.encrypts, 0)
			helpers.assert_eq(world.store[STATE], state({ keyless }, "local"))
		end)
	end)

	helpers.it("keeps each entry's own account when several keys are saved", function()
		with_core({ auto_encrypt = true, auto_delete = true }, function(_, world)
			world.set_remote({ entry("a", "one"), entry("b", "keychain:b"), entry("c", "three") }, "c")
			local results = world.persist()
			assert_result(results, true, nil, true)
			helpers.assert_eq(#world.encrypts, 2, "a stored reference is not written again")
			local saved = world.store[STATE]
			helpers.assert_eq(saved.entries[1].token, "keychain:a")
			helpers.assert_eq(saved.entries[2].token, "keychain:b")
			helpers.assert_eq(saved.entries[3].token, "keychain:c")
			helpers.assert_eq(saved.active_id, "c")
			helpers.assert_eq(saved.version, 1)
			helpers.assert_eq(world.remote.get_entries()[1].token, "one",
				"the runtime list keeps the key the session is using")
		end)
	end)
end)

helpers.describe("the accounts a save retires", function()
	helpers.it("retires both the entry's account and the revision its reference names", function()
		with_core({ store = { [STATE] = state({ entry("a", "keychain:a#r3"), entry("b", "keychain:b") }, "a") } },
			function(_, world)
				world.set_remote({ entry("b", "keychain:b") }, "b")
				local results = world.persist({ delete_entry_ids = { "a", "", 5 } })
				helpers.assert_eq(world.store[STATE].pending_keychain_deletes, { "a", "a#r3" },
					"both tombstones are durable before any delete runs")
				world.finish_deletes()
				helpers.assert_eq(world.deleted(), { "a", "a#r3" }, "another entry's account is untouched")
				assert_result(results, true, nil, true)
				helpers.assert_eq(world.store[STATE], state({ entry("b", "keychain:b") }, "b"))
			end)
	end)

	helpers.it("retires the superseded revision once the new reference commits", function()
		with_core({ store = committed_store() }, function(_, world)
			world.set_remote({ entry("a", "new") }, "a")
			local results = world.persist()
			helpers.assert_eq(world.store[STATE], state({ entry("a", "keychain:a") }, "a", { "a#r1" }),
				"before the write, only the new account is owed and the old reference stands")
			world.encrypts[1].succeed()
			helpers.assert_eq(world.store[STATE], state({ entry("a", "keychain:a#r1") }, "a", { "a" }),
				"after it, only the superseded account is owed")
			world.finish_deletes()
			assert_result(results, true, nil, true)
			helpers.assert_eq(world.deleted(), { "a" })
			helpers.assert_eq(world.store[STATE].pending_keychain_deletes, {})
		end)
	end)

	helpers.it("never owes the account it references, when an entry is deleted and added again", function()
		with_core({ auto_encrypt = true, auto_delete = true }, function(_, world)
			local states = 0
			world.refuse = function(op, key, value)
				if op == "set" and key == STATE then
					states = states + 1
					helpers.assert_eq(value.entries[1].token, "keychain:a")
					helpers.assert_eq(value.pending_keychain_deletes, {}, "a crash here would lose the new key")
				end
				return false
			end
			world.set_remote({ entry("a", "secret") }, "a")
			assert_result(world.persist({ delete_entry_ids = { "a" } }), true, nil, true)
			helpers.assert_true(states > 0)
			helpers.assert_eq(world.deleted(), {})
		end)
	end)
end)

helpers.describe("a save that owes no Keychain work", function()
	--- A committed state with one tombstone whose delete was refused.
	local function with_debt(save_options, body)
		with_core({ store = { [STATE] = state({ entry("a", "keychain:a") }, "a", { "old" }) } }, function(_, world)
			world.deletes[1].fail("locked")
			body(world, world.persist(save_options))
		end)
	end

	for _, case in ipairs({
		{ name = "no delete list", options = nil },
		{ name = "an empty delete list", options = { delete_entry_ids = {} } },
		{ name = "a malformed delete list", options = { delete_entry_ids = "a" } },
		{ name = "malformed options", options = "a" },
	}) do
		helpers.it("commits at once and leaves an older tombstone alone with " .. case.name, function()
			with_debt(case.options, function(world, results)
				assert_result(results, true, nil, true)
				helpers.assert_eq(world.deleted(), { "old" }, "no cleanup is started")
				helpers.assert_eq(world.store[STATE].pending_keychain_deletes, { "old" }, "the debt stays durable")
			end)
		end)
	end

	helpers.it("retries the older tombstone with its own delete list", function()
		with_debt({ delete_entry_ids = { "z" } }, function(world, results)
			world.finish_deletes()
			assert_result(results, true, nil, true)
			helpers.assert_eq(world.deleted(), { "old", "old", "z" })
		end)
	end)
end)

helpers.describe("a refused step of a save", function()
	helpers.it("stops before the Keychain when the first journal cannot be written", function()
		with_core({}, function(core, world)
			world.refuse = function(op, key) return op == "set" and key == JOURNAL end
			world.set_remote({ entry("a", "secret") }, "a")
			assert_result(world.persist(), false, "cleanup_tombstone_failed", false)
			helpers.assert_eq(#world.encrypts, 0, "no secret without its cleanup record")
			helpers.assert_nil(world.store[STATE])
			helpers.assert_eq(core.configuration_idle(), true)
			world.refuse = nil
			world.persist()
			helpers.assert_eq(world.encrypts[1].account, "a", "the refused attempt reserved nothing")
		end)
	end)

	helpers.it("still commits a save without new keys when the journal cannot be touched", function()
		with_core({}, function(_, world)
			world.refuse = function(_, key) return key == JOURNAL end
			world.set_remote({ entry("a", "keychain:a") }, "a")
			assert_result(world.persist(), true, nil, true)
		end)
	end)

	helpers.it("keeps owing the account of a failed first write in the state that follows", function()
		with_core({}, function(_, world)
			world.set_remote({ entry("a", "secret") }, "a")
			world.persist()
			world.encrypts[1].fail("denied")
			world.deletes[1].fail("locked")
			world.set_remote({}, "")
			assert_result(world.persist(), true, nil, true)
			helpers.assert_eq(world.store[STATE], state({}, "", { "a" }))
		end)
	end)

	helpers.it("does not delete the account of a legacy entry whose migration failed", function()
		with_core({ store = { [Fixture.LEGACY_ENTRIES_KEY] = { entry("a", "secret") } } }, function(_, world)
			world.encrypts[1].fail("denied")
			helpers.assert_eq(world.deleted(), {}, "the entry still stands, and its account with it")
			helpers.assert_nil(world.store[JOURNAL])
		end)
	end)

	helpers.it("stops before the Keychain when the committed state refuses the tombstone", function()
		with_core({ store = committed_store() }, function(core, world)
			local refusals = 1
			world.refuse = function(op, key)
				if op ~= "set" or key ~= STATE or refusals == 0 then return false end
				refusals = refusals - 1
				return true
			end
			world.set_remote({ entry("a", "new") }, "a")
			assert_result(world.persist(), false, "cleanup_tombstone_failed", false)
			helpers.assert_eq(#world.encrypts, 0)
			helpers.assert_eq(world.store[STATE], committed_store()[STATE])
			helpers.assert_eq(core.configuration_idle(), true)
		end)
	end)

	helpers.it("records the tombstone in the journal while no state is committed yet", function()
		with_core({}, function(_, world)
			world.set_remote({ entry("a", "secret"), entry("b", "second") }, "a")
			world.persist()
			helpers.assert_eq(world.store[JOURNAL], { "a", "b" })
			helpers.assert_nil(world.store[STATE], "a state without its keys would hide the older entries")
		end)
	end)
end)

helpers.describe("a Keychain write that fails", function()
	helpers.it("reports a Keychain write that could not be launched and cleans its account", function()
		with_core({}, function(core, world)
			world.encrypt_raises = "before"
			world.set_remote({ entry("a", "secret") }, "a")
			local results = world.persist()
			assert_result(results, false, "keychain_encrypt_launch_failed", false)
			helpers.assert_eq(world.logged("error", "Keychain encryption launch raised for 'a'"), 1)
			helpers.assert_eq(world.logged("error", "keychain launch exploded"), 1)
			helpers.assert_eq(world.deleted(), { "a" })
			world.finish_deletes()
			helpers.assert_eq(core.configuration_idle(), true)
			helpers.assert_nil(world.store[JOURNAL])
		end)
	end)

	helpers.it("keeps the delivered result of a write whose launch raised afterwards", function()
		with_core({ auto_encrypt = true, auto_delete = true }, function(_, world)
			world.encrypt_raises = "after"
			world.set_remote({ entry("a", "secret") }, "a")
			assert_result(world.persist(), true, nil, true)
			helpers.assert_eq(world.logged("error", "Keychain encryption launch raised for 'a'"), 1)
			helpers.assert_eq(world.store[STATE].entries[1].token, "keychain:a")
		end)
	end)

	helpers.it("waits for the cleanup of a delivered write whose launch raised afterwards", function()
		with_core({ auto_encrypt = true }, function(_, world)
			world.encrypt_raises = "after"
			world.set_remote({ entry("a", "secret") }, "a")
			local results = world.persist({ delete_entry_ids = { "old" } })
			helpers.assert_eq(#results, 0)
			world.finish_deletes()
			assert_result(results, true, nil, true)
		end)
	end)

	helpers.it("refuses a write answered for another account, even as a success", function()
		with_core({}, function(_, world)
			world.set_remote({ entry("a", "secret") }, "a")
			local results = world.persist()
			world.encrypts[1].answer(true, "keychain:b", nil)
			assert_result(results, false, "keychain_encrypt_failed", false)
			helpers.assert_nil(world.store[STATE])
		end)
	end)

	helpers.it("ignores a write that answers twice", function()
		with_core({}, function(_, world)
			world.set_remote({ entry("a", "one"), entry("b", "two") }, "a")
			world.persist()
			world.encrypts[1].succeed()
			world.encrypts[1].succeed()
			helpers.assert_eq(#world.encrypts, 2, "the second key is written once")
		end)
	end)
end)

helpers.describe("a publication that is refused", function()
	helpers.it("keeps the legacy entries when the state that replaces them is refused", function()
		local legacy = { entry("a", "keychain:a") }
		with_core({ store = { [Fixture.LEGACY_ENTRIES_KEY] = legacy, [Fixture.LEGACY_ACTIVE_KEY] = "a" },
			refuse = function(op, key) return op == "set" and key == STATE end }, function(_, world)
			helpers.assert_eq(world.logged("error", "will retry on next load: settings_readback_failed"), 1)
			helpers.assert_eq(world.store[Fixture.LEGACY_ENTRIES_KEY], legacy)
			helpers.assert_eq(world.store[Fixture.LEGACY_ACTIVE_KEY], "a")
		end)
	end)

	helpers.it("passes on the Keychain's reason and cleans the unpublished account", function()
		with_core({ store = committed_store() }, function(_, world)
			world.set_remote({ entry("a", "new") }, "a")
			local results = world.persist()
			world.encrypts[1].fail("denied")
			assert_result(results, false, "denied", false)
			helpers.assert_eq(world.deleted(), { "a#r1" })
			world.encrypts[1].succeed()
			helpers.assert_eq(#results, 1)
			world.finish_deletes()
			helpers.assert_eq(world.store[STATE], committed_store()[STATE], "the committed key still stands")
		end)
	end)

	helpers.it("refuses to publish entries that changed during the write, and cleans the account", function()
		with_core({ store = committed_store() }, function(_, world)
			world.set_remote({ entry("a", "new") }, "a")
			local results = world.persist()
			world.set_remote({ entry("a", "newer") }, "a")
			world.encrypts[1].succeed()
			assert_result(results, false, "stale_runtime_state", false)
			helpers.assert_eq(world.store[STATE].entries, { entry("a", "keychain:a") })
			helpers.assert_eq(world.deleted(), { "a#r1" })
		end)
	end)

	helpers.it("names a refused final publication and cleans the unpublished account", function()
		with_core({ store = committed_store() }, function(_, world)
			world.set_remote({ entry("a", "new") }, "a")
			local results = world.persist()
			local refused = false
			world.refuse = function(op, key)
				if refused or op ~= "set" or key ~= STATE then return false end
				refused = true
				return true
			end
			world.encrypts[1].succeed()
			assert_result(results, false, "settings_readback_failed", false)
			helpers.assert_eq(world.store[STATE].entries, { entry("a", "keychain:a") })
			helpers.assert_eq(world.deleted(), { "a#r1" })
		end)
	end)

	helpers.it("refuses malformed runtime entries without starting anything", function()
		with_core({}, function(core, world)
			world.set_remote({ entry("a", "secret", "") }, "a")
			assert_result(world.persist(), false, "invalid_api_state", false)
			helpers.assert_eq(#world.encrypts, 0)
			helpers.assert_eq(world.logged("error", "Runtime API entry schema is malformed"), 1)
			helpers.assert_eq(core.configuration_idle(), true)
		end)
	end)
end)

helpers.describe("a durable save that leaves something behind", function()
	helpers.it("reports a legacy copy left behind although the state is durable", function()
		with_core({}, function(_, world)
			world.refuse = refuse_legacy_clear
			assert_result(world.persist(), false, "legacy_cleanup_failed", true)
			helpers.assert_eq(world.store[STATE], state({}, ""))
		end)
	end)

	helpers.it("reports a legacy copy left behind after a successful Keychain cleanup too", function()
		with_core({ auto_encrypt = true, auto_delete = true }, function(_, world)
			world.refuse = refuse_legacy_clear
			world.set_remote({ entry("a", "secret") }, "a")
			assert_result(world.persist(), false, "legacy_cleanup_failed", true)
			helpers.assert_eq(world.store[STATE].entries[1].token, "keychain:a")
		end)
	end)

	helpers.it("reports a refused Keychain cleanup of a durable state with its reason", function()
		with_core({ store = committed_store() }, function(_, world)
			world.set_remote({}, "")
			local results = world.persist({ delete_entry_ids = { "a" } })
			world.deletes[1].fail("locked")
			assert_result(results, false, "locked", true)
			helpers.assert_eq(world.store[STATE], state({}, "", { "a" }))
		end)
	end)
end)

--- tests/unit/ai/engine/remote/test_api_state_storage_faults.lua

--- ==============================================================================
--- MODULE: Remote API state over a failing settings store
--- DESCRIPTION:
--- A save is announced only after the store read back exactly what was
--- written. Each case makes one settings operation refuse, raise or answer
--- something else, and checks the reported outcome and what stays on disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.llm_core_fixture")

local STATE, JOURNAL = Fixture.STATE_KEY, Fixture.JOURNAL_KEY

local function entry(id, token)
	return { id = id, provider = "openai", model = "gpt", token = token or ("keychain:" .. id) }
end

local function state(entries, active_id, pending)
	return { version = 1, entries = entries, active_id = active_id or "",
		pending_keychain_deletes = pending or {} }
end

--- Saves the runtime entries and returns the one reported outcome.
--- @param core table
--- @return table outcome { ok, reason, durable, count }
local function save(core)
	local outcome = { count = 0 }
	core.persist_api_entries(function(ok, reason, durable)
		outcome.ok, outcome.reason, outcome.durable = ok, reason, durable
		outcome.count = outcome.count + 1
	end)
	return outcome
end

local function assert_outcome(outcome, ok, reason, durable, label)
	helpers.assert_eq(outcome.count, 1, label)
	helpers.assert_eq(outcome.ok, ok, label)
	helpers.assert_eq(outcome.reason, reason, label)
	helpers.assert_eq(outcome.durable, durable, label)
end

--- Answers the nth matching settings operation with one verdict.
--- @param world table
--- @param rules table[] { op, key, nth, verdict }
local function script(world, rules)
	local seen = {}
	world.fault = function(op, key, value)
		local id = op .. " " .. key
		seen[id] = (seen[id] or 0) + 1
		for _, rule in ipairs(rules) do
			if rule[1] == op and rule[2] == key and (rule[3] == seen[id] or rule[3] == "every") then
				if type(rule[4]) == "function" then return rule[4](value) end
				return rule[4]
			end
		end
		return nil
	end
end

--- A core whose saved state holds entry "a" and whose runtime added "b".
local function with_saved_state(body)
	local saved = state({ entry("a") }, "a")
	Fixture.with_core({ store = { [STATE] = Fixture.copy(saved) } }, function(core, world)
		helpers.assert_eq(core.load_api_entries(), true)
		world.entries = { entry("a"), entry("b") }
		world.active_id = "b"
		body(core, world, saved)
	end)
end





-- =================================
-- =================================
-- ======= 1/ Combined State =======
-- =================================
-- =================================

helpers.describe("Saving the API state", function()
	helpers.it("commits the runtime entries and makes them the next rollback point", function()
		with_saved_state(function(core, world)
			assert_outcome(save(core), true, nil, true)
			local committed = state({ entry("a"), entry("b") }, "b")
			helpers.assert_eq(world.store[STATE], committed)
			world.entries = { entry("b") }
			script(world, { { "set", STATE, 1, "refuse" } })
			assert_outcome(save(core), false, "settings_readback_failed", false)
			helpers.assert_eq(world.store[STATE], committed)
		end)
	end)

	helpers.it("restores the previous state when the write is refused or raises", function()
		for verdict, detail in pairs({ refuse = "set returned false", raise = "settings port raised" }) do
			with_saved_state(function(core, world, saved)
				script(world, { { "set", STATE, 1, verdict } })
				assert_outcome(save(core), false, "settings_readback_failed", false, verdict)
				helpers.assert_eq(world.store[STATE], saved, verdict)
				local errors = Fixture.logged(world, "error")
				helpers.assert_contains(errors, "API settings write raised")
				helpers.assert_contains(errors, detail)
				helpers.assert_true(errors:find("rollback", 1, true) == nil, "the rollback succeeded")
				local sets = 0
				for _, operation in ipairs(world.settings_log) do
					if operation == "set " .. STATE then sets = sets + 1 end
				end
				helpers.assert_eq(sets, 2, "the attempt, then the restored value")
			end)
		end
	end)

	helpers.it("restores the previous state when the store reads back anything else", function()
		local function altered(change)
			return function()
				local value = state({ entry("a"), entry("b") }, "b")
				local replaced = change(value)
				return { read = replaced == nil and value or replaced }
			end
		end
		for label, verdict in pairs({
			unreadable = "refuse",
			lost = { read = nil },
			["nested value changed"] = altered(function(value) value.entries[2].model = "other" end),
			["field lost"] = altered(function(value) value.entries[2].model = nil end),
			["field added"] = altered(function(value) value.entries[2].extra = true end),
			["type changed"] = altered(function(value) value.version = "1" end),
			["text instead of a state"] = altered(function() return "state" end),
		}) do
			with_saved_state(function(core, world, saved)
				script(world, { { "read", STATE, 1, verdict } })
				assert_outcome(save(core), false, "settings_readback_failed", false, label)
				helpers.assert_eq(world.store[STATE], saved, label)
				local errors = Fixture.logged(world, "error")
				helpers.assert_contains(errors, "not confirmed by exact readback", label)
				helpers.assert_true(errors:find("rollback", 1, true) == nil, label)
			end)
		end
	end)
end)

helpers.describe("Rolling back a failed API state save", function()
	helpers.it("leaves no state behind when the first save ever fails", function()
		Fixture.with_core({ entries = { entry("a") }, active_id = "a" }, function(core, world)
			script(world, { { "read", STATE, 1, { read = "torn" } } })
			assert_outcome(save(core), false, "settings_readback_failed", false)
			helpers.assert_nil(world.store[STATE])
			helpers.assert_true(Fixture.logged(world, "error"):find("rollback", 1, true) == nil)
		end)
	end)

	helpers.it("reports a rollback that fails or cannot be verified", function()
		with_saved_state(function(core, world)
			script(world, { { "set", STATE, "every", "refuse" } })
			assert_outcome(save(core), false, "settings_readback_failed", false)
			helpers.assert_contains(Fixture.logged(world, "error"), "API settings rollback raised")
		end)
		for label, verdict in pairs({ torn = { read = "torn" }, unreadable = "refuse" }) do
			with_saved_state(function(core, world)
				script(world, { { "read", STATE, "every", verdict } })
				assert_outcome(save(core), false, "settings_readback_failed", false, label)
				helpers.assert_contains(Fixture.logged(world, "error"), "rollback could not be verified", label)
			end)
		end
		Fixture.with_core({ entries = { entry("a") } }, function(core, world)
			script(world, { { "set", STATE, 1, "refuse" }, { "delete", STATE, 1, "refuse" } })
			assert_outcome(save(core), false, "settings_readback_failed", false)
			local errors = Fixture.logged(world, "error")
			helpers.assert_contains(errors, "API settings rollback raised")
			helpers.assert_contains(errors, "delete returned false")
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Older Keys =======
-- =============================
-- =============================

helpers.describe("Erasing the older API settings after a save", function()
	helpers.it("removes both keys", function()
		with_saved_state(function(core, world)
			world.store[Fixture.ENTRIES_KEY] = { entry("a", "sk-secret") }
			world.store[Fixture.ACTIVE_KEY] = "a"
			assert_outcome(save(core), true, nil, true)
			helpers.assert_nil(world.store[Fixture.ENTRIES_KEY])
			helpers.assert_nil(world.store[Fixture.ACTIVE_KEY])
		end)
	end)

	helpers.it("reports a durable save whose cleanup failed when one key resists", function()
		for _, key in ipairs({ Fixture.ENTRIES_KEY, Fixture.ACTIVE_KEY }) do
			for label, case in pairs({
				["delete refused"] = { { "delete", key, 1, "refuse" }, "cleanup raised" },
				["delete raised"] = { { "delete", key, 1, "raise" }, "cleanup raised" },
				["still readable"] = { { "read", key, 1, { read = "left" } }, "cleanup was not confirmed by readback" },
				["unreadable"] = { { "read", key, 1, "refuse" }, "cleanup was not confirmed by readback" },
			}) do
				with_saved_state(function(core, world)
					script(world, { case[1] })
					assert_outcome(save(core), false, "legacy_cleanup_failed", true, key .. " " .. label)
					helpers.assert_contains(Fixture.logged(world, "error"), "Legacy API settings " .. case[2], label)
					helpers.assert_eq(world.store[STATE], state({ entry("a"), entry("b") }, "b"), "the save itself holds")
				end)
			end
		end
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Cleanup Journal =======
-- ==================================
-- ==================================

helpers.describe("Cleanup journal before the first saved state", function()
	--- A first save of two readable tokens, listed out of order.
	local function with_first_save(options, body)
		Fixture.with_core({ store = options.store,
			entries = { entry("b", "sk-b"), entry("a", "sk-a") } }, body)
	end

	helpers.it("names every account, sorted, before the first secret reaches the Keychain", function()
		with_first_save({}, function(core, world)
			world.on_encrypt = function() world.journal_at_encrypt = Fixture.copy(world.store[JOURNAL]) end
			local outcome = save(core)
			helpers.assert_eq(world.journal_at_encrypt, { "a", "b" })
			helpers.assert_nil(world.store[STATE])
			world.encrypts[1].succeed()
			world.encrypts[2].succeed()
			assert_outcome(outcome, true, nil, true)
			helpers.assert_nil(world.store[JOURNAL], "a committed save leaves no journal")
		end)
	end)

	helpers.it("sends no secret when it cannot be written, and leaves none behind", function()
		for label, case in pairs({
			refused = { { { "set", JOURNAL, 1, "refuse" } }, "journal set returned false" },
			raised = { { { "set", JOURNAL, 1, "raise" } }, "settings port raised" },
			["read back differently"] = { { { "read", JOURNAL, 1, { read = { "a" } } } }, "not confirmed by exact readback" },
			unreadable = { { { "read", JOURNAL, 1, "refuse" } }, "not confirmed by exact readback" },
		}) do
			with_first_save({}, function(core, world)
				script(world, case[1])
				assert_outcome(save(core), false, "cleanup_tombstone_failed", false, label)
				helpers.assert_eq(#world.encrypts, 0, label)
				helpers.assert_nil(world.store[JOURNAL], label)
				local errors = Fixture.logged(world, "error")
				helpers.assert_contains(errors, case[2], label)
				helpers.assert_true(errors:find("rollback", 1, true) == nil, label .. ": the rollback succeeded")
			end)
		end
	end)

	helpers.it("goes back to the accounts it already named", function()
		with_first_save({ store = { [JOURNAL] = { "old" } } }, function(core, world)
			local entries = world.entries
			helpers.assert_eq(core.load_api_entries(), true)
			world.deletes[1].answer(false, "locked")
			world.entries = entries
			local written = {}
			script(world, { { "set", JOURNAL, 1, function(value)
				written = Fixture.copy(value)
				return "refuse"
			end } })
			assert_outcome(save(core), false, "cleanup_tombstone_failed", false)
			helpers.assert_eq(written, { "a", "b", "old" })
			helpers.assert_eq(world.store[JOURNAL], { "old" })
			helpers.assert_true(Fixture.logged(world, "error"):find("rollback", 1, true) == nil)
			-- The account stays owed: the next cleanup asks for it again
			core.retry_pending_api_token_deletes()
			helpers.assert_eq(world.deletes[2].account, "old")
		end)
	end)

	helpers.it("reports a rollback that fails or cannot be verified", function()
		with_first_save({}, function(core, world)
			script(world, { { "set", JOURNAL, 1, "refuse" }, { "delete", JOURNAL, 1, "refuse" } })
			assert_outcome(save(core), false, "cleanup_tombstone_failed", false)
			local errors = Fixture.logged(world, "error")
			helpers.assert_contains(errors, "journal rollback raised")
			helpers.assert_contains(errors, "journal clear returned false")
			helpers.assert_true(errors:find("could not be verified", 1, true) == nil)
		end)
		for label, verdict in pairs({ torn = { read = { "torn" } }, unreadable = "refuse" }) do
			with_first_save({}, function(core, world)
				script(world, { { "read", JOURNAL, "every", verdict } })
				assert_outcome(save(core), false, "cleanup_tombstone_failed", false, label)
				helpers.assert_contains(Fixture.logged(world, "error"), "journal rollback could not be verified", label)
			end)
		end
	end)
end)

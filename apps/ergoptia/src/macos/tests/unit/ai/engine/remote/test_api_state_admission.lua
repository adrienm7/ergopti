--- tests/unit/ai/engine/remote/test_api_state_admission.lua

--- ==============================================================================
--- MODULE: Admission of the saved remote API state
--- DESCRIPTION:
--- The saved entries, the active id and the Keychain tombstones are one
--- snapshot. Any malformed part refuses the whole of it and leaves the running
--- entries alone; a sound one is published exactly.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.llm_core_fixture")

--- A sound saved entry, with some fields replaced ("absent" removes one).
--- @param id string
--- @param changes table|nil
--- @return table entry
local function entry(id, changes)
	local result = { id = id, provider = "openai", model = "gpt", token = "keychain:" .. id }
	for key, value in pairs(changes or {}) do
		if value == "absent" then result[key] = nil else result[key] = value end
	end
	return result
end

--- @param entries any
--- @param active_id any
--- @param pending any
--- @return table state
local function state(entries, active_id, pending)
	return { version = 1, entries = entries, active_id = active_id or "",
		pending_keychain_deletes = pending or {} }
end

--- Loads one store and reports what was published.
--- @param store table
--- @param setup function|nil (world)
--- @return table result
local function load_store(store, setup)
	local result
	Fixture.with_core({ store = store }, function(core, world)
		if setup then setup(world) end
		local loaded = core.load_api_entries()
		result = { loaded = loaded, entries = world.entries, active_id = world.active_id,
			publications = #Fixture.calls(world, "remote.set_entries"),
			errors = Fixture.logged(world, "error"), world = world }
	end)
	return result
end

--- Asserts that a store publishes nothing.
local function assert_refused(store, label, reason, setup)
	local result = load_store(store, setup)
	helpers.assert_eq(result.loaded, false, label)
	helpers.assert_eq(result.publications, 0, label)
	if reason then helpers.assert_contains(result.errors, reason, label) end
	return result
end





-- ================================
-- ================================
-- ======= 1/ Saved Entries =======
-- ================================
-- ================================

helpers.describe("Saved API entries", function()
	helpers.it("are published with their active id, optional fields included", function()
		local entries = {
			entry("a", { label = "Work", base_url = "https://api.test/v1" }),
			entry("b", { token = "keychain:b#r10" }),
			entry("c", { token = "", base_url = "http://127.0.0.1:8000/v1" }),
			entry("d", { token = "", base_url = "http://127.0.0.1:8000/v1" }),
		}
		local result = load_store({ [Fixture.STATE_KEY] = state(entries, "b") })
		helpers.assert_eq(result.loaded, true)
		helpers.assert_eq(result.entries, entries)
		helpers.assert_eq(result.active_id, "b")
		helpers.assert_eq(result.errors, "")
	end)

	helpers.it("may be empty or have no active one", function()
		helpers.assert_eq(load_store({ [Fixture.STATE_KEY] = state({}) }).loaded, true)
		helpers.assert_eq(load_store({ [Fixture.STATE_KEY] = state({ entry("a") }, "") }).loaded, true)
	end)

	helpers.it("are refused when one field is malformed", function()
		for label, changes in pairs({
			["id absent"] = { id = "absent" }, ["id empty"] = { id = "", token = "keychain:#r1" },
			["id number"] = { id = 7 },
			["provider absent"] = { provider = "absent" }, ["provider empty"] = { provider = "" },
			["model absent"] = { model = "absent" }, ["model empty"] = { model = "" },
			["token absent"] = { token = "absent" }, ["token number"] = { token = 12 },
			["token empty away from this machine"] = { token = "", base_url = "https://api.test/v1" },
			["address number"] = { base_url = 80 }, ["label number"] = { label = 1 },
		}) do
			assert_refused({ [Fixture.STATE_KEY] = state({ entry("ok"), entry("a", changes) }) }, label,
				"Combined API state is malformed")
		end
		assert_refused({ [Fixture.STATE_KEY] = state({ "text" }) }, "entry is text")
	end)

	helpers.it("are refused when two share an id or a Keychain account", function()
		assert_refused({ [Fixture.STATE_KEY] = state({ entry("a"), entry("a", { token = "keychain:a#r1" }) }) }, "same id")
		-- "a#r1" is both an entry of its own and the first revision of "a"
		local shared = { entry("a", { token = "keychain:a#r1" }), entry("a#r1") }
		assert_refused({ [Fixture.STATE_KEY] = state(shared) }, "same account",
			"entry 'a#r1' points at a different Keychain account")
	end)

	helpers.it("are refused when the list has a hole or a named slot, even with no active entry", function()
		assert_refused({ [Fixture.STATE_KEY] = state({ [1] = entry("a"), [3] = entry("c") }) }, "hole")
		assert_refused({ [Fixture.STATE_KEY] = state({ first = entry("a") }) }, "named slot")
	end)

	helpers.it("are refused when the active id names none of them", function()
		assert_refused({ [Fixture.STATE_KEY] = state({ entry("a") }, "b") }, "unknown active id")
	end)

	helpers.it("are refused with a readable secret, which only the older format holds", function()
		assert_refused({ [Fixture.STATE_KEY] = state({ entry("a", { token = "sk-secret" }) }) }, "plaintext",
			"contains a plaintext token")
	end)

	helpers.it("reference only their own Keychain account or a numbered revision of it", function()
		for account, admitted in pairs({ ["a"] = true, ["a#r1"] = true, ["a#r9"] = true, ["a#r25"] = true,
			["a#r0"] = false, ["a#r01"] = false, ["a#r"] = false, ["a#r1x"] = false, ["a#x1"] = false,
			["ab#r1"] = false, ["b"] = false }) do
			local store = { [Fixture.STATE_KEY] = state({ entry("a", { token = "keychain:" .. account }) }) }
			if admitted then
				helpers.assert_eq(load_store(store).loaded, true, account)
			else
				assert_refused(store, account, "entry 'a' points at a different Keychain account")
			end
		end
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Snapshot Shape =======
-- =================================
-- =================================

helpers.describe("Saved API snapshot shape", function()
	helpers.it("refuses another version, a missing part or a value that is no table", function()
		local sound = state({ entry("a") }, "a")
		local function changed(key, value)
			local copy = Fixture.copy(sound)
			copy[key] = value
			return { [Fixture.STATE_KEY] = copy }
		end
		assert_refused({ [Fixture.STATE_KEY] = "text" }, "text", "Combined API state is malformed")
		assert_refused(changed("version", 2), "newer version")
		assert_refused(changed("version", "1"), "version as text")
		assert_refused(changed("version", nil), "no version")
		assert_refused(changed("entries", nil), "no entries")
		assert_refused(changed("active_id", nil), "no active id")
		assert_refused(changed("active_id", 3), "numeric active id")
		assert_refused(changed("pending_keychain_deletes", nil), "no tombstones")
		assert_refused(changed("pending_keychain_deletes", { "" }), "empty tombstone")
		assert_refused(changed("pending_keychain_deletes", { "b", 4 }), "numeric tombstone")
	end)

	helpers.it("refuses a list with a hole, a named slot, a zero slot or a fractional slot", function()
		for label, list in pairs({
			hole = { [1] = "x", [3] = "z" }, named = { "x", note = "y" },
			zero = { [0] = "x", [2] = "y" }, fraction = { [1.5] = "x", [2] = "y" },
		}) do
			assert_refused({ [Fixture.STATE_KEY] = state({}, "", list) }, label, "Combined API state is malformed")
			assert_refused({ [Fixture.JOURNAL_KEY] = list }, "journal " .. label, "journal is malformed")
		end
	end)

	helpers.it("refuses a journal of anything but account names", function()
		for label, journal in pairs({ text = "a", empty_name = { "" }, number = { 5 } }) do
			assert_refused({ [Fixture.JOURNAL_KEY] = journal, [Fixture.STATE_KEY] = state({ entry("a") }) }, label,
				"journal is malformed")
		end
	end)

	helpers.it("publishes nothing when a needed setting cannot be read, and names it", function()
		local combined = { [Fixture.STATE_KEY] = state({ entry("a") }) }
		for key, store in pairs({ [Fixture.STATE_KEY] = combined, [Fixture.JOURNAL_KEY] = combined,
			[Fixture.ENTRIES_KEY] = {}, [Fixture.ACTIVE_KEY] = {} }) do
			for verdict, detail in pairs({ refuse = ": false", raise = "settings port raised" }) do
				local result = assert_refused(Fixture.copy(store), key .. " " .. verdict, "read failed for '" .. key .. "'",
					function(world)
						world.fault = function(op, name)
							if op == "read" and name == key then return verdict end
						end
					end)
				helpers.assert_contains(result.errors, detail)
			end
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Older Format =======
-- ===============================
-- ===============================

helpers.describe("Saved API entries in the older format", function()
	helpers.it("are refused when the list or an entry is malformed", function()
		assert_refused({ [Fixture.ENTRIES_KEY] = { [2] = entry("a") } }, "hole", "is not a dense array")
		assert_refused({ [Fixture.ENTRIES_KEY] = "text" }, "text", "is not a dense array")
		assert_refused({ [Fixture.ENTRIES_KEY] = { entry("a", { model = "" }) } }, "no model",
			"Legacy API entry schema is malformed")
		assert_refused({ [Fixture.ENTRIES_KEY] = { entry("a") }, [Fixture.ACTIVE_KEY] = "b" }, "unknown active id",
			"Legacy API entry schema is malformed")
	end)

	helpers.it("are refused with an active id that is no text", function()
		assert_refused({ [Fixture.ENTRIES_KEY] = { entry("a") }, [Fixture.ACTIVE_KEY] = 4 }, "numeric active id")
	end)

	helpers.it("are published with their readable token, then moved to the Keychain", function()
		local entries = { entry("a", { token = "sk-secret" }) }
		local result = load_store({ [Fixture.ENTRIES_KEY] = entries, [Fixture.ACTIVE_KEY] = "a" })
		helpers.assert_eq(result.loaded, true)
		helpers.assert_eq(result.entries, entries)
		helpers.assert_eq(result.active_id, "a")
		helpers.assert_eq(result.world.encrypts[1].cleartext, "sk-secret")
	end)

	helpers.it("yield to the current format, whose load erases them", function()
		local store = { [Fixture.STATE_KEY] = state({ entry("new") }, "new"),
			[Fixture.ENTRIES_KEY] = { entry("old", { token = "sk-secret" }) }, [Fixture.ACTIVE_KEY] = "old" }
		local result = load_store(store)
		helpers.assert_eq(result.active_id, "new")
		helpers.assert_nil(store[Fixture.ENTRIES_KEY])
		helpers.assert_nil(store[Fixture.ACTIVE_KEY])
	end)

	helpers.it("write nothing on a first start without any", function()
		local store = {}
		local result = load_store(store)
		helpers.assert_eq(result.loaded, true)
		helpers.assert_eq(result.entries, {})
		helpers.assert_nil(next(store))
		for _, operation in ipairs(result.world.settings_log) do
			helpers.assert_true(operation:find("^read ") ~= nil, operation)
		end
	end)
end)

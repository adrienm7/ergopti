--- tests/unit/ai/engine/settings/entries/test_api_entries_keys_behaviour.lua

--- ==============================================================================
--- MODULE: API Entries Keys Behaviour
--- DESCRIPTION:
--- Which keys a save stores in the secret service, which references it deletes
--- once the file stops naming them, and what a refusal leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.api_entries_world")

local case, row, unchanged = World.case, World.row, World.unchanged
local CEREBRAS = { provider = "cerebras", token = "key", label = "label" }
local A, B = "secret-service:a#0", "secret-service:b#0"

--- A world holding "a" and "b", their keys in the secret service, "a" selected.
--- @param world table
--- @return table entries
local function both_stored(world)
	world.secrets = { [A] = "key-a", [B] = "key-b" }
	world.store({ row("a", { token = A }), row("b", { token = B }) }, { active_id = "a" })
	return world.open()
end

--- A world holding "a" and "b" with their keys in plaintext.
--- @param world table
--- @return table entries
local function both_plaintext(world)
	world.store({ row("a"), row("b") }, { active_id = "a" })
	return world.open()
end

--- The stored key fields, in order.
--- @param world table
--- @return table tokens
local function stored_tokens(world)
	local tokens = {}
	for index, entry in ipairs(world.decoded().entries) do tokens[index] = entry.token end
	return tokens
end

helpers.describe("api_entries: reading the keys", function()
	case("reads every reference in one request", function(world)
		local entries = both_stored(world)
		helpers.assert_eq({ entries.get("a").token, entries.get("b").token }, { "key-a", "key-b" })
		helpers.assert_eq(world.lookups, { { A, B } })
		helpers.assert_eq({ entries.key_missing("a"), entries.plaintext_keys() }, { false, {} })
	end)

	case("never asks the service for a key the file still holds", function(world)
		world.secrets = { [A] = "key-a" }
		world.store({ row("a", { token = A }), row("b") })
		helpers.assert_eq(#world.open().list(), 2)
		helpers.assert_eq(world.lookups, { { A } })
	end)

	case("a row it cannot use keeps its reference in the file, never its key", function(world)
		world.secrets = { [A] = "key-a", [B] = "key-b" }
		world.store({ row("a", { token = A, label = "" }), row("b", { token = B }) })
		local entries = world.open()
		helpers.assert_eq(entries.set_active("b"), true)
		helpers.assert_eq(stored_tokens(world), { A, B })
		helpers.assert_eq(world.decoded().entries[1].label, "")
	end)

	case("an entry of a retired provider is not listed for a new key", function(world)
		world.store({ row("a", { token = A, provider = "retired_provider" }) })
		helpers.assert_eq(world.open().list(), {})
		helpers.assert_eq(world.reports[1].reason, "its provider is absent from the published cloud and local catalogues")
	end)

	case("a key given, then taken from a local entry leaves no key and no old reference", function(world)
		world.store({ row("a", { token = A, provider = "lmstudio" }) })
		local entries = world.open()
		helpers.assert_eq(entries.set_token("a", "new"), true)
		local changed = entries.upsert_local("lmstudio", { token = "" }, entries.capture_source(), function() return true end)
		helpers.assert_eq({ changed.token, stored_tokens(world), entries.key_missing("a") }, { "", { "" }, false })
	end)

	case("an entry whose key is gone waits for a new one", function(world)
		local entries = both_stored(world)
		world.secrets[A] = nil
		helpers.assert_eq(entries.get("a").token, "")
		helpers.assert_eq({ entries.key_missing("a"), entries.key_missing("b"), entries.key_missing("c") }, { true, false, false })
		helpers.assert_eq(world.reports, {})
		helpers.assert_eq(entries.set_model("a", "other"), true)
		helpers.assert_eq(stored_tokens(world), { A, B }, "the reference is kept")
	end)

	case("a new key replaces the reference of a gone one", function(world)
		local entries = both_stored(world)
		world.secrets[A] = nil
		helpers.assert_eq(entries.set_token("a", "new"), true)
		helpers.assert_eq(entries.key_missing("a"), false)
		helpers.assert_eq(stored_tokens(world), { "secret-service:a#1", B })
		helpers.assert_eq(world.cleared, { A })
	end)

	case("a key that cannot be read keeps its row out of use, and says why", function(world)
		world.lookup_refusal = "locked"
		local entries = both_stored(world)
		helpers.assert_eq(entries.list(), {})
		-- Both rows, then the selection that no usable entry answers.
		helpers.assert_eq({ #world.reports, world.reports[1].name, world.reports[1].reason },
			{ 3, "entries[id=a]", "its key is in the desktop secret service, which could not be read (locked)" })
		helpers.assert_eq(entries.key_missing("a"), false)
	end)
end)

helpers.describe("api_entries: storing the keys", function()
	case("stores only the keys that changed", function(world)
		local entries = both_stored(world)
		helpers.assert_eq(entries.set_active("b"), true)
		helpers.assert_eq({ world.stores, world.cleared }, { {}, {} })
		helpers.assert_eq(entries.set_token("a", "new"), true)
		helpers.assert_eq(world.stores, { { "a", "new" } })
		helpers.assert_eq(world.cleared, { A }, "the replaced key goes")
		helpers.assert_eq(stored_tokens(world), { "secret-service:a#1", B })
		helpers.assert_eq(entries.set_active("a"), true)
		helpers.assert_eq({ #world.stores, #world.cleared }, { 1, 1 })
		helpers.assert_eq(world.logged("error", "could not be saved"), 0)
		helpers.assert_eq(world.decoded().active_id, "a")
	end)

	case("a keyless local entry needs no key in the service", function(world)
		local entry = world.open().add({ provider = "lmstudio", token = "", label = "local" })
		helpers.assert_eq({ world.stores, stored_tokens(world) }, { {}, { "" } })
		local reloaded = world.open()
		helpers.assert_eq({ reloaded.get(entry.id).token, reloaded.key_missing(entry.id) }, { "", false })
		helpers.assert_eq({ reloaded.plaintext_keys(), reloaded.migrate_plaintext(), world.stores }, { {}, true, {} })
		helpers.assert_eq(world.logged("start", "Moving"), 0)
	end)

	case("a removed entry's key goes with it", function(world)
		local entries = both_stored(world)
		helpers.assert_eq(entries.remove("a"), true)
		helpers.assert_eq(world.cleared, { A })
		helpers.assert_eq(entries.remove("b"), true)
		helpers.assert_eq(world.cleared, { A, B })
	end)

	case("a key the service will not delete is only reported", function(world)
		local entries = both_stored(world)
		world.refuse_clear = true
		helpers.assert_eq(entries.remove("a"), true)
		helpers.assert_eq(world.stored_ids(), { "b" })
		helpers.assert_eq(world.logged("warn", "A replaced API key stays in the secret service under '" .. A .. "'."), 1)
	end)

	case("a deleted key is not reported", function(world)
		both_stored(world).remove("a")
		helpers.assert_eq(world.logged("warn", "A replaced API key"), 0)
	end)
end)

helpers.describe("api_entries: a save the secret service refuses", function()
	case("deletes the keys it had stored and keeps the reason until the next save", function(world)
		local entries = both_plaintext(world)
		helpers.assert_nil(entries.store_refusal())
		world.refuse_store = function(id) return id == "b" end
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_active("b") end), false)
		helpers.assert_eq(world.stores, { { "a", "key-a" }, { "b", "key-b" } })
		helpers.assert_eq(world.cleared, { "secret-service:a#1" })
		helpers.assert_eq(entries.store_refusal(), "store refused")
		helpers.assert_eq(world.logged("error", "the desktop secret service refused a key (store refused)"), 1)
		world.refuse_store = nil
		helpers.assert_eq(entries.set_active("b"), true)
		helpers.assert_nil(entries.store_refusal())
	end)

	case("forgets the reason when the next save fails for another one", function(world)
		local entries = both_plaintext(world)
		world.refuse_store = function() return true end
		entries.set_active("b")
		world.refuse_store = nil
		os.rename = function() return nil, "rename refused" end
		helpers.assert_eq(entries.set_active("b"), false)
		helpers.assert_nil(entries.store_refusal())
	end)

	case("stops at the first refusal", function(world)
		local entries = both_plaintext(world)
		world.refuse_store = function() return true end
		helpers.assert_eq(entries.set_active("b"), false)
		helpers.assert_eq(#world.stores, 1)
	end)

	case("an addition reports it once, without the detail", function(world)
		local entries = both_stored(world)
		world.refuse_store = function() return true end
		helpers.assert_eq({ unchanged(world, entries, function() return select(2, entries.add(CEREBRAS)) end) },
			{ "the entry could not be saved", true })
		helpers.assert_eq(entries.store_refusal(), "store refused")
		helpers.assert_eq(world.logged("error", "The API entry could not be saved."), 1)
		helpers.assert_eq(world.logged("error", "refused a key"), 0)
		entries.add({ provider = "cerebras", token = "", label = "label" })
		helpers.assert_nil(entries.store_refusal(), "an invalid addition was not refused by the service")
		world.refuse_store = nil
		helpers.assert_not_nil(entries.add(CEREBRAS))
		helpers.assert_nil(entries.store_refusal())
	end)
end)

helpers.describe("api_entries: a new key", function()
	case("replaces the key and nothing else", function(world)
		local entries = both_stored(world)
		helpers.assert_eq(entries.set_token("b", "new"), true)
		helpers.assert_eq({ entries.get("a").token, entries.get("b").token, entries.active().id }, { "key-a", "new", "a" })
		helpers.assert_eq(world.secrets, { [A] = "key-a", ["secret-service:b#1"] = "new" })
		helpers.assert_eq(world.logged("info", "API entry 'b' has a new key."), 1)
	end)

	case("refuses an empty key, a key that is not text and an unknown entry", function(world)
		local entries = both_stored(world)
		for _, arguments in ipairs({ { "a", "" }, { "a", 3 }, { "a" }, { "c", "new" } }) do
			helpers.assert_eq(unchanged(world, entries, function() return entries.set_token(arguments[1], arguments[2]) end), false)
		end
		helpers.assert_eq(world.stores, {})
	end)

	case("a refused one leaves the previous key in use", function(world)
		local entries = both_stored(world)
		world.refuse_store = function() return true end
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_token("a", "new") end), false)
		world.refuse_store = nil
		helpers.assert_eq(entries.set_active("b"), true)
		helpers.assert_eq(#world.stores, 1, "no later save stores the refused key")
	end)

	case("a refused one leaves a missing key missing", function(world)
		local entries = both_stored(world)
		world.secrets[A] = nil
		world.refuse_store = function() return true end
		helpers.assert_eq(entries.set_token("a", "new"), false)
		helpers.assert_eq(entries.key_missing("a"), true)
	end)
end)

helpers.describe("api_entries: the synchronous move of plaintext keys", function()
	case("moves each key once", function(world)
		local entries = both_plaintext(world)
		helpers.assert_eq(entries.migrate_plaintext(), true)
		helpers.assert_eq(stored_tokens(world), { "secret-service:a#1", "secret-service:b#2" })
		helpers.assert_eq(world.logged("start", "Moving 2 plaintext API key(s)"), 1)
		helpers.assert_eq(world.logged("success", "2 API key(s) moved"), 1)
		helpers.assert_eq({ entries.migrate_plaintext(), #world.stores }, { true, 2 })
		helpers.assert_eq(world.logged("start", "Moving"), 1)
	end)

	case("leaves the file as it was when the service refuses", function(world)
		local entries = both_plaintext(world)
		world.refuse_store = function() return true end
		helpers.assert_eq(unchanged(world, entries, entries.migrate_plaintext), false)
		helpers.assert_eq(world.logged("error", "2 API key(s) stay in plaintext"), 1)
		helpers.assert_eq(world.logged("success", "moved"), 0)
	end)
end)

helpers.describe("api_entries: the background move of plaintext keys", function()
	local STORED, TOKENS = { a = "secret-service:a#9", b = "secret-service:b#9" }, { a = "key-a", b = "key-b" }

	case("lists only the keys left in plaintext", function(world)
		world.secrets = { [A] = "key-a" }
		world.store({ row("a", { token = A }), row("l", { provider = "lmstudio", token = "" }), row("b"), row("c") })
		helpers.assert_eq(world.open().plaintext_keys(), { { id = "b", token = "key-b" }, { id = "c", token = "key-c" } })
	end)

	case("does not list a key another save is publishing", function(world)
		local entries, seen = both_stored(world), nil
		local rename = os.rename
		os.rename = function(...) seen = entries.plaintext_keys(); return rename(...) end
		helpers.assert_not_nil(entries.add(CEREBRAS))
		helpers.assert_eq(seen, {})
	end)

	case("moves one key beside entries that need no move", function(world)
		world.secrets = { [A] = "key-a" }
		world.store({ row("a", { token = A }), row("l", { provider = "lmstudio", token = "" }), row("b") })
		local entries = world.open()
		helpers.assert_eq(entries.plaintext_keys(), { { id = "b", token = "key-b" } })
		helpers.assert_eq({ entries.publish_migrated({ b = STORED.b }, { b = "key-b" }) }, { true })
		helpers.assert_eq(stored_tokens(world), { A, "", STORED.b })
	end)

	case("publishes the stored references without calling the service", function(world)
		local entries = both_plaintext(world)
		local published, reason = entries.publish_migrated(STORED, TOKENS)
		helpers.assert_eq({ published, reason }, { true })
		helpers.assert_eq({ world.stores, world.cleared }, { {}, {} })
		helpers.assert_eq(stored_tokens(world), { STORED.a, STORED.b })
		helpers.assert_eq({ entries.get("a").token, entries.plaintext_keys() }, { "key-a", {} })
		helpers.assert_eq({ entries.publish_migrated(STORED, TOKENS) }, { false, "no plaintext key is left to move", false, true })
	end)

	for label, vector in pairs({
		["a key changed"] = { STORED, { a = "key-a", b = "older" } },
		["a reference is missing"] = { { a = STORED.a }, TOKENS },
		["a reference is not text"] = { { a = STORED.a, b = true }, TOKENS },
	}) do
		case("refuses when " .. label, function(world)
			local entries = both_plaintext(world)
			local published, reason, uncertain = unchanged(world, entries, function()
				return entries.publish_migrated(vector[1], vector[2])
			end)
			helpers.assert_eq({ published, reason, uncertain == nil },
				{ false, "entry 'b' changed while its key was being moved", true })
			helpers.assert_eq(world.stores, {})
		end)
	end

	case("a refused publication is certain and leaves the stored keys to their owner", function(world)
		local entries = both_plaintext(world)
		entries.list()
		world.write("foreign")
		helpers.assert_eq({ entries.publish_migrated(STORED, TOKENS) }, { false, "the API entries file could not be published", false })
		helpers.assert_eq({ world.cleared, world.read() }, { {}, "foreign" })
		helpers.assert_eq(#entries.plaintext_keys(), 2)
		helpers.assert_eq(world.logged("error", "API entries could not be saved: source changed before publication"), 1)
	end)

	case("refuses during another publication", function(world)
		local entries, seen = both_plaintext(world), nil
		os.rename = function()
			seen = { entries.publish_migrated(STORED, TOKENS) }
			return nil, "refused"
		end
		entries.set_active("b")
		helpers.assert_eq(seen, { false, "API entries are already publishing" })
	end)
end)

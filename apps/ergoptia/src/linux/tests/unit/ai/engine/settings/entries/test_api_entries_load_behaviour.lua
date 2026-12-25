--- tests/unit/ai/engine/settings/entries/test_api_entries_load_behaviour.lua

--- ==============================================================================
--- MODULE: API Entries Load Behaviour
--- DESCRIPTION:
--- Which stored rows a load uses, which it only reports, and which files it
--- reads but refuses to write back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local World = require("tests.support.ai.api_entries_world")

local case, row, unchanged = World.case, World.row, World.unchanged
local CEREBRAS = { provider = "cerebras", token = "key", label = "label" }
local UNSUPPORTED = "its entry fields do not match this build's supported text types"

--- The ids of the usable entries.
--- @param entries table
--- @return table ids
local function ids(entries)
	local out = {}
	for index, entry in ipairs(entries.list()) do out[index] = entry.id end
	return out
end

helpers.describe("api_entries: a row the load uses", function()
	case("gives every field, an absent optional one as empty text", function(world)
		world.store({ row("a", { base_url = "https://example.test/v1" }), { id = "b", provider = "mistral", label = "B", token = "kb" } })
		local entries = world.open()
		helpers.assert_eq(entries.list(), {
			{ id = "a", provider = "cerebras", label = "label-a", token = "key-a", model = "model-a", base_url = "https://example.test/v1" },
			{ id = "b", provider = "mistral", label = "B", token = "kb", model = "", base_url = "" },
		})
		helpers.assert_eq(world.reports, {})
		helpers.assert_eq(entries.get("b").label, "B")
		helpers.assert_nil(entries.get("c"))
	end)

	case("a list handed out is the caller's own", function(world)
		world.store({ row("a") })
		local entries = world.open()
		entries.list()[1] = nil
		helpers.assert_eq(ids(entries), { "a" })
	end)

	case("reads the file once", function(world)
		world.store({ row("a") })
		local entries = world.open()
		helpers.assert_eq(ids(entries), { "a" })
		world.store({ row("b") })
		helpers.assert_eq(ids(entries), { "a" })
		entries._set_path_for_test(world.path)
		helpers.assert_eq(ids(entries), { "b" })
	end)
end)

helpers.describe("api_entries: a row the load only reports", function()
	for label, change in pairs({
		["an empty provider"] = { provider = "" }, ["an empty label"] = { label = "" }, ["a numeric label"] = { label = 3 },
		["a numeric provider"] = { provider = 3 }, ["a numeric model"] = { model = 3 }, ["a boolean address"] = { base_url = true },
		["a numeric key"] = { token = 3 }, ["an empty cloud key"] = { token = "" },
	}) do
		case("reports " .. label .. " by the row's id and keeps the row", function(world)
			local bad = row("bad", change)
			world.store({ bad, row("good") })
			local entries = world.open()
			helpers.assert_eq(ids(entries), { "good" })
			helpers.assert_eq(world.reports, { { path = world.path, name = "entries[id=bad]", reason = UNSUPPORTED } })
			helpers.assert_eq(entries.set_active("good"), true)
			helpers.assert_eq(world.decoded().entries[1], bad)
		end)
	end

	case("names a row without an id by its position", function(world)
		world.store({ row("good"), row(""), row("x", { id = 7 }), "text", 5 })
		helpers.assert_eq(ids(world.open()), { "good" })
		helpers.assert_eq({ world.reports[1].name, world.reports[2].name, world.reports[3].name, world.reports[4].name, #world.reports },
			{ "entries[#2]", "entries[#3]", "entries[#4]", "entries[#5]", 4 })
	end)

	case("says that a provider left both catalogues", function(world)
		world.store({ row("old", { provider = "retired_provider" }) })
		helpers.assert_eq(ids(world.open()), {})
		helpers.assert_eq(world.reports[1].reason, "its provider is absent from the published cloud and local catalogues")
	end)

	case("keeps a keyless row while the catalogues are unavailable", function(world)
		world.receipt = { published = false, ids = {} }
		world.store({ row("a", { provider = "retired_provider", token = "" }), row("b", { token = 3 }) })
		helpers.assert_eq(ids(world.open()), { "a" })
		helpers.assert_eq({ #world.reports, world.reports[1].name }, { 1, "entries[id=b]" })
	end)
end)

helpers.describe("api_entries: the stored selection", function()
	case("selects the stored entry", function(world)
		world.store({ row("a"), row("b") }, { active_id = "b" })
		helpers.assert_eq(world.open().active().id, "b")
		helpers.assert_eq(world.reports, {})
	end)

	case("an empty or absent selection selects nothing, silently", function(world)
		world.store({ row("a") })
		helpers.assert_nil(world.open().active())
		world.write('{"version":1,"entries":[]}')
		helpers.assert_nil(world.open().active())
		helpers.assert_eq(world.reports, {})
	end)

	case("reports a selection no entry has and keeps it in the file until a choice", function(world)
		world.store({ row("a"), row("b") }, { active_id = "gone" })
		local entries = world.open()
		helpers.assert_nil(entries.active())
		helpers.assert_eq(world.reports, { { path = world.path, name = "active_id", reason = "no usable entry has this id; no entry is active" } })
		helpers.assert_eq(entries.remove("b"), true)
		helpers.assert_eq(world.decoded().active_id, "gone")
		helpers.assert_eq(entries.set_active("a"), true)
		helpers.assert_eq(world.decoded().active_id, "a")
		helpers.assert_eq(entries.remove("a"), true)
		helpers.assert_eq(world.decoded().active_id, "", "the old selection does not come back")
	end)
end)

helpers.describe("api_entries: a file this build reads but never rewrites", function()
	local function refused(world, reason)
		local entries = world.open()
		helpers.assert_eq({ unchanged(world, entries, function() return select(2, entries.add(CEREBRAS)) end) },
			{ "the API entries file cannot be rewritten", true })
		helpers.assert_eq(world.logged("error", "API entries were not saved: '" .. world.path .. "' " .. reason), 1)
		helpers.assert_nil(entries.capture_source())
		if entries.get("a") then
			helpers.assert_eq(unchanged(world, entries, function() return entries.set_active("a") end), false)
			helpers.assert_eq(world.logged("error", "API entries were not saved: '" .. world.path .. "' " .. reason), 2)
			helpers.assert_eq(unchanged(world, entries, function() return entries.set_model("a", "other") end), false)
		end
		helpers.assert_eq(world.stores, {})
		return entries
	end

	for label, vector in pairs({
		["another version"] = { root = { version = 2 }, reason = "it has version 2, which this build does not write;" },
		["a version of another type"] = { root = { version = "1" }, reason = "it has version 1, which this build does not write;" },
		["a selection of another type"] = { root = { active_id = 3 }, reason = "its selection has a type this build does not write;" },
	}) do
		case("reads " .. label .. " and refuses to write it", function(world)
			world.store({ row("a") }, vector.root)
			helpers.assert_eq(ids(refused(world, vector.reason)), { "a" })
		end)
	end

	for label, text in pairs({ ["named entries"] = '{"first":{"id":"a"}}', ["an empty object"] = "{}" }) do
		case("refuses entries that are not a list: " .. label, function(world)
			world.write('{"version":1,"active_id":"","entries":' .. text .. "}")
			refused(world, "its entries are not a list, as this build writes them;")
		end)
	end

	case("refuses two entries that share an id", function(world)
		world.store({ row("a"), row("a", { label = "second" }) })
		helpers.assert_eq(ids(refused(world, "it contains duplicate API entry identities;")), { "a", "a" })
	end)

	case("refuses a source that cannot be read", function(world)
		local made = os.execute(helpers.program("mkdir") .. " '" .. world.path .. "'")
		helpers.assert_true(made == true or made == 0)
		helpers.assert_eq(ids(world.open()), {})
		local entries = world.open()
		helpers.assert_eq(select(2, entries.add(CEREBRAS)), "the API entries file cannot be rewritten")
		helpers.assert_eq(world.logged("error", "its physical source could not be read completely;"), 1)
		helpers.assert_eq(entries.set_model("a", "m"), false)
	end)
end)

helpers.describe("api_entries: a malformed file", function()
	for label, text in pairs({ ["broken JSON"] = "{broken", ["a root that is text"] = '"text"', ["no entries"] = '{"version":1}' }) do
		case("sets " .. label .. " aside and starts empty", function(world)
			world.write(text)
			local entries = world.open()
			helpers.assert_eq(ids(entries), {})
			helpers.assert_nil(world.read())
			helpers.assert_eq(world.read(world.path .. ".corrupt"), text)
			helpers.assert_eq(world.logged("error", "is malformed — kept at " .. world.path .. ".corrupt, starting empty."), 1)
			local entry = entries.add(CEREBRAS)
			helpers.assert_eq(world.stored_ids(), { entry.id })
		end)
	end

	case("refuses to replace a source it could not set aside", function(world)
		world.write("{broken")
		world.replace("core.fs.engine.corrupt_aside", { preserve = function() return nil, "EACCES" end })
		local entries = world.open()
		helpers.assert_eq(ids(entries), {})
		helpers.assert_eq(select(2, entries.add(CEREBRAS)), "the API entries file cannot be rewritten")
		helpers.assert_eq(world.read(), "{broken")
		helpers.assert_eq(world.logged("error", "its malformed source could not be kept aside;"), 1)
		helpers.assert_eq(world.logged("error", "replacement is refused"), 1)
	end)
end)

helpers.describe("api_entries: what a save writes back", function()
	case("keeps unknown fields, foreign rows and their order", function(world)
		world.write(Json.encode({ version = 1, active_id = "a", future = { nested = 1 }, entries = Json.array({
			row("a", { extra = "kept" }), { id = "foreign", shape = "later" }, row("b") }) }))
		local entries = world.open()
		local added = entries.add(CEREBRAS, false)
		helpers.assert_eq(world.stored_ids(), { "a", "foreign", "b", added.id })
		local image = world.decoded()
		helpers.assert_eq({ image.version, image.active_id, image.future }, { 1, "a", { nested = 1 } })
		helpers.assert_eq(image.entries[1].extra, "kept")
		helpers.assert_eq(image.entries[2], { id = "foreign", shape = "later" })
		helpers.assert_eq(image.entries[1].token, "secret-service:a#1")
		helpers.assert_eq(entries.set_model("a", "changed"), true)
		helpers.assert_eq({ world.decoded().entries[1].model, world.decoded().entries[1].extra }, { "changed", "kept" })
		helpers.assert_eq(entries.remove("a"), true)
		helpers.assert_eq(world.stored_ids(), { "foreign", "b", added.id })
	end)
end)

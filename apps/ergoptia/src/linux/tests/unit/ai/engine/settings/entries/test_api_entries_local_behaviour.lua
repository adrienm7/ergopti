--- tests/unit/ai/engine/settings/entries/test_api_entries_local_behaviour.lua

--- ==============================================================================
--- MODULE: API Entries Local Selection Behaviour
--- DESCRIPTION:
--- Which entry a local server's model or address goes to, the values it keeps,
--- and every request the store refuses without a change.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.api_entries_world")

local case, row, unchanged = World.case, World.row, World.unchanged
local LM = "http://127.0.0.1:1234/v1"
local OWN = "http://127.0.0.1:9999/v1"
local function admit() return true end

--- A keyless local row.
--- @param id string
--- @param fields table|nil
--- @return table row
local function local_row(id, fields)
	local out = row(id, { provider = "lmstudio", token = "", base_url = LM })
	for key, value in pairs(fields or {}) do out[key] = value end
	return out
end

--- Opens a world over rows and gives the call every case makes.
--- @param world table
--- @param rows table
--- @param active string|nil
--- @return table entries
--- @return function upsert (provider, fields, select, entry_id) with a current receipt.
local function open(world, rows, active)
	world.store(rows, { active_id = active or "" })
	local entries = world.open()
	return entries, function(provider, fields, select, entry_id)
		return entries.upsert_local(provider, fields, entries.capture_source(), admit, select, entry_id)
	end
end

helpers.describe("upsert_local: a server without an entry", function()
	case("gets one at its catalogue address, selected with its model", function(world)
		local entries, upsert = open(world, { row("a") }, "a")
		local id = "lmstudio-" .. World.NOW .. "-1"
		local entry = { id = id, provider = "lmstudio", label = "lmstudio/m", token = "", model = "m", base_url = LM }
		helpers.assert_eq(upsert("lmstudio", { model = "m" }), entry)
		helpers.assert_eq(world.stored_ids(), { "a", id })
		helpers.assert_eq({ world.decoded().active_id, entries.active() }, { id, entry })
	end)

	case("takes the address and the key it is given", function(world)
		local _, upsert = open(world, {})
		local entry = upsert("lmstudio", { model = "m", base_url = OWN, token = "key" }, false)
		helpers.assert_eq({ entry.base_url, entry.token }, { OWN, "key" })
		helpers.assert_eq(world.decoded().active_id, "")
	end)

	case("never takes the id of a row it cannot use or of an entry", function(world)
		local prefix = "lmstudio-" .. World.NOW .. "-"
		local _, upsert = open(world, { { id = prefix .. "1" }, row(prefix .. "2"), "text", 5, { label = "no id" } })
		helpers.assert_eq(upsert("lmstudio", { model = "m" }).id, prefix .. "3")
	end)

	case("needs a model", function(world)
		local entries, upsert = open(world, { row("a") }, "a")
		for _, fields in ipairs({ {}, { model = "" }, { base_url = OWN } }) do
			helpers.assert_eq(unchanged(world, entries, function() return select(2, upsert("lmstudio", fields)) end),
				"local API model, address or authentication is not supported")
		end
	end)
end)

helpers.describe("upsert_local: the entry it changes", function()
	case("keeps every value it is not given", function(world)
		local _, upsert = open(world, { row("a"), local_row("l", { token = "key", base_url = OWN }), row("b") }, "a")
		helpers.assert_eq(upsert("lmstudio", { model = "m" }, false),
			{ id = "l", provider = "lmstudio", label = "label-l", token = "key", model = "m", base_url = OWN })
		helpers.assert_eq(upsert("lmstudio", { token = "", base_url = LM }),
			{ id = "l", provider = "lmstudio", label = "label-l", token = "", model = "m", base_url = LM })
		helpers.assert_eq({ world.stored_ids(), world.decoded().active_id }, { { "a", "l", "b" }, "a" })
	end)

	case("fills an empty address from the catalogue", function(world)
		local _, upsert = open(world, { local_row("l", { base_url = "" }) })
		helpers.assert_eq(upsert("lmstudio", { model = "m" }).base_url, LM)
	end)

	case("selects with a model, when asked, or not at all", function(world)
		local _, upsert = open(world, { row("a"), local_row("l") }, "gone")
		local function selected(fields, select)
			upsert("lmstudio", fields, select)
			return world.decoded().active_id
		end
		helpers.assert_eq(selected({ token = "" }), "gone")
		helpers.assert_eq(selected({ model = "m" }, false), "gone")
		helpers.assert_eq(selected({ token = "" }, true), "l")
	end)

	case("ends a selection no entry had once it selects", function(world)
		local entries, upsert = open(world, { local_row("l") }, "gone")
		upsert("lmstudio", { token = "" })
		entries.remove("l")
		helpers.assert_eq(world.decoded().active_id, "gone", "a change that selects nothing keeps it")
		upsert("lmstudio", { model = "m" })
		entries.remove(entries.active().id)
		helpers.assert_eq(world.decoded().active_id, "")
	end)

	case("is the first of the server, or the selected one", function(world)
		local rows = { local_row("first"), local_row("second"), local_row("third") }
		local entries, upsert = open(world, rows, "")
		helpers.assert_eq(upsert("lmstudio", { model = "m" }, false).id, "first")
		entries.set_active("second")
		helpers.assert_eq(upsert("lmstudio", { model = "m" }, false).id, "second")
		helpers.assert_eq(upsert("lmstudio", { model = "m" }, false, "third").id, "third")
	end)

	case("is the server's own before a generic one at its address", function(world)
		local generic = local_row("generic", { provider = "openai_compat" })
		local _, upsert = open(world, { generic, local_row("own") }, "generic")
		helpers.assert_eq(upsert("lmstudio", { model = "m" }, false).id, "own")
	end)

	case("is a generic one at its address when the server has none", function(world)
		local rows = { local_row("elsewhere", { provider = "openai_compat", base_url = OWN }),
			local_row("generic", { provider = "openai_compat" }) }
		local _, upsert = open(world, rows)
		local entry = upsert("lmstudio", { model = "m" })
		helpers.assert_eq({ entry.id, entry.provider, entry.base_url }, { "generic", "openai_compat", LM })
	end)
end)

helpers.describe("upsert_local: a configured endpoint", function()
	local VIEW = "configured:c"
	local function configured(world)
		return open(world, { local_row("other", { provider = "openai_compat", base_url = "http://127.0.0.1:9998/v1" }),
			local_row("c", { provider = "openai_compat", base_url = OWN }) })
	end

	case("changes the entry it names", function(world)
		local _, upsert = configured(world)
		local entry = upsert(VIEW, { model = "m" }, nil, "c")
		helpers.assert_eq({ entry.id, entry.provider, entry.model, entry.base_url }, { "c", "openai_compat", "m", OWN })
		helpers.assert_eq(world.stored_ids(), { "other", "c" })
		helpers.assert_eq(upsert(VIEW, { base_url = "http://localhost:7777/v1" }, false, "c").base_url, "http://localhost:7777/v1")
	end)

	case("tells two entries at one address apart", function(world)
		local rows = {}
		for index, id in ipairs({ "c", "twin" }) do rows[index] = local_row(id, { provider = "openai_compat", base_url = OWN }) end
		local _, upsert = open(world, rows)
		helpers.assert_eq(upsert("configured:twin", { model = "m" }, false, "twin").id, "twin")
		helpers.assert_eq({ world.decoded().entries[1].model, world.decoded().entries[2].model }, { "model-c", "m" })
	end)

	case("refuses another or an absent identity", function(world)
		local entries, upsert = configured(world)
		for _, vector in ipairs({ { VIEW }, { VIEW, "other" }, { "configured:gone", "gone" } }) do
			helpers.assert_eq(unchanged(world, entries, function() return select(2, upsert(vector[1], { model = "m" }, nil, vector[2])) end),
				"configured API identity is not current")
		end
	end)

	case("refuses an address off this machine, even with a key", function(world)
		local entries, upsert = configured(world)
		helpers.assert_eq(unchanged(world, entries, function()
			return select(2, upsert(VIEW, { base_url = "https://example.test/v1", token = "key" }, nil, "c"))
		end), "local API model, address or authentication is not supported")
	end)
end)

helpers.describe("upsert_local: a request it refuses", function()
	local STALE, FIELDS = "local API source is not current", "local API fields are not supported"
	local UNSUPPORTED = "local API model, address or authentication is not supported"

	for label, vector in pairs({
		["an unknown server"] = { "unknown", { model = "m" }, nil, nil, STALE },
		["a cloud provider"] = { "cerebras", { model = "m" }, nil, nil, STALE },
		["a server that is not text"] = { 3, { model = "m" }, nil, nil, STALE },
		["fields that are not a table"] = { "lmstudio", "model", nil, nil, STALE },
		["a selection that is not a boolean"] = { "lmstudio", { model = "m" }, "yes", nil, STALE },
		["an entry id that is not text"] = { "lmstudio", { model = "m" }, nil, 3, STALE },
		["an unknown field"] = { "lmstudio", { model = "m", label = "x" }, nil, nil, FIELDS },
		["a value that is not text"] = { "lmstudio", { model = 3 }, nil, nil, FIELDS },
		["another entry's id"] = { "lmstudio", { model = "m" }, nil, "a", "local API entry identity is not current" },
		["an address without a scheme"] = { "lmstudio", { model = "m", base_url = "127.0.0.1" }, nil, nil, UNSUPPORTED },
	}) do
		case("refuses " .. label, function(world)
			local entries, upsert = open(world, { row("a"), local_row("l") }, "a")
			helpers.assert_eq({ unchanged(world, entries, function() return upsert(vector[1], vector[2], vector[3], vector[4]) end) },
				{ nil, vector[5] })
		end)
	end

	case("refuses to move a generic entry away from the server", function(world)
		local entries, upsert = open(world, { local_row("g", { provider = "openai_compat" }) })
		for _, token in ipairs({ "", "key" }) do
			helpers.assert_eq(unchanged(world, entries, function() return select(2, upsert("lmstudio", { base_url = OWN, token = token })) end),
				UNSUPPORTED)
		end
	end)
end)

helpers.describe("upsert_local: its source and admission", function()
	--- Calls with one receipt and one admission.
	local function attempt(world, entries, source, admission)
		return unchanged(world, entries, function()
			return select(2, entries.upsert_local("lmstudio", { model = "m" }, source, admission))
		end)
	end

	case("refuses a forged receipt and an absent admission", function(world)
		local entries = open(world, { row("a"), local_row("l") }, "a")
		helpers.assert_eq(attempt(world, entries, {}, admit), "local API source is not current")
		helpers.assert_eq(attempt(world, entries, entries.capture_source(), nil), "local API source is not current")
	end)

	case("refuses an admission that raises or answers anything but true", function(world)
		local entries = open(world, { row("a"), local_row("l") }, "a")
		for _, admission in ipairs({ function() error("closed") end, function() return "yes" end }) do
			helpers.assert_eq(attempt(world, entries, entries.capture_source(), admission), "local API mutation is not admitted")
		end
	end)

	case("refuses a source its admission replaced", function(world)
		local entries = open(world, { local_row("l") })
		local _, reason = entries.upsert_local("lmstudio", { model = "m" }, entries.capture_source(), function()
			world.write("foreign")
			return true
		end)
		helpers.assert_eq({ reason, world.read() }, { "local API source changed during admission", "foreign" })
	end)

	for question = 2, 3 do
		for label, rows in pairs({ ["an update"] = { row("a", { token = "" , provider = "jan" }), local_row("l") }, ["a creation"] = { local_row("a", { provider = "jan" }) } }) do
			case("rolls " .. label .. " back when question " .. question .. " is refused", function(world)
				local entries, asked = open(world, rows, "a"), 0
				local function admission() asked = asked + 1; return asked < question or nil end
				helpers.assert_eq(attempt(world, entries, entries.capture_source(), admission), "local API publication was refused")
				helpers.assert_eq(world.logged("error", "local API admission changed after private staging."), question - 2)
				helpers.assert_eq(entries.set_active("a"), true, "the refusal releases the publication")
			end)
		end
	end

	case("rolls back when an admission raises after the staging", function(world)
		local entries, asked = open(world, { local_row("l") }), 0
		helpers.assert_eq(attempt(world, entries, entries.capture_source(), function()
			asked = asked + 1
			if asked > 2 then error("closed") end
			return true
		end), "local API publication was refused")
	end)
end)

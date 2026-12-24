--- _shared/tests/lua/layouts/studio/catalogue_record_edit_contract.lua

--- ==============================================================================
--- MODULE: Catalogue Installed Record Contract
--- DESCRIPTION:
--- The installed-layouts record of _shared/layouts/engine/composer/catalogue.lua:
--- a missing file is empty while a damaged one is an error, one unusable entry
--- is set aside with its reason without losing the others, and every edit
--- returns a new record that keeps what this build does not own (unknown
--- fields, the set-aside entries) and never touches the one it was given.
--- ==============================================================================

local M = {}

local Catalogue = require("layouts.engine.composer.catalogue")
local Json = require("core.text.engine.json")

local SHA = string.rep("c", 64)

local function installed(id, overrides)
	local value = { id = id, sha256 = SHA, version = "1.0" }
	for key, override in pairs(overrides or {}) do value[key] = override end
	return value
end

local function extension(files)
	return { id = "ext", name = "Ext", sha256 = SHA, files = files }
end

local function files()
	local function file(path) return { path = path, file = "ext/" .. path, size = 1, sha256 = SHA } end
	return { file("manifest.toml"), file("a.keylayout") }
end

local function decode(text) return Catalogue.decode_installed(text, Json.decode_lossless) end

local function record_text(layouts, extra)
	local record = { schema_version = 1, layouts = layouts }
	for key, value in pairs(extra or {}) do record[key] = value end
	return Json.encode(record)
end

--- The reason one entry is set aside, nil when it is kept.
local function problem(id, entry)
	local record = assert(Catalogue.decode_installed("x", function()
		return { schema_version = 1, layouts = { [id] = entry } }
	end))
	local set_aside = record.outdated[tostring(id)]
	if set_aside then
		assert(record.layouts[id] == nil, "a set-aside entry is not installed")
		return set_aside.detail, set_aside.entry
	end
	assert(record.layouts[id] == entry, "a usable entry stays installed")
	return nil
end

local function register_decode(helpers)
	helpers.describe("installed record decoding (catalogue-record-edit)", function()
		helpers.it("is empty when the file is missing, fresh each time", function()
			local record, err = Catalogue.decode_installed(nil, error)
			helpers.assert_eq(record, { schema_version = 1, layouts = {} })
			helpers.assert_nil(err)
			local first = Catalogue.empty_installed()
			first.layouts.a = true
			helpers.assert_eq(Catalogue.empty_installed(), { schema_version = 1, layouts = {} })
		end)

		helpers.it("refuses a damaged file instead of showing nothing installed", function()
			local invalid = "the installed-layouts record is not valid JSON"
			local no_layouts = "the installed-layouts record has no layouts table"
			for _, case in ipairs({
				{ "{", invalid }, { "3", invalid }, { "[]", invalid }, { "null", invalid },
				{ '{"layouts":{}}', "the installed-layouts record has schema version nil" },
				{ '{"schema_version":2,"layouts":{}}', "the installed-layouts record has schema version 2" },
				{ '{"schema_version":1}', no_layouts }, { '{"schema_version":1,"layouts":[]}', no_layouts },
				{ '{"schema_version":1,"layouts":null}', no_layouts }, { '{"schema_version":1,"layouts":"x"}', no_layouts },
			}) do
				local record, err = decode(case[1])
				helpers.assert_nil(record)
				helpers.assert_eq(err, case[2])
			end
			local record, err = Catalogue.decode_installed("x", function() error("boom") end)
			helpers.assert_nil(record)
			helpers.assert_eq(err, invalid)
		end)

		helpers.it("sets aside an entry it cannot use and says why", function()
			local object = "the entry is not an object"
			local no_verify = "it has no verified sha256 and version"
			for _, case in ipairs({
				{ "Bad", installed("Bad"), "'Bad' is not a layout id" },
				{ 7, installed("a"), "'7' is not a layout id" },
				{ "a", "text", object }, { "a", Json.array({}), object }, { "a", Json.decode_lossless("null"), object },
				{ "a", installed("b"), "its id field does not name this entry" },
				{ "a", installed("a", { sha256 = 1 }), no_verify },
				{ "a", installed("a", { version = 1 }), no_verify },
				{ "a", installed("a", { extension = "x" }), "its extension is not an object" },
				{ "a", installed("a", { extension = Json.array({}) }), "its extension is not an object" },
				{ "a", installed("a", { extension = Json.decode_lossless("null") }), "its extension is not an object" },
			}) do
				local detail, raw = problem(case[1], case[2])
				helpers.assert_eq(detail, case[3])
				helpers.assert_eq(raw, case[2])
			end
		end)

	end)
end

local function register_entries(helpers)
	helpers.describe("installed record entries (catalogue-record-edit)", function()
		helpers.it("requires extension files to be a complete array of objects", function()
			local objects = "its extension files are not an array of objects"
			local complete = "its extension files are not a complete array"
			local function with(list) return installed("a", { extension = extension(list) }) end
			local good = files()
			for _, case in ipairs({
				{ { good[1], good[2], x = good[1] }, objects },
				{ { [0] = good[1], good[1], good[2] }, objects },
				{ { good[1], good[2], [1.5] = good[1] }, objects },
				{ { good[1], "a.keylayout" }, objects },
				{ { good[1], Json.array({}) }, objects },
				{ { good[1], Json.decode_lossless("null") }, objects },
				{ { good[1], good[2], nil, good[1] }, complete },
				{ { good[1] }, "its extension is unusable: layout extension is missing its manifest or keylayout" },
				{ "none", "its extension is unusable: invalid layout extension inventory" },
			}) do
				helpers.assert_eq(problem("a", with(case[1])), case[2])
			end
			helpers.assert_nil(problem("a", with(good)))
		end)

		helpers.it("lets a record nobody holds any longer be collected", function()
			-- What a decode remembers about a record must not keep it alive: the
			-- layout manager decodes one at every refresh of a long session.
			local probe = setmetatable({}, { __mode = "v" })
			probe[1] = assert(decode(record_text({ a = installed("a") })))
			probe[2] = Catalogue.with_installed(probe[1], installed("b"))
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(probe[1])
			helpers.assert_nil(probe[2])
		end)

		helpers.it("keeps the other layouts when one entry is unusable", function()
			local record, err = decode(record_text({ a = installed("a"), b = installed("c") }))
			helpers.assert_nil(err)
			helpers.assert_eq(record.layouts, { a = installed("a") })
			helpers.assert_eq(record.outdated,
				{ b = { entry = installed("c"), detail = "its id field does not name this entry" } })
		end)
	end)
end

--- A decoded record with one usable, one obsolete entry and foreign root data.
local function sample()
	return assert(decode('{"schema_version":1,"note":{"list":[],"gone":null},"layouts":{'
		.. '"a":{"id":"a","sha256":"' .. SHA .. '","version":"1.0","homepage":"old","custom":{"n":[1]}},'
		.. '"old":{"id":"zzz","legacy":[]}}}'))
end

local function register_edit(helpers)
	helpers.describe("installed record edits (catalogue-record-edit)", function()
		helpers.it("adds a verified entry, keeping unknown data and set-aside entries", function()
			local record = sample()
			local entry = { id = "b", version = "2.0", sha256 = SHA }
			local copy = Catalogue.with_installed(record, entry)
			helpers.assert_eq(copy.schema_version, 1)
			helpers.assert_eq(copy.layouts.b, entry)
			helpers.assert_true(copy.layouts.b ~= entry, "the written entry is detached")
			helpers.assert_eq(copy.layouts.a, record.layouts.a)
			helpers.assert_eq(copy.layouts.old, { id = "zzz", legacy = Json.array({}) })
			helpers.assert_true(Json.is_array(copy.layouts.old.legacy), "an empty array stays an array")
			helpers.assert_true(Json.is_array(copy.note.list))
			helpers.assert_true(Json.is_null(copy.note.gone), "an explicit null stays null")
			helpers.assert_nil(record.layouts.b, "the given record is not edited")
		end)

		helpers.it("replaces an entry: owned fields come from the new one, unknown ones stay", function()
			local record = sample()
			local copy = Catalogue.with_installed(record, { id = "a", version = "2.0", sha256 = SHA })
			helpers.assert_eq(copy.layouts.a, { id = "a", version = "2.0", sha256 = SHA, custom = { n = { 1 } } })
			copy.layouts.a.custom.n[1] = 9
			helpers.assert_eq(record.layouts.a.custom.n[1], 1, "nothing is shared with the given record")
			local provided = Catalogue.with_installed(record, { id = "a", version = "2.0", sha256 = SHA, custom = "new" })
			helpers.assert_eq(provided.layouts.a.custom, "new")
		end)

		helpers.it("replaces a set-aside entry once and for all on a same-id install", function()
			local entry = { id = "old", version = "3.0", sha256 = SHA }
			local copy = Catalogue.with_installed(sample(), entry)
			helpers.assert_eq(copy.layouts.old, entry, "no legacy field is carried into the verified entry")
			local again = Catalogue.with_installed(copy, { id = "b", version = "1.0", sha256 = SHA })
			helpers.assert_eq(again.layouts.old, entry)
		end)

		helpers.it("never revives a published field the new entry dropped", function()
			local old = installed("a", { custom = "kept" })
			for _, key in ipairs({ "name", "family", "keyboard_name", "version", "file", "sha256", "size", "licence",
				"homepage", "author", "languages", "variants", "platforms", "keycode_convention", "source_url",
				"extension", "source_sha256", "licence_file", "xkb", "distribution" }) do
				old[key] = "stale"
			end
			local copy = Catalogue.with_installed({ schema_version = 1, layouts = { a = old } }, { id = "a" })
			helpers.assert_eq(copy.layouts.a, { id = "a", custom = "kept" })
		end)

	end)
end

local function register_kept(helpers)
	helpers.describe("installed record kept data (catalogue-record-edit)", function()
		helpers.it("keeps a foreign root member named like the set-aside registry", function()
			local record = assert(decode('{"schema_version":1,"outdated":"mine","layouts":{}}'))
			local copy = Catalogue.with_installed(record, installed("b"))
			helpers.assert_eq(copy.outdated, "mine")
			helpers.assert_eq(Catalogue.without_installed(copy, "b").outdated, "mine")
		end)

		helpers.it("removes one entry only, never the set-aside ones", function()
			local record = Catalogue.with_installed(sample(), { id = "b", version = "2.0", sha256 = SHA })
			local copy = Catalogue.without_installed(record, "a")
			helpers.assert_nil(copy.layouts.a)
			helpers.assert_eq(copy.layouts.b, record.layouts.b)
			helpers.assert_eq(copy.layouts.old, { id = "zzz", legacy = {} })
			helpers.assert_eq(Catalogue.without_installed(sample(), "old").layouts.old, { id = "zzz", legacy = {} },
				"an entry the user was told to fix is not deleted")
			helpers.assert_eq(record.layouts.a.id, "a", "the given record is not edited")
		end)
	end)
end

local function register_built(helpers)
	helpers.describe("installed record built by the program (catalogue-record-edit)", function()
		local function built()
			return { schema_version = 0, layouts = { a = installed("a"), old = installed("old") }, note = { "n" },
				outdated = { old = { entry = { id = "zzz" }, detail = "d" } } }
		end

		helpers.it("keeps its root data and its set-aside entries, not its registry of them", function()
			local record = built()
			for _, copy in ipairs({ Catalogue.without_installed(record, "a"), Catalogue.with_installed(record, installed("b")) }) do
				helpers.assert_eq(copy.schema_version, 1)
				helpers.assert_eq(copy.note, { "n" })
				helpers.assert_nil(copy.outdated, "the file never carries the set-aside registry")
				helpers.assert_eq(copy.layouts.old, { id = "zzz" })
				helpers.assert_true(copy.note ~= record.note)
			end
			local removed = Catalogue.without_installed(record, "a")
			helpers.assert_nil(removed.layouts.a)
			local replaced = Catalogue.with_installed(record, installed("old", { version = "9" }))
			helpers.assert_eq(replaced.layouts.old, installed("old", { version = "9" }))
			helpers.assert_eq(Catalogue.without_installed({ schema_version = 1, layouts = {} }, "a"),
				{ schema_version = 1, layouts = {} })
		end)

		helpers.it("lists the installed entries sorted by id", function()
			local record = { layouts = { b = installed("b"), c = installed("c"), a = installed("a") } }
			helpers.assert_eq(Catalogue.installed_list(record), { installed("a"), installed("b"), installed("c") })
			helpers.assert_eq(Catalogue.installed_list(Catalogue.empty_installed()), {})
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
function M.register(helpers)
	register_decode(helpers)
	register_entries(helpers)
	register_edit(helpers)
	register_kept(helpers)
	register_built(helpers)
end

return M

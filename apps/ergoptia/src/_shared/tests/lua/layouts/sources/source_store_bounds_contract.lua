--- _shared/tests/lua/layouts/sources/source_store_bounds_contract.lua

--- ==============================================================================
--- MODULE: Layout Source Store Bounds Contract
--- DESCRIPTION:
--- What the layout editor may hand to the disk and what it may open: the shared
--- defaults the store accepts, the UTF-8 it admits, the names, types and sizes
--- of a saved file, a picked file, a download and a compiled form. Each bound
--- is checked on both of its sides.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.layouts.sources.source_store_fixture")

--- Checks that a call refuses with a detail holding a text.
local function assert_refused(helpers, value, detail, expected, label)
	helpers.assert_true(not value, label .. " is refused")
	helpers.assert_contains(detail, expected, label)
end

--- The shared defaults the store reads.
local function settings_cases(helpers, Store)
	helpers.it("reads every setting of a valid source table", function()
		local settings, err = Store.settings({ source = Fixture.source() })
		helpers.assert_eq(err, nil)
		helpers.assert_eq(settings, {
			folder = "sources", last_file = "last", nav_file = "nav.toml",
			compiled_suffix = ".compiled.json", compiled_format = "compiled-x", compiled_version = 3,
			max_file_bytes = 13, max_name_length = 12, max_export_suffix = 3,
			export_extensions = { zip = true, klc = true },
			pick_extension_list = { "toml", "keylayout", "kbe", "xkb_symbols" },
			pick_extensions = { toml = true, keylayout = true, kbe = true, xkb_symbols = true },
			failures = { invalid = "bad_file", write = "not_written", saved = "not_read" },
		})
		for _, value in ipairs({ "text", 5, {}, { source = 4 } }) do
			local refused, detail = Store.settings(value)
			assert_refused(helpers, refused, detail, "no source table", type(value))
		end
	end)

	helpers.it("names the field of the defaults it cannot use", function()
		for _, case in ipairs({
			{ "folder is not a plain name", { "../up", "", 5, false } },
			{ "last_file is not a plain name", { "a/b", 5 } }, { "nav_file is not a plain name", { "nav file", 5 } },
			{ "compiled_suffix is not", { "compiled.json", ".json.x", ".Up.json", 5 } },
			{ "compiled_format is not", { "Compiled", "-x", "a b", 5 } },
			{ "max_file_bytes is not a positive integer", { 0, -1, 1.5, "13" } },
			{ "max_name_length is not a positive integer", { 0, "12" } },
			{ "max_export_suffix is not a positive integer", { 0, 2.5 } },
			{ "compiled_version is not a positive integer", { 0, "3" } },
			{ "export_extensions is not a list", { "zip", {} } },
			{ "export_extensions holds a value", { { "zip", "ZIP" }, { 5 }, { "" }, { "a_b" } } },
			{ "pick_extensions is not a list", { "toml", {} } },
			{ "pick_extensions holds a value", { { "toml", "TOML" }, { 5 }, { "" }, { "a.b" } } },
		}) do
			for _, value in ipairs(case[2]) do
				local settings, detail = Store.settings({ source = Fixture.source({ [case[1]:match("^%S+")] = value }) })
				assert_refused(helpers, settings, detail, "the source " .. case[1], case[1] .. " " .. tostring(value))
			end
		end
	end)

	helpers.it("accepts a bound of one and requires every failure code", function()
		local ones = { max_file_bytes = 1, max_name_length = 1, max_export_suffix = 1, compiled_version = 1 }
		helpers.assert_eq(Fixture.settings(Store, ones).max_file_bytes, 1)
		for code, failures in pairs({
			invalid = { false, { write = "w" }, { invalid = "Bad code", write = "w" }, { invalid = 5, write = "w" } },
			write = { { invalid = "i" }, { invalid = "i", write = "" }, { invalid = "i", write = 5 } },
			saved = { { invalid = "i", write = "w" }, { invalid = "i", write = "w", saved = "Bad code" } },
		}) do
			for _, value in ipairs(failures) do
				local settings, detail = Store.settings({ source = Fixture.source({ failures = value }) })
				assert_refused(helpers, settings, detail, "no " .. code .. " code", code)
			end
		end
	end)
end

--- The UTF-8 the store admits.
local function utf8_cases(helpers, Store)
	-- The first and last sequence of every range of lead bytes (Unicode, table 3-7).
	local VALID = { "\0", "\127", "\194\128", "\223\191", "\224\160\128", "\224\191\191", "\225\128\128", "\236\191\191",
		"\237\128\128", "\237\159\191", "\238\128\128", "\239\191\191", "\240\144\128\128", "\240\191\191\191",
		"\241\128\128\128", "\243\191\191\191", "\244\128\128\128", "\244\143\191\191" }
	local INVALID = {
		"\128", "\191", "\192\128", "\193\191", "\245\128\128\128", "\255",
		"\194", "\194\127", "\194\192", "\223\192", "\224\160", "\225\128", "\241\128\128",
		"\224\159\191", "\224\160\127", "\224\160\192", "\225\127\128", "\239\192\128", "\237\160\128", "\237\127\128",
		"\240\143\191\191", "\240\144\128\192", "\240\144\127\128", "\241\127\128\128", "\243\192\128\128",
		"\244\144\128\128", "\244\127\128\128", "\244\128\192\128",
	}

	helpers.it("admits the ends of every UTF-8 range, alone and in a row", function()
		helpers.assert_eq(Store.is_utf8(""), true)
		for index, text in ipairs(VALID) do
			helpers.assert_eq(Store.is_utf8(text), true, "valid sequence " .. index)
			helpers.assert_eq(Store.is_utf8(text .. "\128"), false, "a stray byte after sequence " .. index)
		end
		helpers.assert_eq(Store.is_utf8(table.concat(VALID, "a")), true)
	end)

	helpers.it("refuses overlong forms, surrogates, cut sequences and values past the last", function()
		for index, text in ipairs(INVALID) do
			helpers.assert_eq(Store.is_utf8(text), false, "invalid sequence " .. index)
			helpers.assert_eq(Store.is_utf8("é" .. text), false, "invalid sequence " .. index .. " after a valid one")
		end
	end)
end

--- A file the page saves and one the user picks.
local function file_cases(helpers, Store)
	local settings = Fixture.settings(Store)

	helpers.it("accepts a plain lowercase name of a saved type, up to its bounds", function()
		for _, name in ipairs({ "a.toml", "a_1.toml", "ab.keylayout", "abcdefg.toml" }) do
			helpers.assert_eq({ Store.check(settings, { filename = name, text = "x" }) }, { true }, name)
		end
		helpers.assert_eq({ Store.check(settings, { filename = "a.toml", text = "1234567890123" }) }, { true })
	end)

	helpers.it("says why a file is not saved", function()
		for _, name in ipairs({ "abcdefgh.toml", "A.toml", "1.toml", "a-b.toml", "a.b.toml", "a/b.toml", "toml", "", 5, false }) do
			local ok, detail = Store.check(settings, { filename = name or nil, text = "x" })
			assert_refused(helpers, ok, detail, "not a plain lowercase name", tostring(name))
		end
		for _, case in ipairs({ { "a.sh", "x", "file type" }, { "a.toml", "", "empty" }, { "a.toml", nil, "empty" },
			{ "a.toml", 5, "empty" }, { "a.toml", "12345678901234", "larger" }, { "a.toml", "\233", "UTF-8" } }) do
			local ok, detail = Store.check(settings, { filename = case[1], text = case[2] })
			assert_refused(helpers, ok, detail, case[3], case[3])
		end
		local ok, detail = Store.check(settings, "a.toml")
		assert_refused(helpers, ok, detail, "not a table", "a request that is not a table")
	end)

	helpers.it("opens a picked file as text, or as bytes when only another tool reads it", function()
		local files = { ["/u/My File.TOML"] = "1234567890123", ["/u/a.kbe"] = "\255\255", ["/u/b.kbe"] = "b" }
		local read = function(path) return files[path] end
		helpers.assert_eq(Store.read_picked(settings, "/u/My File.TOML", read),
			{ filename = "My File.TOML", text = "1234567890123" })
		helpers.assert_eq(Store.read_picked(settings, "/u/a.kbe", read), { filename = "a.kbe", data = "//8=" })
		helpers.assert_eq(Store.read_picked(settings, "/u/b.kbe", read), { filename = "b.kbe", text = "b" })
	end)

	helpers.it("says why a picked file is not opened", function()
		local files = { ["/u/a.sh"] = "x", ["/u/toml"] = "x", ["/u/big.toml"] = "12345678901234", ["/u/l.TOML"] = "\233",
			["/u/l.keylayout"] = "\233" }
		for _, case in ipairs({ { "/u/a.sh", "file type" }, { "/u/toml", "file type" }, { nil, "file type" },
			{ "/u/none.toml", "unreadable" }, { "/u/big.toml", "larger" }, { "/u/l.TOML", "UTF-8" },
			{ "/u/l.keylayout", "UTF-8" } }) do
			local picked = Store.read_picked(settings, case[1], function(path) return files[path] end)
			helpers.assert_eq({ picked.code, picked.text, picked.data }, { "bad_file" }, tostring(case[1]))
			helpers.assert_contains(picked.detail, case[2])
		end
	end)
end

--- A download of the page and the name it gets.
local function download_cases(helpers, Store)
	local settings = Fixture.settings(Store)

	helpers.it("decodes a download of an allowed type, up to its bounds", function()
		helpers.assert_eq({ Store.check_export(settings, { filename = "KBD-1_a.klc", data = "//4=" }) }, { "\255\254" })
		helpers.assert_eq({ Store.check_export(settings, { filename = "abcdefgh.zip", data = "MTIzNDU2Nzg5MDEyMw==" }) },
			{ "1234567890123" })
	end)

	helpers.it("says why a download is not written", function()
		local good = "UEs="
		for _, name in ipairs({ "abcdefghi.zip", ".a.zip", "a..zip", "a/b.zip", "a b.zip", "a.ZIP", "zip", 5, false }) do
			local bytes, detail = Store.check_export(settings, { filename = name or nil, data = good })
			assert_refused(helpers, bytes, detail, "not a plain file name", tostring(name))
		end
		for _, case in ipairs({ { "a.exe", good, "type" }, { "a.zip", "", "empty or larger" }, { "a.zip", nil, "empty or larger" },
			{ "a.zip", 5, "empty or larger" }, { "a.zip", "UEs", "not base64" },
			-- Twenty characters can hold the thirteen bytes, so they are decoded;
			-- twenty-four cannot, so they are refused unread.
			{ "a.zip", ("!"):rep(20), "not base64" }, { "a.zip", ("!"):rep(21), "empty or larger" },
			{ "a.zip", "MTIzNDU2Nzg5MDEyMzQ=", "larger than its bound" } }) do
			local bytes, detail = Store.check_export(settings, { filename = case[1], data = case[2] })
			assert_refused(helpers, bytes, detail, case[3], tostring(case[2]))
		end
		local bytes, detail = Store.check_export(settings, "a.zip")
		assert_refused(helpers, bytes, detail, "not a table", "a request that is not a table")
	end)

	helpers.it("numbers a download from two up to the last suffix", function()
		local taken = {}
		local function free() return Store.free_export_path("/d/", "a.b.zip", function(path) return taken[path] end, 3) end
		for _, path in ipairs({ "/d/a.b.zip", "/d/a.b (2).zip", "/d/a.b (3).zip" }) do
			helpers.assert_eq(free(), path)
			taken[path] = true
		end
		helpers.assert_eq(free(), nil, "a fourth name is not tried")
	end)
end

--- A saved source and what the page compiled from it.
local function compiled_cases(helpers, Store)
	local settings = Fixture.settings(Store)

	helpers.it("tells a source from the navigation export and the other files", function()
		local kinds = {}
		for _, name in ipairs({ "mine.toml", "nav.toml", "mine.keylayout", "mine.toml.bak" }) do
			kinds[#kinds + 1] = Store.is_source(settings, name)
		end
		helpers.assert_eq(kinds, { true, false, false, false })
		helpers.assert_eq({ Store.compiled_name(settings, "mine.toml") }, { "mine.compiled.json" })
	end)

	helpers.it("accepts a compiled layout with or without its emulation, or a bare refusal", function()
		for _, compiled in ipairs({ { keylayout = "1234567890123" }, { keylayout = "<k/>", emulation = "1234567890123" },
			{ refused = true } }) do
			helpers.assert_eq({ Store.check_compiled(settings, compiled) }, { true })
		end
	end)

	helpers.it("says why a compiled form is refused", function()
		local no_keylayout = "the compiled keylayout is not UTF-8 text within its bound"
		local no_emulation = "the compiled emulation is not UTF-8 text within its bound"
		for _, case in ipairs({
			{ "x", "not a table" }, { {}, no_keylayout }, { { keylayout = 5 }, no_keylayout },
			{ { keylayout = "" }, no_keylayout }, { { keylayout = "12345678901234" }, no_keylayout },
			{ { keylayout = "\233" }, no_keylayout }, { { emulation = "{}" }, no_keylayout },
			{ { keylayout = "k", emulation = "" }, no_emulation }, { { keylayout = "k", emulation = 5 }, no_emulation },
			{ { keylayout = "k", emulation = "12345678901234" }, no_emulation },
			{ { keylayout = "k", emulation = "\233" }, no_emulation },
			{ { refused = false }, "refused = true alone" }, { { refused = "yes" }, "refused = true alone" },
			{ { refused = true, keylayout = "k" }, "refused = true alone" },
			{ { refused = true, emulation = "{}" }, "refused = true alone" },
		}) do
			local ok, detail = Store.check_compiled(settings, case[1])
			helpers.assert_eq(ok, false, case[2])
			helpers.assert_contains(detail, case[2])
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Store = require("layouts.engine.composer.source_store")
	helpers.describe("layout source store bounds (shared contract)", function()
		settings_cases(helpers, Store)
		utf8_cases(helpers, Store)
		file_cases(helpers, Store)
		download_cases(helpers, Store)
		compiled_cases(helpers, Store)
	end)
end

return M

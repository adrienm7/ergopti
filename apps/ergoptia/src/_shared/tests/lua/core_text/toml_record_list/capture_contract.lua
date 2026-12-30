--- _shared/tests/lua/core_text/toml_record_list/capture_contract.lua

--- ==============================================================================
--- MODULE: Saved Model Record List Capture Contract
--- DESCRIPTION:
--- Pins where the list and each of its records stand in every physical spelling,
--- byte for byte, and the refusal of a source whose list has no sure place.
--- ==============================================================================

local M = {}
local Builders = require("tests.lua.core_text.toml_record_list.builders")
local Records = require("core.text.engine.toml_codec.record_list")
local block, cell, rows_of, renamed, edit = Builders.block, Builders.cell, Builders.rows_of, Builders.renamed, Builders.edit
local HEADER = Builders.HEADER

local BOM = string.char(0xEF, 0xBB, 0xBF)

--- Registers what holds no list, another value, or an unaddressable list.
--- @param helpers table Existing registered test helper.
local function register_refusals(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses, captures = Builders.refuses(helpers), Builders.captures(helpers)

	it("answers nothing when the file holds no list", function()
		for _, source in ipairs({ "", "llm = 1\n", "[llm]\nmodels = 1\n", "[llm.models]\nother = []\n",
			"[[llm.models.other]]\nbackend = 'a'\nname = 'A'\n" }) do
			eq(Records.capture(source), nil, "no list in " .. source)
		end
	end)

	it("reports a value of another kind as obsolete with that value", function()
		for source, rows in pairs({ ["llm.models.user_models = {}\n"] = {}, ["llm.models.user_models = 3\n"] = 3,
			["llm.models.user_models = false\n"] = false, ["[llm.models.user_models]\nold = 'x'\n"] = { old = "x" } }) do
			eq(Records.capture(source), { obsolete = true, rows = rows }, "obsolete value of " .. source)
		end
	end)

	it("refuses a source it cannot read or address", function()
		refuses("saved model source is not valid TOML", "an unclosed array", Records.capture, "a = [\n")
		-- The inline-table reader works on one line, a multiline string beside
		-- the list pushes the parent over several.
		refuses("saved model inline parent has no canonical source span", "a parent spread over two lines", Records.capture,
			'llm = { note = """a\nb""", models = { user_models = [' .. cell("a") .. "] } }\n")
	end)

	it("passes over a line without a value that the decoder ignores", function()
		local tokens = { backend = "'a'", name = "'A'" }
		local before = "stray\n[zone]\nstray\n[llm.models]\nuser_models = "
		captures(before .. "[" .. cell("a") .. "]\nstray\n", { kind = "array", before = before, list = "[" .. cell("a") .. "]",
			trailing = "", elements = { { before = before .. "[", raw = cell("a"), valid = true, fields = tokens } } })
		-- A bracket on such a line opens nothing: it refused every later change of the file.
		for _, stray in ipairs({ "{\n", "foo [\n" }) do
			captures(stray .. block("a"), { kind = "aot", before = stray, list = block("a"),
				elements = { { before = stray, raw = block("a"), valid = true, fields = tokens } } })
		end
		captures("stray\n" .. block("a", "stray\n"), { kind = "aot", before = "stray\n", list = block("a", "stray\n"),
			elements = { { before = "stray\n", raw = block("a", "stray\n"), valid = true, fields = tokens } } })
	end)

	it("passes over a line without a value under the headers that lead to the list", function()
		for _, before in ipairs({ "[llm.models]\nstray\nuser_models = ", "[llm]\nstray\n[llm.models]\nuser_models = ",
			"[llm]\nstray\nmodels.user_models = " }) do
			local source = before .. "[" .. cell("a") .. "]\n"
			captures(source, { kind = "array", before = before, list = "[" .. cell("a") .. "]", trailing = "", elements = {
				{ before = before .. "[", raw = cell("a"), valid = true, fields = { backend = "'a'", name = "'A'" } } } })
			eq(edit(source, renamed(rows_of(source), 1, "Z"), "reclist-stray"), (source:gsub("'A'", '"Z"')),
				"the list stays editable and the line stays")
		end
	end)

	it("(toml-unreadable-header) ends the list at a header no path can be read from", function()
		-- The decoder trims a vertical tab in a header, the line scanner reads no path from it.
		for _, header in ipairs({ "[q\v]\nk = 1\n", "[[q\v]]\nk = 1\n" }) do
			local source = header .. block("a") .. header:gsub("q", "r")
			captures(source, { kind = "aot", before = header, list = block("a"), elements = {
				{ before = header, raw = block("a"), valid = true, fields = { backend = "'a'", name = "'A'" } } } })
			eq(edit(source, renamed(rows_of(source), 1, "Z"), "reclist-header"), (source:gsub("'A'", '"Z"')), "the list stays editable")
		end
	end)

	it("refuses a list the decoder and the line scanner place differently", function()
		-- The bytes the scanner finds would then not be the bytes that were decoded:
		-- writing there would damage the file.
		local header, address = "[llm.models]\n", "saved model list cannot be physically addressed"
		local whole, span = header .. "user_models = [" .. cell("a") .. "]\n", "saved model owned string span is missing"
		for index, case in ipairs({
			{ HEADER .. HEADER, HEADER, "saved model array record census differs from the canonical decoder" },
			{ header .. "x = 1\n", header .. "user_models = []\n", address },
			{ header .. "user_models = [1, 2]\n", whole, address },
			{ header .. "user_models = [{ backend = 'a' }]\n", whole, span },
			{ header .. "user_models = [{ name = 'A' }]\n", whole, span },
			{ header .. "user_models = 3\n", header .. "user_models = [1]\n", "saved model array has no canonical source spans" },
			{ "llm = {}\n", header .. "user_models = [1]\n", "saved model inline parent cannot address the list" },
		}) do
			Builders.misread(case[1], case[2], function() refuses(case[3], "case " .. index, Records.capture, case[1]) end)
		end
	end)
end

--- Registers the refusal of a value only the line scanner finds open.
--- @param helpers table Existing registered test helper.
local function register_open_value(helpers)
	helpers.it("refuses a list whose text the line scanner never sees closed", function()
		local open = HEADER .. "x = {\n"
		Builders.misread(open, HEADER, function()
			Builders.refuses(helpers)("unterminated TOML assignment", "an open value", Records.capture, open)
		end)
	end)
end

--- Registers the bounds of array-of-tables records.
--- @param helpers table Existing registered test helper.
local function register_tables(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local captures = Builders.captures(helpers)

	it("returns the source, the decoded rows and their kind evidence", function()
		local source = "[llm.models]\nuser_models = [" .. cell("a") .. ", 3]\n"
		local capture = Records.capture(source)
		eq(capture.source, source)
		eq(capture.rows, { { backend = "a", name = "A" }, 3 })
		eq(capture.shapes.arrays[capture.rows], true, "evidence names the returned rows")
	end)

	it("bounds array-of-tables records after a BOM with CRLF line ends", function()
		local first = "[[llm.models.user_models]]\r\nbackend = 'a' # note\r\nname = \"A\"\r\nx.name = 'dotted'\r\n"
			.. "[llm.models.user_models.sub]\r\nbackend = 'child'\r\n\r\n"
		local second = "[[ 'llm'.models.\"user_models\" ]]\r\n\"name\" = ''\r\nbackend = 4\r\n"
		local third = "[[llm.models.user_models]]\r\nname = \"\"\"\r\nC\"\"\"\r\nbackend = 'c'"
		captures(BOM .. first .. second .. "[llm.models.user_models2]\r\nname = 'foreign'\r\n" .. third, {
			kind = "aot", before = BOM,
			list = first .. second .. "[llm.models.user_models2]\r\nname = 'foreign'\r\n" .. third,
			elements = {
				{ before = BOM, raw = first, valid = true, fields = { backend = "'a'", name = '"A"' } },
				{ before = BOM .. first, raw = second, valid = false, fields = { name = "''" } },
				{ before = BOM .. first .. second .. "[llm.models.user_models2]\r\nname = 'foreign'\r\n", raw = third,
					valid = true, fields = { name = '"""\r\nC"""', backend = "'c'" } },
			},
		})
	end)

	it("ends the last record at the first header that is not its child", function()
		for _, foreign in ipairs({ "[llm]\nx = 1\n", "[[llm.models.zone]]\nx = 1\n", "[zone]\nx = 1\n[later]\ny = 2\n" }) do
			local source = "a = 1\n" .. block("a") .. foreign
			captures(source, { kind = "aot", before = "a = 1\n", list = block("a"), elements = {
				{ before = "a = 1\n", raw = block("a"), valid = true, fields = { backend = "'a'", name = "'A'" } } } })
		end
	end)

	it("does not count a BOM before a first line that is not the record", function()
		local source = BOM .. "# note\n" .. block("a")
		captures(source, { kind = "aot", before = BOM .. "# note\n", list = block("a"), elements = {
			{ before = BOM .. "# note\n", raw = block("a"), valid = true, fields = { backend = "'a'", name = "'A'" } } } })
	end)
end

--- Registers the bounds of plain array elements.
--- @param helpers table Existing registered test helper.
local function register_arrays(helpers)
	local it = helpers.it
	local captures = Builders.captures(helpers)

	it("addresses a plain array through headers, dotted keys and inline parents", function()
		local tokens = { backend = "'a'", name = "'A'" }
		for _, case in ipairs({
			{ "z = [9]\n[llm.models]\nother = [1]\nuser_models = ", " # keep\n" },
			{ BOM .. "[llm]\r\nmodels.other = [1]\r\n'models' . \"user_models\"=", "\r\n[llm.other]\r\nuser_models = [7]\r\n" },
			{ "llm.models.user_models =\t", "" },
			{ "[llm]\nmodels = { other = [1], user_models = ", ", after = [2] } # keep\r\n" },
			{ "llm = { user_models = [1], models.other = [1], models.user_models = ", " }\n" },
			{ "  llm = { a = 1, models = { user_models2 = [1], user_models = ", " }, b = [3] }" },
		}) do
			local before, after = case[1], case[2]
			captures(before .. "[" .. cell("a") .. " , 3 ]" .. after, { kind = "array", before = before,
				list = "[" .. cell("a") .. " , 3 ]", trailing = "", elements = {
					{ before = before .. "[", raw = cell("a") .. " ", valid = true, fields = tokens },
					{ before = before .. "[" .. cell("a") .. " ,", raw = " 3 ", valid = false, fields = {} },
				} })
		end
	end)

	it("keeps the comments of a multi-line array with the element they precede", function()
		local before, first = "[llm.models]\r\nuser_models = ", "\r\n\t# one ]\r\n\t{ name = '''A''', backend = \"a\" }"
		local second, trailing = " # after one\r\n\t{ backend = 'b', name = 5 }", " # after two\r\n"
		captures(before .. "[" .. first .. "," .. second .. "," .. trailing .. "]\r\n", { kind = "array", before = before,
			list = "[" .. first .. "," .. second .. "," .. trailing .. "]", trailing = trailing, elements = {
				{ before = before .. "[", raw = first, valid = true, fields = { name = "'''A'''", backend = '"a"' } },
				{ before = before .. "[" .. first .. ",", raw = second, valid = false, fields = { backend = "'b'" } },
			} })
	end)

	it("captures an empty array with its inner bytes", function()
		captures("[llm.models]\nuser_models = [ # none\n]\n", { kind = "array", before = "[llm.models]\nuser_models = ",
			list = "[ # none\n]", trailing = " # none\n", elements = {} })
	end)
end

--- Registers the cases of this file against one runner's helpers.
--- @param helpers table Existing registered test helper.
function M.register(helpers)
	helpers.describe("saved model record list capture", function()
		register_refusals(helpers)
		register_open_value(helpers)
		register_tables(helpers)
		register_arrays(helpers)
	end)
end

return M

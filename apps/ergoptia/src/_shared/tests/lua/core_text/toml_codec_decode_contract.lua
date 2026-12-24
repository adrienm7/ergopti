--- _shared/tests/lua/core_text/toml_codec_decode_contract.lua

--- ==============================================================================
--- MODULE: TOML Codec Decoder Contract
--- DESCRIPTION:
--- What each TOML source means to the shared codec, which sources it refuses
--- whole, and what its optional receipt records about arrays and bare tokens.
---
--- FEATURES & RATIONALE:
--- 1. Refusals are as exact as values: a source that decodes to something else
---    is rewritten by the next save.
--- ==============================================================================

local M = {}

local BOM = string.char(0xEF, 0xBB, 0xBF)
-- The memo keeps four texts; a copy costs far less than an eighth of a decode.
local MEMO_TEXTS = 4
local REPEAT_SHARE_MAX = 1 / 8
local FILLER_LINES = 300

-- Exact on Lua 5.4; LuaJIT only has the nearest double.
local MAX_INTEGER = 0x7FFFFFFFFFFFFFFF

-- `value = <source>`, then the value it gives.
local VALUES = {
	-- Strings, their escapes and the comment after them.
	{ "true # c", true }, { "false", false }, { '"a#b" # c', "a#b" }, { "'a#b' # c", "a#b" },
	{ '"a\\"#b" # c', 'a"#b' }, { "'a\\' # c", "a\\" }, { '"" # c', "" }, { "'' # c", "" },
	{ '"it\'s # x" # y', "it's # x" }, { "'say \"# x' # \"y", 'say "# x' }, { '"a\\\\" # "', "a\\" },
	{ '"""a # b""" # c', "a # b" }, { "'''it's # b''' # c", "it's # b" },
	{ '"""a\\"""" # c', 'a"' }, { '"""a\\"""#""" # c', 'a"""#' }, { "'''a\\''' # c", "a\\" }, { '"""a""b""" # c', 'a""b' },
	{ '"""a""""" # c', 'a""' }, { "'''a''''' # c", "a''" }, { '""""""', "" }, { "''''''", "" },
	{ '"""""x""" # c', '""x' }, { "'''''x''' # c", "''x" },
	{ '"""\nfirst\n\nlast"""', "first\n\nlast" }, { "'''\n\nx\n'''", "\nx\n" }, { "'''x\n#y\n'''", "x\n#y\n" },
	{ '"""a  \n# b\n"""', "a  \n# b\n" }, { '"""a\r\nb"""', "a\nb" },
	-- A closing backslash joins lines; an escaped backslash does not.
	{ '"""a \\\n \t\n  b"""', "a b" }, { '"""a\\ \t\n b"""', "ab" }, { '"""a\\ \nb"""', "ab" }, { '"""a\\\nb"""', "ab" }, { '"""a\\\\\nb"""', "a\\\nb" },
	{ '"""a\\\\\\\n b"""', "a\\b" }, { '"""a\\\n\n"""', "a" }, { '"""\\u00e9\\t"""', "é\t" },
	-- Arrays.
	{ "[]", {} }, { "[ ]", {} }, { "[1,]", { 1 } }, { "[1, 2,\t]", { 1, 2 } }, { "[ [1], [], [2, 3] ]", { { 1 }, {}, { 2, 3 } } },
	{ "[1 # a, ]\n, 2 # ]\n]", { 1, 2 } }, { "[1\n# a\n# b\n, 2]", { 1, 2 } }, { "[\n1 #\n, 2 # a\n]", { 1, 2 } }, { "[\n]", {} }, { "[false, true]", { false, true } },
	{ "[\n[1,\n2],\n[3]\n]", { { 1, 2 }, { 3 } } }, { "[\n'''\n]\n''' ]", { "]\n" } },
	{ '["a,b", "]", "\\",[", \'c,\\\', \']\']', { "a,b", "]", '",[', "c,\\", "]" } },
	{ '["""a,"]\\""",""", \'\'\'b\',]\\\'\'\', 1]', { 'a,"]""",', "b',]\\", 1 } },
	{ '["""a""""", \'\'\'b\'\'\'\'\', "", \'\', 1]', { 'a""', "b''", "", "", 1 } },
	{ '["it\'s, x", \'say ", y\']', { "it's, x", 'say ", y' } },
	{ "[{ a = 1 }, { b = [2, 3] }]", { { a = 1 }, { b = { 2, 3 } } } },
	-- Inline tables.
	{ "{}", {} }, { "{ }", {} }, { "{ a = 1, b = { c = [1, 2], d = 'x,}' } }", { a = 1, b = { c = { 1, 2 }, d = "x,}" } } },
	{ "{ a.b = 1, a.c.d = 2, \"a.b\" = 3 }", { a = { b = 1, c = { d = 2 } }, ["a.b"] = 3 } },
	{ "{ a = false, b = '=' }", { a = false, b = "=" } }, { "{ a = '''x\ny''' }", { a = "x\ny" } },
	{ '{ a = """x,}\n]""", b = 1 }', { a = "x,}\n]", b = 1 } },
	-- Numbers.
	{ "0", 0 }, { "-0", 0 }, { "+7", 7 }, { "-17", -17 }, { "10", 10 }, { "1_000", 1000 }, { "1_2_3", 123 },
	{ "3.14", 3.14 }, { "-0.5", -0.5 }, { "10.0_1", 10.01 }, { "1e3", 1000 }, { "1E+3", 1000 }, { "25e-1", 2.5 }, { "6.5e1_0", 6.5e10 },
	{ "1e06", 1e6 }, { "0x1f_A0", 8096 }, { "0x9", 9 }, { "0o17", 15 }, { "0b1_01", 5 }, { "0x0", 0 }, { "0x00F", 15 },
	-- The largest signed 64-bit integer in each radix; leading zeros do not count.
	{ "0x7FFFFFFFFFFFFFFF", MAX_INTEGER }, { "0x0000_7fff_ffff_ffff_ffff", MAX_INTEGER },
	{ "0o777777777777777777777", MAX_INTEGER }, { "0o0777777777777777777777", MAX_INTEGER },
	{ "0b" .. ("1"):rep(63), MAX_INTEGER }, { "0b0" .. ("1"):rep(63), MAX_INTEGER }, { "0x" .. ("0"):rep(40), 0 },
	{ "inf", math.huge }, { "+inf", math.huge }, { "-inf", -math.huge },
	-- A bare token that is none of these stays a string.
	{ "2026-10-05T07:32:00Z", "2026-10-05T07:32:00Z" }, { "07:32:00 # c", "07:32:00" }, { "bare", "bare" }, { "bare[", "bare[" },
	{ "01", "01" }, { "-01", "-01" }, { "00", "00" }, { "1_", "1_" }, { "_1", "_1" }, { "1__2", "1__2" }, { "+", "+" }, { "-", "-" },
	{ "+-1", "+-1" }, { "1.", "1." }, { ".5", ".5" }, { "1.a5", "1.a5" }, { "1.2.3", "1.2.3" }, { "01.5", "01.5" }, { "1._5", "1._5" }, { "1_.5", "1_.5" },
	{ "1e", "1e" }, { "e1", "e1" }, { "1e2e3", "1e2e3" }, { "1e+", "1e+" }, { "1e1.5", "1e1.5" }, { "1.e2", "1.e2" }, { "1e_2", "1e_2" },
	{ "1e++2", "1e++2" }, { "1e2_", "1e2_" }, { "12a", "12a" },
	{ "0x", "0x" }, { "0xG", "0xG" }, { "0x_1", "0x_1" }, { "0x1_", "0x1_" }, { "0x1_G", "0x1_G" }, { "0o8", "0o8" }, { "0b2", "0b2" },
	{ "0b1_2", "0b1_2" }, { "+0x1", "+0x1" }, { "0X1", "0X1" }, { "Inf", "Inf" }, { "++inf", "++inf" }, { "1/", "1/" }, { "1:", "1:" },
}

-- A whole source, then its document.
local DOCUMENTS = {
	{ "", {} }, { "\n \t\n# only a comment\n", {} }, { BOM .. "a = 1", { a = 1 } },
	{ "a = 1\r\n\r\nb = 2\r\n", { a = 1, b = 2 } }, { "  a = 1\t# '''\nb = 2", { a = 1, b = 2 } },
	{ "a.b.c = 1\na.b.d = 2\na.e = 3", { a = { b = { c = 1, d = 2 }, e = 3 } } },
	{ "'a=b' = 1\n\"c#d\" = 2\n'' = 3", { ["a=b"] = 1, ["c#d"] = 2, [""] = 3 } },
	{ "[ a . 'b.c' ] # c\nx = 1", { a = { ["b.c"] = { x = 1 } } } },
	{ '["a]"]\nx = 1\n[["b]]"]]\ny = 2', { ["a]"] = { x = 1 }, ["b]]"] = { { y = 2 } } } },
	{ "[a]\n[b]\nx = 1\n[a.c]\ny = 2", { a = { c = { y = 2 } }, b = { x = 1 } } },
	{ "[a.b.c]\nx = 1\n[a.b]\ny = 2\n[a]\nz = 3", { a = { z = 3, b = { y = 2, c = { x = 1 } } } } },
	{ "[a.b.c]\nx = 1\n[a]\nb.y = 2", { a = { b = { c = { x = 1 }, y = 2 } } } },
	{ "[a]\nb.c = 1\n[a.d]\nx = 1", { a = { b = { c = 1 }, d = { x = 1 } } } },
	{ "[a]\nb.c = 1\n[a.b.d]\nx = 1", { a = { b = { c = 1, d = { x = 1 } } } } },
	{ "[[a]]\n[[a]]\nx = 1\n[a.b]\ny = 2\n[[a]]\n[a.b]\ny = 3", { a = { {}, { x = 1, b = { y = 2 } }, { b = { y = 3 } } } } },
	{ "[[ a.b ]]\nx = 1\n[[a.b]]\nx.y = 2\n[[a.b.c]]\nz = 3", { a = { b = { { x = 1 }, { x = { y = 2 }, c = { { z = 3 } } } } } } },
	{ "a = [\n[x]\n]\nb = 1", { a = { { "x" } }, b = 1 } },
	{ "a = '''\n[x]\nb = 1\n'''\nc = 2", { a = "[x]\nb = 1\n", c = 2 } },
	{ "a.b = [\n1\n]\n[c]\nd.e = '''\nx'''\nf = 1", { a = { b = { 1 } }, c = { d = { e = "x" }, f = 1 } } },
	-- An inline table may span lines, inside a nested array and between members.
	{ "a = { b = [1, # c\n2], c = 3 }\nd = 4", { a = { b = { 1, 2 }, c = 3 }, d = 4 } },
	{ "a.b = {\n# }\nc = { d = '}' },\ne = 1 }\n[f]\ng = 2", { a = { b = { c = { d = "}" }, e = 1 } }, f = { g = 2 } } },
	-- A line without an equals sign assigns nothing.
	{ "stray words\na = 1\n", { a = 1 } },
}

local REFUSED = {
	-- Values.
	"a =", "a = # c", "= 1", " = 1", "a..b = 1", ".a = 1", "a. = 1", "a b = 1", '"a" b = 1',
	"a = 'x", "a = '", "a = 'x'y'", "a = ''x'", 'a = "x', 'a = "', 'a = "\\"', 'a = "x" "y"', 'a = "\\q"', 'a = "x"y', "a = 'x'y",
	'a = """x', 'a = """x"', 'a = """x"" "', "a = '''x", 'a = """\\q"""', 'a = """x""" y', 'a = """x""" """', "a = '''x''' '''",
	'a = """x\ny""" z', "a = '''x\ny''' z", 'a = """x""""""', "a = '''x''''''", 'a = """x\\"""',
	"a = '''x\nb = 1", "a = [1", "a = [1, 2\nb = 1",
	"a = [,]", "a = [1,,2]", "a = [,1]", "a = [1, ,]", "a = [1]]", "a = [1}]", "a = [1] 2", "a = [[1]", "a = [1],[2]", "a = { b = 1 }, { c = 2 }", "a = { b = x[ }", "a = { b = x' }", 'a = { b = x" }', "a = [ '", "a = ['x', \"y]",
	'a = ["\\q"]', 'a = [1, "\\q", 2]', "a = [{]", "a = ['x]", 'a = ["x]', 'a = ["""x]', "a = [1}\n]", "a = [\n1,,\n]", "a = [{ b }]",
	"a = {", "a = { b = 1", "a = { b = 1 ]", "a = { b = 1\nc = 2", "a = {\nb = 1,\n}", "a = {\nb = 1\n} 2", "a = {\nb = 1\n}\na = 2", "a = {\nb = 1\n}\na.c = 2", "a = { b = 1, }", "a = { b = 1,}", "a = { , }", "a = { , b = 1 }", "a = { b = 1,, c = 2 }",
	"a = { b }", "a = { b = }", "a = { = 1 }", "a = { b c = 1 }", "a = { b = 1 } 2", "a = { b = 1 }}", "a = { b = '\\q', c = \"\\q\" }",
	"a = { b = 1, b = 2 }", "a = { b = 1, 'b' = 2 }", "a = { b = false, b = 2 }", "a = { b = 1, b.c = 2 }",
	"a = { b = { x = 1 }, b.c = 2 }", "a = { b = [], b.c = 2 }", "a = { b.c = 1, b = 2 }", "a = { b.c = 1, b.c = 2 }",
	-- Integers no signed 64-bit number holds: any value would be another one.
	"a = 0x8000000000000000", "a = 0xFFFFFFFFFFFFFFFF", "a = 0x1_0000_0000_0000_0000", "a = 0x0A000000000000000",
	"a = 0o1000000000000000000000", "a = 0b1" .. ("0"):rep(63), "a = [1, 0xF000000000000000]", "a = { b = 0x8000000000000000 }",
	-- Duplicate and closed definitions.
	"a = 1\na = 2", "a = false\na = 2", "a = 1\n'a' = 2", "a = 1\na.b = 2", "a.b = 1\na = 2", "a.b = 1\na.b = 2", "a.b = 1\na.b.c = 2",
	"a = {}\na.b = 1", "a = []\na.b = 1", "a = { b = {} }\na.b.c = 1", "a = [\n1\n]\na = 2", "a = 1\na = [\n1\n]", "a = '''\n'''\na = 2",
	"a = [\n1,,\n]\nb = 1", "a = '''\nx''' y\nb = 1",
	"[a]\n[a]", "[a]\nx = 1\n[ 'a' ]", "a = 1\n[a]", "a = {}\n[a]", "a = []\n[a]", "a = {}\n[a.b]", "a = [{}]\n[a.b]", "a = 1\n[a.b]", "a = 1\n[a.b.c]",
	"a = { b = {} }\n[a.b.c]", "a.b = 1\n[a]", "[a]\nb.c = 1\n[a.b]", "[a.b]\n[a]\nb.c = 1", "[a.b.c]\n[a]\nb.c.d = 1",
	"[a]\nb = 1\n[a.b]", "[a.b]\n[a]\nb = 1",
	"[[a]]\n[a]", "[a]\n[[a]]", "a = []\n[[a]]", "a = 1\n[[a]]", "a = 1\n[[a.b]]", "a = {}\n[[a.b]]", "[[a]]\nb = 1\n[a.b]", "[[a]]\n[a.b]\n[a.b]",
	"[[a.b]]\n[a]\nb.c = 1", "[[a.b]]\n[a]\nb = 1", "[a.b]\n[[a]]",
	-- Headers.
	"[a", "[[a]", "[[a", "[]", "[ ]", "[[]]", "[[ ]]", "[a.]", "[[a.]]", "[a b]", "[[a b]]", "[a]b]", "[ [a] ]", "[a] x", "[a] = 1", "[[a]] x",
	string.char(0) .. "a = 1", "a" .. BOM .. " = 1",
}

-- One long run of characters inside each kind of array element.
local LONG_RUN = 5000
local LONG_ELEMENTS = { { "", "" }, { '"', '"' }, { "'", "'" } }

-- What a comment is, on one line.
local COMMENTS = {
	{ "a = 1", "a = 1" }, { "a = 1 # c", "a = 1 " }, { "# c", "" }, { "", "" }, { "a#b#c", "a" }, { "a #", "a " },
	{ "'#' # c", "'#' " }, { '"#" # c', '"#" ' }, { '"\\"#" # c', '"\\"#" ' }, { "'\\'#", "'\\'" }, { '"\\\\"#"', '"\\\\"' },
	{ '"""#""" # c', '"""#""" ' }, { "'''#''' # c", "'''#''' " }, { '"""\\"""#""" # c', '"""\\"""#""" ' }, { "'''\\'''#", "'''\\'''" },
	{ '"""#"#""#"""""#', '"""#"#""#"""""' }, { "'''#'#''#'''''#", "'''#'#''#'''''" }, { '"""#', '"""#' }, { '"""#\\', '"""#\\' },
	{ '"\'#" #', '"\'#" ' }, { "'\"#' #", "'\"#' " }, { '""#""', '""' }, { "''#''", "''" }, { "'x' \"#\" y # c", "'x' \"#\" y " },
	{ '"#', '"#' }, { "'#", "'#" }, { '"#\\', '"#\\' }, { '"""\'\'\'#"""#', '"""\'\'\'#"""' }, { "'''\"\"\"#'''#", "'''\"\"\"#'''" },
	{ "\"\"\"\\\\\"\"\"#", "\"\"\"\\\\\"\"\"" },
}

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local Codec = require("core.text.engine.toml_codec.codec")
	local Instructions = require("tests.lua.core.instruction_count")

	helpers.describe("TOML codec: decoded sources", function()
		helpers.it("(toml-codec-decode) reads each spelling of a value", function()
			for _, case in ipairs(VALUES) do
				helpers.assert_eq(Codec.decode("value = " .. case[1] .. "\nnext = 1"), { value = case[2], next = 1 }, case[1])
			end
			for _, spelling in ipairs({ "nan", "+nan", "-nan" }) do
				local value = Codec.decode("value = " .. spelling).value
				helpers.assert_true(type(value) == "number" and value ~= value, spelling .. " is not a number")
			end
		end)

		helpers.it("(toml-codec-decode) reads whole documents", function()
			for _, case in ipairs(DOCUMENTS) do helpers.assert_eq(Codec.decode(case[1]), case[2], case[1]) end
			-- A comment ends its line only: the tokens around it never join.
			helpers.assert_true((Codec.decode("a = [\n1# c\n2]") or { a = {} }).a[1] ~= 12, "12 is written nowhere")
			helpers.assert_eq(Codec.decode(nil), {}, "no source is an empty document")
			helpers.assert_eq(Codec.decode(12), {}, "a source that is not text is an empty document")
		end)

		helpers.it("(toml-codec-decode) refuses a malformed document whole, without a receipt", function()
			for _, source in ipairs(REFUSED) do
				helpers.assert_nil(Codec.decode(source), source)
				local document, shapes = Codec.decode_with_shapes("kept = [1]\n" .. source)
				helpers.assert_nil(document, "with a receipt: " .. source)
				helpers.assert_nil(shapes, "no partial receipt: " .. source)
			end
		end)

		helpers.it("(toml-codec-decode) strips a comment only outside every kind of string", function()
			for _, case in ipairs(COMMENTS) do helpers.assert_eq(Codec.strip_inline_comment(case[1]), case[2], case[1]) end
			for _, invalid in ipairs({ false, 12, "a = 1\n", "a # c\nb" }) do
				local ok, failure = pcall(Codec.strip_inline_comment, invalid)
				helpers.assert_eq(ok, false, "refused: " .. tostring(invalid))
				-- A runner's own assert may add the source position in front.
				helpers.assert_eq((failure:gsub("^.-:%d+: ", "")), "strip_inline_comment needs one physical TOML line")
			end
		end)
	end)

	helpers.describe("TOML codec: cost of a long value", function()
		helpers.it("(toml-codec-decode) copies a run of plain characters at once", function()
			local run = ("x"):rep(LONG_RUN)
			for _, quotes in ipairs(LONG_ELEMENTS) do
				local element = quotes[1] .. run .. quotes[2]
				local stripped
				local strip_cost = Instructions.of(function() stripped = Codec.strip_inline_comment(element .. "# c") end)
				helpers.assert_eq(stripped, element)
				helpers.assert_true(strip_cost < LONG_RUN, "stripping costs less than one instruction a character: " .. strip_cost)
				local decoded
				local decode_cost = Instructions.of(function() decoded = Codec.decode("value = [" .. element .. ", 1]") end)
				helpers.assert_eq(decoded, { value = { run, 1 } })
				helpers.assert_true(decode_cost < LONG_RUN, "decoding costs less than one instruction a character: " .. decode_cost)
			end
		end)

		helpers.it("(toml-codec-decode) returns a line without a hash as it is", function()
			local line = ("'x' "):rep(LONG_RUN)
			local stripped
			local cost = Instructions.of(function() stripped = Codec.strip_inline_comment(line) end)
			helpers.assert_eq(stripped, line)
			helpers.assert_true(cost < LONG_RUN, "no quote is even looked at: " .. cost)
		end)
	end)

	helpers.describe("TOML codec: decode receipts", function()
		helpers.it("(toml-codec-decode) records every array, number and bare token under its own table", function()
			local document, shapes = Codec.decode_with_shapes(table.concat({
				"n = 1_0 # c", "day = 2026-10-05", 'text = "x"', "flag = true", "map = {}", "none = []",
				"list = [0x1F, [1.0], 07:32:00, { hex = 0xA, at = 08:00:00 }]",
				"in.dotted = 3", "long = [", "1e2,", "2", "]", "[[rows]]", "k = +5", "[[rows]]", "k = 6",
			}, "\n"))
			helpers.assert_true(shapes.document == document, "the receipt names its document")
			local list = document.list
			local arrays = {}
			for array, marked in pairs(shapes.arrays) do
				helpers.assert_eq(marked, true)
				arrays[#arrays + 1] = array
			end
			helpers.assert_eq(#arrays, 5)
			for _, array in ipairs({ document.none, list, list[2], document.long, document.rows }) do
				helpers.assert_eq(shapes.arrays[array], true)
			end
			helpers.assert_eq(shapes.numbers, {
				[document] = { n = { value = 10, token = "1_0" } },
				[list] = { { value = 31, token = "0x1F" } },
				[list[2]] = { { value = 1, token = "1.0" } },
				[list[4]] = { hex = { value = 10, token = "0xA" } },
				[document["in"]] = { dotted = { value = 3, token = "3" } },
				[document.long] = { { value = 100, token = "1e2" }, { value = 2, token = "2" } },
				[document.rows[1]] = { k = { value = 5, token = "+5" } },
				[document.rows[2]] = { k = { value = 6, token = "6" } },
			})
			helpers.assert_eq(shapes.strings, {
				[document] = { day = { value = "2026-10-05", token = "2026-10-05" } },
				[list] = { [3] = { value = "07:32:00", token = "07:32:00" } },
				[list[4]] = { at = { value = "08:00:00", token = "08:00:00" } },
			})
		end)

		helpers.it("(toml-codec-decode) keeps two tokens of one table in one receipt", function()
			local document, shapes = Codec.decode_with_shapes("a = 1\nb = 2\nc = x\nd = y")
			helpers.assert_eq(shapes.numbers[document], { a = { value = 1, token = "1" }, b = { value = 2, token = "2" } })
			helpers.assert_eq(shapes.strings[document], { c = { value = "x", token = "x" }, d = { value = "y", token = "y" } })
		end)

		helpers.it("(toml-codec-decode) gives an empty receipt for no source, and a private one each time", function()
			for _, source in ipairs({ "", false }) do
				local document, shapes = Codec.decode_with_shapes(source)
				helpers.assert_eq(document, {})
				helpers.assert_eq(shapes, { arrays = {}, numbers = {}, strings = {}, document = {} })
				helpers.assert_true(shapes.document == document)
			end
			local first, first_shapes = Codec.decode_with_shapes("list = [1]")
			first.list[1] = "changed"
			first_shapes.arrays[first.list] = nil
			local second, second_shapes = Codec.decode_with_shapes("list = [1]")
			helpers.assert_eq(second, { list = { 1 } })
			helpers.assert_eq(second_shapes.arrays[second.list], true)
		end)
	end)

	helpers.describe("TOML codec: bounded decode memos", function()
		for _, name in ipairs({ "decode", "decode_with_shapes" }) do
			helpers.it("(toml-codec-decode) " .. name .. " keeps the four newest texts", function()
				local texts = {}
				for index = 1, MEMO_TEXTS + 1 do
					texts[index] = ("# " .. name .. index .. "\n"):rep(FILLER_LINES) .. "a = " .. index
				end
				local function cost(index)
					return Instructions.of(function() Codec[name](texts[index]) end)
				end
				local full = cost(1)
				helpers.assert_true(full > 0, "the counter must count")
				for index = 2, MEMO_TEXTS do cost(index) end
				-- Something that is not text takes no place in the memo.
				Codec[name](nil)
				helpers.assert_true(cost(1) < full * REPEAT_SHARE_MAX, "the oldest of four texts is still a copy")
				cost(MEMO_TEXTS + 1)
				helpers.assert_true(cost(2) > full * REPEAT_SHARE_MAX, "a fifth text drops the oldest one")
				helpers.assert_eq((Codec[name](texts[2])), { a = 2 })
			end)
		end
	end)
end

return M

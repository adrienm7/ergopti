--- _shared/tests/lua/core_text/toml_codec/decode_sources_contract.lua

--- ==============================================================================
--- MODULE: TOML Codec Decoder Contract
--- DESCRIPTION:
--- What each TOML source means to the shared codec, and which sources it refuses
--- whole.
---
--- FEATURES & RATIONALE:
--- 1. Refusals are as exact as values: a source that decodes to something else
---    is rewritten by the next save.
--- ==============================================================================

local M = {}

local Codec = require("core.text.engine.toml_codec.codec")
local Support = require("tests.lua.core_text.toml_codec.support")

local BOM = string.char(0xEF, 0xBB, 0xBF)
-- Exact on Lua 5.4; LuaJIT only has the nearest double.
local MAX_INTEGER = 0x7FFFFFFFFFFFFFFF

-- `value = <source>`, then the value it gives.
local VALUES = {
	-- Strings, their escapes and the comment after them.
	{ "true # c", true }, { "false", false }, { '"a#b" # c', "a#b" }, { "'a#b' # c", "a#b" },
	{ '"a\\"#b" # c', 'a"#b' }, { "'a\\' # c", "a\\" }, { '"" # c', "" }, { "'' # c", "" },
	{ '"it\'s # x" # y', "it's # x" }, { "'say \"# x' # \"y", 'say "# x' }, { '"a\\\\" # "', "a\\" },
	{ '"""a # b""" # c', "a # b" }, { "'''it's # b''' # c", "it's # b" },
	{ '"""a\\"""" # c', 'a"' }, { '"""a\\"""#""" # c', 'a"""#' }, { '"""a"\\"""b"""', 'a""""b' }, { '"""a"\\""" # b"""', 'a"""" # b' }, { "'''a\\''' # c", "a\\" }, { '"""a""b""" # c', 'a""b' },
	{ '"""a""""" # c', 'a""' }, { "'''a''''' # c", "a''" }, { '""""""', "" }, { "''''''", "" },
	{ '"""""x""" # c', '""x' }, { "'''''x''' # c", "''x" },
	{ '"""\nfirst\n\nlast"""', "first\n\nlast" }, { "'''\n\nx\n'''", "\nx\n" }, { "'''x\n#y\n'''", "x\n#y\n" },
	{ '"""a  \n# b\n"""', "a  \n# b\n" }, { '"""a\r\nb"""', "a\nb" },
	-- A closing backslash joins lines; an escaped backslash does not.
	{ '"""a \\\n \t\n  b"""', "a b" }, { '"""a\\ \t\n b"""', "ab" }, { '"""a\\ \nb"""', "ab" }, { '"""a\\\nb"""', "ab" }, { '"""a\\\\\nb"""', "a\\\nb" },
	{ '"""a\\\\\\\n b"""', "a\\b" }, { '"""a\\\n\n"""', "a" }, { '"""\\u00e9\\t"""', "é\t" },
	-- Arrays.
	{ "[]", {} }, { "[ ]", {} }, { "[1,]", { 1 } }, { "[1, 2,\t]", { 1, 2 } }, { "[ [1], [], [2, 3] ]", { { 1 }, {}, { 2, 3 } } },
	{ '["a\\\\,b", 1]', { "a\\,b", 1 } },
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
	{ "0b1_2", "0b1_2" }, { "+0x1", "+0x1" }, { "0X1", "0X1" }, { "0x-1", "0x-1" }, { "0o-1", "0o-1" }, { "0b-1", "0b-1" }, { "Inf", "Inf" }, { "++inf", "++inf" }, { "1/", "1/" }, { "1:", "1:" },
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
	-- Any blank may stand around the name in a header.
	{ "[[\f a \v]]\nx = 1\n[\fb\v]", { a = { { x = 1 } }, b = {} } },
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
	'a = ["\\q"]', 'a = ["x\\\ny"]#"]', 'a = [1, "\\q", 2]', "a = [{]", "a = ['x]", 'a = ["x]', 'a = ["""x]', "a = [1}\n]", "a = [\n1,,\n]", "a = [{ b }]",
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
	"[a", "[ab", "[[a]", "[[a", "[]", "[ ]", "[[]]", "[[ ]]", "[a.]", "[[a.]]", "[a b]", "[[a b]]", "[a]b]", "[ [a] ]", "[a] x", "[a] = 1", "[[a]] x",
	string.char(0) .. "a = 1", "a" .. BOM .. " = 1",
}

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

--- Registers the sources, the refusals and the comments.
--- @param helpers table The driver's test helpers.
local function register_sources(helpers)
	helpers.describe("TOML codec: decoded sources", function()
		helpers.it("(toml-codec-decode) reads each spelling of a value", function()
			for _, case in ipairs(VALUES) do
				helpers.assert_eq(Codec.decode("value = " .. case[1] .. "\nnext = 1"), { value = case[2], next = 1 }, case[1])
			end
			for _, spelling in ipairs({ "nan", "+nan", "-nan" }) do
				local value = Codec.decode("value = " .. spelling).value
				helpers.assert_true(type(value) == "number" and value ~= value, spelling .. " is not a number")
				local member = Codec.decode("value = { inner = " .. spelling .. " }").value.inner
				helpers.assert_true(type(member) == "number" and member ~= member, spelling .. " in an inline table")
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
				helpers.assert_eq(Support.refusal(helpers, Codec.strip_inline_comment, invalid),
					"strip_inline_comment needs one physical TOML line", "refused: " .. tostring(invalid))
			end
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_sources(helpers)
end

return M

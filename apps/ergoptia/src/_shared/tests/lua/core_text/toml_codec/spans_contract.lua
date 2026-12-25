--- _shared/tests/lua/core_text/toml_codec/spans_contract.lua

--- ==============================================================================
--- MODULE: TOML Codec Span Contract
--- DESCRIPTION:
--- The byte boundaries the shared codec reports for the members of an inline
--- table, a string token, the elements of an array and the strings of a record.
--- Byte-preserving editors cut the user's file at these offsets.
---
--- FEATURES & RATIONALE:
--- 1. Expected spans are written as the text they enclose: one byte off on
---    either side shows in the failure as the wrong text.
--- ==============================================================================

local M = {}

local Codec = require("core.text.engine.toml_codec.codec")
local Instructions = require("tests.lua.core.instruction_count")

-- Sources none of the functions can describe.
local NOT_TEXT = { false, 12, {} }
local LONG_RUN = 5000

-- The bytes a span encloses; a span outside the source encloses nothing.
local function cut(helpers, raw, first, last)
	helpers.assert_true(first >= 1 and last <= #raw, "the span stays inside " .. raw)
	return raw:sub(first, last)
end

-- A span function answers nil for these sources, and for what is not text.
local function assert_refused(helpers, name, sources)
	for _, source in ipairs(NOT_TEXT) do helpers.assert_nil(Codec[name](source), "not text") end
	helpers.assert_nil(Codec[name](nil), "nothing")
	for _, source in ipairs(sources) do helpers.assert_nil(Codec[name](source), source) end
end

--- Registers the spans of an inline table.
--- @param helpers table The driver's test helpers.
local function register_inline_tables(helpers)
	helpers.describe("TOML codec: inline table spans", function()
		helpers.it("(toml-codec-spans) bounds the table, each member and each value", function()
			-- Source, table text, then { member text, value text, key segments }.
			local cases = {
				{ "{}", "{}" }, { " { } # c", "{ }" }, { "{a=1}", "{a=1}", { "a=1", "1", { "a" } } },
				{ "\t { a = 1 , b.c =\t'x' } # }", "{ a = 1 , b.c =\t'x' }",
					{ " a = 1 ", "1", { "a" } }, { " b.c =\t'x' ", "'x'", { "b", "c" } } },
				{ '{"a.b" = "#,}", c=[1, {d=2}],e={f=[]}}', '{"a.b" = "#,}", c=[1, {d=2}],e={f=[]}}',
					{ '"a.b" = "#,}"', '"#,}"', { "a.b" } }, { " c=[1, {d=2}]", "[1, {d=2}]", { "c" } },
					{ "e={f=[]}", "{f=[]}", { "e" } } },
				{ "{ 'a=b' = '=' }", "{ 'a=b' = '=' }", { " 'a=b' = '=' ", "'='", { "a=b" } } },
			}
			for _, case in ipairs(cases) do
				local raw = case[1]
				local spans = Codec.inline_member_spans(raw)
				helpers.assert_not_nil(spans, raw)
				helpers.assert_eq(cut(helpers, raw, spans.first, spans.last), case[2])
				helpers.assert_eq(#spans.members, #case - 2, "members of " .. raw)
				for index, member in ipairs(spans.members) do
					local expected = case[index + 2]
					helpers.assert_eq(cut(helpers, raw, member.first, member.last), expected[1])
					helpers.assert_eq(cut(helpers, raw, member.value_first, member.value_last), expected[2])
					helpers.assert_eq(member.value_source, expected[2])
					helpers.assert_eq(member.segments, expected[3])
				end
			end
			helpers.assert_eq(Codec.inline_member_spans(" {a = 1}"), { first = 2, last = 8, members = {
				{ segments = { "a" }, first = 3, last = 7, value_first = 7, value_last = 7, value_source = "1" },
			} }, "offsets count from the first byte of the source")
		end)

		helpers.it("(toml-codec-spans) copies a run of plain characters at once", function()
			local raw = "{a=" .. ("x"):rep(LONG_RUN) .. ",b=1}"
			local spans
			local cost = Instructions.of(function() spans = Codec.inline_member_spans(raw) end)
			helpers.assert_eq(spans.members[2].value_first, #raw - 1)
			helpers.assert_true(cost < LONG_RUN, "less than one instruction a character: " .. cost)
		end)

		helpers.it("(toml-codec-spans) refuses what is not one valid inline table on one line", function()
			assert_refused(helpers, "inline_member_spans", { "", "1", "[1]", "[]", "[ ]", "{", "}", "{a=1", "{a='x}", "{a=x'}", "{a=x[}", "a=1}", "{a=1,}", "{a}", "{a=1,a=2}", "{a=1}\n",
				"{a=1}\r", "\n{a=1}", "{a='''x\ny'''}", "{a=1} 2", "'{a=1}'", "{a=1}}", "# {a=1}" })
		end)
	end)
end

--- Registers the span of a string token.
--- @param helpers table The driver's test helpers.
local function register_strings(helpers)
	helpers.describe("TOML codec: string token spans", function()
		helpers.it("(toml-codec-spans) bounds one string token without its trivia", function()
			local cases = {
				{ '"x"', '"x"' }, { " \t'x' # 'x'", "'x'" }, { '""', '""' }, { "'' # c", "''" }, { '"a\\"b"', '"a\\"b"' },
				{ "\"it's\" # '", "\"it's\"" }, { "'say \"x\"'", "'say \"x\"'" }, { '"""x\ny""" # "', '"""x\ny"""' },
				{ "'''it's'''", "'''it's'''" }, { '"#" #', '"#"' }, { '"""a"""""', '"""a"""""' },
				-- An empty multiline string starts with the two quotes of an empty one.
				{ ' """""" # c', '""""""' }, { "''''''", "''''''" }, { '"""\n""" # "', '"""\n"""' },
				{ "'''\n'''", "'''\n'''" }, { '"""\\\n  """', '"""\\\n  """' },
			}
			for _, case in ipairs(cases) do
				local span = Codec.string_value_span(case[1])
				helpers.assert_not_nil(span, case[1])
				helpers.assert_eq(cut(helpers, case[1], span.first, span.last), case[2])
			end
			helpers.assert_eq(Codec.string_value_span(" 'x' "), { first = 2, last = 4 })
		end)

		helpers.it("(toml-codec-spans) refuses other values, bare tokens and further assignments", function()
			assert_refused(helpers, "string_value_span", { "", " ", "# 'x'", "1", "1 # '", "true", "['x']", "{ a = 'x' }", "2026-10-05", "bare 'x'", "'x", "'x' y",
				"'x'\nother = 1", "'x'\n[section]" })
		end)
	end)
end

--- Registers the spans of an array.
--- @param helpers table The driver's test helpers.
local function register_arrays(helpers)
	helpers.describe("TOML codec: array element spans", function()
		helpers.it("(toml-codec-spans) bounds the array, each element and the trailing trivia", function()
			-- Source, array text, trailing trivia, then each element.
			local cases = {
				{ "[]", "[]", "" }, { " [ ] # c", "[ ]", " " }, { "[1]", "[1]", "", "1" }, { "[1,]", "[1,]", "", "1" },
				{ "[1, ]", "[1, ]", " ", "1" }, { "[# c\n]", "[# c\n]", "# c\n" },
				{ "\t[1, 'a,]' ,[2, 3], { b = 4 }] # ]", "[1, 'a,]' ,[2, 3], { b = 4 }]", "", "1", " 'a,]' ", "[2, 3]", " { b = 4 }" },
				{ "[ # one, ]\n1\n, 2 # two, [\n, # end ]\n]", "[ # one, ]\n1\n, 2 # two, [\n, # end ]\n]", " # end ]\n",
					" # one, ]\n1\n", " 2 # two, [\n" },
				{ '["""a,"]\\"""",\'\'\'b,\'\'\'\',"\\"," # ,\n]', '["""a,"]\\"""",\'\'\'b,\'\'\'\',"\\"," # ,\n]', "",
					'"""a,"]\\""""', "'''b,''''", '"\\"," # ,\n' },
				{ "[[1],[]]", "[[1],[]]", "", "[1]", "[]" }, { "['',\"\",0]", "['',\"\",0]", "", "''", '""', "0" },
			}
			for _, case in ipairs(cases) do
				local raw = case[1]
				local spans = Codec.array_element_spans(raw)
				helpers.assert_not_nil(spans, raw)
				helpers.assert_eq(cut(helpers, raw, spans.first, spans.last), case[2])
				helpers.assert_eq(spans.trailing, case[3], "trailing trivia of " .. raw)
				local elements = {}
				for index, element in ipairs(spans.elements) do elements[index] = cut(helpers, raw, element.first, element.last) end
				helpers.assert_eq(elements, { case[4], case[5], case[6], case[7] })
			end
			helpers.assert_eq(Codec.array_element_spans(" [7,8]"),
				{ first = 2, last = 6, trailing = "", elements = { { first = 3, last = 3 }, { first = 5, last = 5 } } })
		end)

		helpers.it("(toml-codec-spans) decodes a long value only where it may end", function()
			local text = "'" .. ("x"):rep(LONG_RUN) .. "'"
			for name, raw in pairs({ string_value_span = text, array_element_spans = "[" .. text .. "]" }) do
				local span
				local cost = Instructions.of(function() span = Codec[name](raw) end)
				helpers.assert_eq(span.last, #raw)
				-- Decoding at every character would cost hundreds of instructions each.
				helpers.assert_true(cost < LONG_RUN * 40, name .. " took " .. cost .. " instructions")
			end
		end)

		helpers.it("(toml-codec-spans) refuses other values, malformed arrays and further assignments", function()
			assert_refused(helpers, "array_element_spans", { "", " ", "1", "'[1]'", "{}", "{ a = [1] }", "[1", "[1,,2]", "[1] 2", "[1]\nother = [2]", "[1]\n[section]",
				"# [1]" })
		end)
	end)
end

--- Registers the string spans of a record.
--- @param helpers table The driver's test helpers.
local function register_records(helpers)
	helpers.describe("TOML codec: record string spans", function()
		helpers.it("(toml-codec-spans) maps each plain string field to its token", function()
			local cases = {
				{ "{}", {} }, { "{a='x'}", { a = "'x'" } }, { "{a = 1, b = 'y'}", { b = "'y'" } },
				{ " # } c\n\t# {\n { a = \"x\" , b.c = 'y', \"d e\" =\t'}' } # }", { a = '"x"', ["d e"] = "'}'" } },
				{ "{ a = 2026-10-05, b = ['x'], c = { d = 'y' }, e = '' }", { e = "''" } },
				{ "{ a = '''x\ny\nz''', b = 'c' }", { a = "'''x\ny\nz'''", b = "'c'" } },
				{ "{ 'a=b' = '=', 'c.d' = ',' }", { ["a=b"] = "'='", ["c.d"] = "','" } },
				{ "\r\n{ a = 'x' }", { a = "'x'" } },
				{ "{ a = 'x', # one\r\n # two, b = 'z'\n b = 'y' }", { a = "'x'", b = "'y'" } },
				{ "{ a = \"\"\"\"\"\", b = '''\n''', c = '' }", { a = '""""""', b = "'''\n'''", c = "''" } },
			}
			for _, case in ipairs(cases) do
				local raw = case[1]
				local fields = Codec.record_string_spans(raw)
				helpers.assert_not_nil(fields, raw)
				local texts = {}
				for name, span in pairs(fields) do texts[name] = cut(helpers, raw, span.first, span.last) end
				helpers.assert_eq(texts, case[2])
			end
			helpers.assert_eq(Codec.record_string_spans("{a='x',b=\"y\"}"),
				{ a = { first = 4, last = 6 }, b = { first = 10, last = 12 } })
			for _, raw in ipairs({ "{}", "{ }", "{ a = 1 }" }) do
				helpers.assert_eq(Codec.record_string_spans(raw), {}, "no string field in " .. raw)
			end
		end)

		helpers.it("(toml-codec-spans) refuses what is not exactly one record", function()
			assert_refused(helpers, "record_string_spans", { "", " ", "# {}", "1", "'{}'", "['x']", "{a='x'", "{a='x'},{b='y'}", "{a='x'} 1", "{a='x',}", "{a}" })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_inline_tables(helpers)
	register_strings(helpers)
	register_arrays(helpers)
	register_records(helpers)
end

return M

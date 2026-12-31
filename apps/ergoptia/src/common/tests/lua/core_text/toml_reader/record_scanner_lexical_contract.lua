--- common/tests/lua/core_text/toml_reader/record_scanner_lexical_contract.lua

--- ==============================================================================
--- MODULE: TOML Record Scanner Lexical Contract
--- DESCRIPTION:
--- Fixes the lexical boundaries every lightweight reader and byte-preserving
--- editor shares: how a line changes the nesting and quote state, and where an
--- assignment is cut.
--- ==============================================================================

local M = {}

local BASIC, LITERAL = '"""', "'''"
-- Long enough that one instruction a character would dwarf every fixed cost.
local LONG_RUN = 20000
local REPEATS = 1000
-- A second reading of the line doubles the cost of each entry of a catalogue.
local ONE_READING_MAX = 1.5

-- Line, depth and quote before it; depth, quote and comment offset after it.
local ADVANCES = {
	{ "", 0, nil, 0, nil, nil },
	{ "plain", 3, nil, 3, nil, nil },
	{ "[", 0, nil, 1, nil, nil },
	{ "{", 1, nil, 2, nil, nil },
	{ "]", 2, nil, 1, nil, nil },
	{ "}", 1, nil, 0, nil, nil },
	{ "[{[", 0, nil, 3, nil, nil },
	{ "]}[", 0, nil, 1, nil, nil },
	{ "]]", 2, nil, 0, nil, nil },
	{ "[ 1, { a = 2 } ]", 0, nil, 0, nil, nil },
	-- A comment ends the line; its offset is its own first byte.
	{ "#", 0, nil, 0, nil, 1 },
	{ "[ # ]", 0, nil, 1, nil, 3 },
	{ "1 # a # b", 0, nil, 0, nil, 3 },
	-- Nothing inside a one-line string counts, whatever closes it.
	{ '"[#{" [', 0, nil, 1, nil, nil },
	{ '"a\\"[" [', 0, nil, 1, nil, nil },
	{ '"a\\\\" [', 0, nil, 1, nil, nil },
	{ '"a\\\\[" ]', 1, nil, 0, nil, nil },
	{ '"" [', 0, nil, 1, nil, nil },
	{ '""[', 0, nil, 1, nil, nil },
	{ '"a"[', 0, nil, 1, nil, nil },
	{ "'[#{' [", 0, nil, 1, nil, nil },
	{ "'a\\' [", 0, nil, 1, nil, nil },
	{ "'a'[", 0, nil, 1, nil, nil },
	{ "''[", 0, nil, 1, nil, nil },
	{ "'\"' [", 0, nil, 1, nil, nil },
	{ '"\'" [', 0, nil, 1, nil, nil },
	-- A string its line never closes owns the rest of the line, no more.
	{ '"a [', 0, nil, 0, nil, nil },
	{ "'a [", 0, nil, 0, nil, nil },
	{ '"a [\\', 0, nil, 0, nil, nil },
	{ '"[', 0, nil, 0, nil, nil },
	{ '"#', 0, nil, 0, nil, nil },
	-- Triple quotes stay open across lines, and only their own kind closes them.
	{ BASIC, 0, nil, 0, BASIC, nil },
	{ LITERAL .. "[#", 1, nil, 1, LITERAL, nil },
	{ '"""a"""[', 0, nil, 1, nil, nil },
	{ "'''a'''[", 0, nil, 1, nil, nil },
	{ '""""""[', 0, nil, 1, nil, nil },
	{ "a [ # '''", 2, BASIC, 2, BASIC, nil },
	{ 'a [ # """', 2, LITERAL, 2, LITERAL, nil },
	{ BASIC, 2, BASIC, 2, nil, nil },
	{ LITERAL, 2, LITERAL, 2, nil, nil },
	{ 'a""" ] # x', 1, BASIC, 0, nil, 8 },
	{ '"" a " b', 0, BASIC, 0, BASIC, nil },
	{ "'' a ' b", 0, LITERAL, 0, LITERAL, nil },
	{ '\\"""', 0, BASIC, 0, BASIC, nil },
	{ '"\\"""', 0, BASIC, 0, BASIC, nil },
	{ '\\""""', 0, BASIC, 0, nil, nil },
	{ '\\\\"""', 0, BASIC, 0, nil, nil },
	{ "\\'''", 0, LITERAL, 0, nil, nil },
	-- The opening quotes are never part of the closing run.
	{ '"""""', 0, nil, 0, BASIC, nil },
	-- Up to two quotes of content may touch the closing run.
	{ '"""""[', 0, BASIC, 1, nil, nil },
	{ "''''[", 0, LITERAL, 1, nil, nil },
}

-- Line, then its key, value and untrimmed right-hand side; no key when it has no separator.
local ASSIGNMENTS = {
	{ "k=v", "k", "v", "v" },
	{ " k  =  v ", "k", "v", "  v " },
	{ "k = a = b", "k", "a = b", " a = b" },
	{ "k ==", "k", "=", "=" },
	{ "=v", "", "v", "v" },
	{ "k=", "k", "", "" },
	{ "'k'=", "'k'", "", "" },
	{ "=", "", "", "" },
	{ '"it\'s"=1', '"it\'s"', "1", "1" },
	{ "'say \"x'=1", "'say \"x'", "1", "1" },
	{ "'a\\'=1", "'a\\'", "1", "1" },
	{ '"a\\\\"=1', '"a\\\\"', "1", "1" },
	{ '"a\\"=b"=1', '"a\\"=b"', "1", "1" },
	-- A backslash escapes nothing outside a double-quoted key.
	{ "a\\=1", "a\\", "1", "1" },
	{ "" }, { "plain" }, { '"a=1' }, { "'a=1" },
}

-- Assignment line, then the depth and the quote its value leaves open and where its comment starts.
local OPENED = {
	{ "k = [", 1 }, { "k = {", 1 }, { "k = [[1], { a = [", 3 }, { "k = [1]", 0 }, { "k = [ # ]", 1, nil, 7 },
	-- The brackets of a bare value are its text.
	{ "k = a[", 0 }, { "k = a{ [", 0 }, { "k = 1 # [", 0, nil, 7 }, { "k = ", 0 },
	{ 'k = """', 0, BASIC }, { "k = '''[", 0, LITERAL }, { 'k = a[ """', 1, BASIC }, { 'k = "["', 0 }, { 'k = "[', 0 },
	-- A bracket of the key belongs to no value.
	{ "k[ = 1", 0 }, { "k[ = [", 1 },
	-- An equals sign in a comment assigns nothing.
	{ "k # a = [", 0 }, { 'k # a = """', 0 }, { "k #= {", 0 }, { '"#" = [', 1 },
	{ "k [", 0 }, { "", 0 },
}

--- Pins the state each line leaves and what finding it costs.
--- @param helpers table The driver's test helpers.
local function register_lexical(helpers)
	local Scanner = require("core.text.engine.toml_codec.record_scanner")
	local Instructions = require("tests.lua.core.instruction_count")

	helpers.describe("TOML record scanner lexical state", function()
		helpers.it("(toml-record-spans) carries nesting and quotes exactly from one line to the next", function()
			for _, case in ipairs(ADVANCES) do
				local depth, quote, comment = Scanner.advance(case[1], case[2], case[3])
				local label = string.format("%q from depth %d, quote %s", case[1], case[2], tostring(case[3]))
				helpers.assert_eq(depth, case[4], label .. ": depth")
				helpers.assert_eq(quote, case[5], label .. ": quote")
				helpers.assert_eq(comment, case[6], label .. ": comment offset")
			end
		end)

		helpers.it("(toml-record-spans) ends a closing run after its last quote", function()
			for _, case in ipairs({
				{ '"""', 1, 4 }, { '""""', 1, 5 }, { '"""""x"', 1, 6 }, { "a'''\"", 2, 5 }, { '"""\'', 1, 4 },
			}) do
				helpers.assert_eq(Scanner.closing_quote_end(case[1], case[2]), case[3], case[1])
			end
		end)

		helpers.it("(toml-record-spans) cuts an assignment at its first unquoted equals sign", function()
			for _, case in ipairs(ASSIGNMENTS) do
				local key, value, rhs = Scanner.split_assignment(case[1])
				helpers.assert_eq(key, case[2], case[1] .. ": key")
				helpers.assert_eq(value, case[3], case[1] .. ": value")
				helpers.assert_eq(rhs, case[4], case[1] .. ": right-hand side")
			end
		end)

		helpers.it("(toml-record-spans) says what the first line of a value leaves open", function()
			for _, case in ipairs(OPENED) do
				local key, value, depth, quote, comment = Scanner.open_assignment(case[1])
				local split_key, split_value = Scanner.split_assignment(case[1])
				helpers.assert_eq(key, split_key, case[1] .. ": key")
				helpers.assert_eq(value, split_value, case[1] .. ": value")
				helpers.assert_eq({ depth, quote or "none", comment or "none" }, { case[2], case[3] or "none", case[4] or "none" }, case[1])
			end
		end)

		helpers.it("(toml-record-spans) looks for a comment again only when a value stays open", function()
			local value = '{ output = "text", is_word = true, auto_expand = true }'
			local line = '"trigger" = ' .. value
			local function cost_of(read)
				return Instructions.of(function()
					for _ = 1, REPEATS do read() end
				end)
			end
			local once = cost_of(function() Scanner.split_assignment(line); Scanner.open_value(value) end)
			local opened = cost_of(function() Scanner.open_assignment(line) end)
			helpers.assert_true(once > 0 and opened < once * ONE_READING_MAX, opened .. " instructions, " .. once .. " to read the line once")
		end)

		helpers.it("(toml-record-spans) jumps over the characters that change nothing", function()
			local run = ("x"):rep(LONG_RUN)
			for _, quote in ipairs({ false, BASIC, LITERAL }) do
				local depth
				local cost = Instructions.of(function() depth = Scanner.advance(run .. (quote or "") .. "[", 0, quote or nil) end)
				helpers.assert_eq(depth, 1, "the bracket after the run counts")
				helpers.assert_true(cost < LONG_RUN, "less than one instruction a character, quote " .. tostring(quote) .. ": " .. cost)
			end
			local key
			local cost = Instructions.of(function() key = Scanner.split_assignment(run .. " = 1") end)
			helpers.assert_eq(key, run)
			helpers.assert_true(cost < LONG_RUN, "a long key costs less than one instruction a character: " .. cost)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_lexical(helpers)
end

return M

--- _shared/tests/lua/core_text/toml_batch/numbers_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Numbers Contract
--- DESCRIPTION:
--- How a batch writes numbers. A double cannot tell some large integers apart and
--- zero equality hides a sign, so equality of values never decides alone whether the
--- file already holds the requested number.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, literal, prepare, check, NEGATIVE_ZERO = Rows.set, Rows.literal, Rows.prepare, Rows.check, Rows.NEGATIVE_ZERO
-- LuaJIT holds every number as a double; Lua 5.4 also has exact integers.
local HAS_INTEGERS = math.type ~= nil
-- The three places whose unchanged value keeps its own spelling.
local HOLDERS = {
	{ "inline", "a={n=%s}\n", "a={n=%s}\n" },
	{ "root dotted", "a.n=%s\n", "a.n = %s\n" },
	{ "section dotted", "[p]\na.n=%s\n", "[p]\na.n = %s\n", "p.a" },
}

--- Checks (spelling in the file, requested number, new spelling or nil when kept).
local function numbers(helpers, cases)
	local Writer = require(WRITER)
	for _, holder in ipairs(HOLDERS) do
		for _, case in ipairs(cases) do
			local source = holder[2]:format(case[1])
			local expected = case[3] and holder[3]:format(case[3]) or source
			helpers.assert_eq(prepare(Writer, source, { set(holder[4] or "a", "n", case[2]) })[3], expected,
				holder[1] .. " " .. case[1] .. " -> " .. tostring(case[2]))
		end
	end
end

local function register_spelling(helpers)
	local it = helpers.it

	it("batch shapes keep a number's own spelling only while it is the same number", function()
		numbers(helpers, {
			{ "1_000", 1000 }, { "+7", 7 }, { "0x1F", 31 }, { "0o17", 15 }, { "0b11", 3 }, { "1e2", 100 }, { "2.50", 2.5 },
			{ "7", 8, "8" }, { "0", 0 }, { "0x0", 0 }, { "0.0", 0 }, { "-0.0", NEGATIVE_ZERO },
			{ "-0.0", 0, "0" }, { "0", NEGATIVE_ZERO, "-0.0" },
		})
	end)
end

local function register_large_integers(helpers)
	local it = helpers.it

	it("batch shapes compare the digits of an integer a double cannot prove", function()
		numbers(helpers, {
			-- The last integers a double still tells apart keep any spelling.
			{ "0x1FFFFFFFFFFFFF", 9007199254740991 }, { "-9_007_199_254_740_991", -9007199254740991 },
			-- From two to the fifty-third on, only the same decimal digits do.
			{ "0x20000000000000", 9007199254740992, "9007199254740992" }, { "0x2000000000000E", 9007199254741006, "9007199254741006" },
			{ "0o400000000000000000", 9007199254740992, "9007199254740992" },
			{ "9007199254740992", 9007199254740992 }, { "+9_007_199_254_740_992", 9007199254740992 },
			{ "-9_007_199_254_740_992", -9007199254740992 },
			-- Neighbours that read back as one double are told apart by their digits.
			{ "9_223_372_036_854_775_808", 2 ^ 63 }, { "9223372036854775809", 2 ^ 63, "9.223372036854776e+18" },
			{ "-9223372036854775809", -2 ^ 63, "-9.223372036854776e+18" },
			-- A fraction or an exponent always names a double.
			{ "9007199254740992.0", 9007199254740992 }, { "9.007199254740992e15", 9007199254740992 }, { "9007199254740992E0", 9007199254740992 },
		})
		if HAS_INTEGERS then
			numbers(helpers, { { "9007199254740993", 9007199254740993 }, { "9_007_199_254_740_993", 9007199254740992, "9007199254740992" } })
		else
			-- The request itself is already rounded there, so the file must follow it.
			numbers(helpers, { { "9007199254740993", 9007199254740992, "9007199254740992" }, { "-9007199254740993", -9007199254740992, "-9007199254740992" } })
		end
	end)
end

local function register_places(helpers)
	local it, Writer = helpers.it, require(WRITER)

	it("batch shapes write a number wherever they write text", function()
		-- Text and numbers take the same place under a header of another case.
		for _, value in ipairs({ { "s", '"s"' }, { 2, "2" }, { NEGATIVE_ZERO, "-0.0" }, { 2 ^ 53, "9007199254740992" } }) do
			local given, written = value[1], value[2]
			check(helpers, Writer, {
				{ "a new key", "[A]\nk = 1\n", { set("a", "x", given) }, "[A]\nx = " .. written .. "\nk = 1\n" },
				{ "a changed key", "[A.B]\nk = 1\n", { set("a.b", "k", given) }, "[A.B]\nk = " .. written .. "\n" },
				{ "a key of another case", "[A]\nK = 1\n", { set("a", "k", given) }, "[A]\nk = " .. written .. "\n" },
				{ "a changed quoted key", '[A]\n"k" = 1\n', { set("a", "k", given) }, "[A]\nk = " .. written .. "\n" },
				{ "a table of its own beside a twin of its parent", "[A.c]\nk = 1\n", { set("a.b", "x", given) }, "[A.c]\nk = 1\n\n[a.b]\nx = " .. written .. "\n" },
				{ "a dotted key", "[a]\n", { set("a", "x.y", given) }, "[a]\nx.y = " .. written .. "\n" },
				{ "a dotted key under a header of another case", "[A]\n", { set("a", "x.y.z", given) }, "[A]\nx.y.z = " .. written .. "\n" },
				{ "a dotted key of a new table", "", { set("a", "x.y", given) }, "\n[a]\nx.y = " .. written .. "\n" },
				{ "a literal dot", "[a]\n", { literal("a", "x.y", given) }, '[a]\n"x.y" = ' .. written .. "\n" },
				{ "a dot in a key that needs quotes", "[a]\n", { set("a", "x y.z", given) }, '[a]\n"x y.z" = ' .. written .. "\n" },
				{ "two spellings of one table", "[a]\n", { set("a", "x", given), set("A", "y", given) }, "[a]\nx = " .. written .. "\ny = " .. written .. "\n" },
			})
		end
	end)
end

local function register_dotted_place(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)

	it("batch shapes accept a dotted number beside the dotted lines of its table", function()
		local text = prepare(Writer, "[p]\na.x = 1\n", { set("p.a", "y.z", "2") })[3]
		eq(prepare(Writer, "[p]\na.x = 1\n", { set("p.a", "y.z", 2) })[3], (text:gsub('"2"', "2")), "the number takes the place of the text")
	end)
end

local function register_digits(helpers)
	local it, Writer = helpers.it, require(WRITER)

	it("batch shapes write a number with the digits that read back as itself", function()
		check(helpers, Writer, {
			{ "under a header", "[a]\nn=1\n", { set("a", "n", 0.1 + 0.2) }, "[a]\nn = 0.30000000000000004\n" },
			{ "a new key", "[a]\n", { set("a", "n", 0.1 + 0.2) }, "[a]\nn = 0.30000000000000004\n" },
			{ "a signed zero", "[a]\nn=1\n", { set("a", "n", NEGATIVE_ZERO) }, "[a]\nn = -0.0\n" },
			{ "a new table", "", { set("a", "n", 0.1 + 0.2) }, "\n[a]\nn = 0.30000000000000004\n" },
		})
	end)
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch numbers: digits, signs and places", function()
		register_spelling(helpers)
		register_large_integers(helpers)
		register_places(helpers)
		register_dotted_place(helpers)
		register_digits(helpers)
	end)
end

return M

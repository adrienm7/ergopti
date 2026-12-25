--- tests/unit/hotstrings/engine/template/test_regex_subset.lua

--- ==============================================================================
--- MODULE: Hotstring Template Regex Subset
--- DESCRIPTION:
--- What the portable regex of the `regex` filter matches at the edges of its
--- character sets and quantifiers, which patterns it refuses, and the step and
--- nesting budgets that keep a pattern from freezing the keyboard.
--- ==============================================================================

local helpers = require("tests.helpers")

local Regex = require("hotstrings.engine.template.regex")

local QUANTIFIER_MAX = 1000

--- The text a pattern takes from a text, under generous budgets.
local function found(pattern, text)
	local program = Regex.compile(pattern, QUANTIFIER_MAX)
	helpers.assert_true(program ~= nil, "compiles: " .. pattern)
	local value, reason = Regex.find(program, text, 100000, 100000)
	helpers.assert_nil(reason, pattern)
	return value
end

--- Asserts that a set matches each listed character and none of the others.
local function set_is(pattern, inside, outside)
	for _, character in ipairs(inside) do
		helpers.assert_eq(found(pattern, character), character, pattern .. " takes byte " .. character:byte())
	end
	for _, character in ipairs(outside) do
		helpers.assert_eq(found(pattern, character), "", pattern .. " leaves byte " .. character:byte())
	end
end

local function refused(...)
	for _, pattern in ipairs({ ... }) do
		helpers.assert_nil(Regex.compile(pattern, QUANTIFIER_MAX), "refused: " .. pattern)
	end
end

--- The smallest budget a pattern finishes in, and that one less is too complex.
local function cost(pattern, text, steps, depth)
	local program = Regex.compile(pattern, QUANTIFIER_MAX)
	local value, reason = Regex.find(program, text, steps, 100000)
	helpers.assert_nil(reason, pattern .. " finishes in " .. steps .. " steps")
	helpers.assert_true(value ~= nil, pattern)
	helpers.assert_eq(select(2, Regex.find(program, text, steps - 1, 100000)), "regex_too_complex",
		pattern .. " does not finish in " .. (steps - 1) .. " steps")
	helpers.assert_nil(select(2, Regex.find(program, text, 100000, depth)), pattern .. " nests " .. depth)
	helpers.assert_eq(select(2, Regex.find(program, text, 100000, depth - 1)), "regex_too_complex",
		pattern .. " nests deeper than " .. (depth - 1))
end

helpers.describe("template regex: character sets (hotstring-templates)", function()
	helpers.it("bounds the digit, word and space shorthands exactly", function()
		set_is("\\d", { "0", "9" }, { "/", ":" })
		set_is("\\w", { "0", "9", "A", "Z", "a", "z", "_" }, { "/", ":", "@", "[", "^", "`", "{" })
		set_is("\\s", { " ", "\t", "\n", "\r", "\12" }, { "\8", "\14", "\31", "!" })
	end)

	helpers.it("negates a shorthand outside a set only", function()
		set_is("\\D", { "a" }, { "5" })
		set_is("\\W", { "-" }, { "a" })
		set_is("\\S", { "a" }, { " " })
		refused("[\\D]", "\\q")
	end)

	helpers.it("reads a set: negation, leading bracket, escapes and ranges", function()
		set_is("[^ab]", { "^", "c" }, { "a", "b" })
		set_is("[]a]", { "]", "a" }, { "b" })
		set_is("[\\]x]", { "]", "x" }, { "\\" })
		set_is("[\\d_]", { "3", "_" }, { "d" })
		set_is("[\\n]", { "\n" }, { "n" })
		set_is("[a-]", { "a", "-" }, { "b" })
		set_is("[a-a]", { "a" }, { "b" })
		set_is("[+-\\-]", { "+", ",", "-" }, { "." })
		refused("[a", "[a-", "[\\", "[a-\\", "[0-\\d]", "[a-\\q]", "[\\q]", "[z-a]")
	end)
end)

helpers.describe("template regex: quantifiers and anchors (hotstring-templates)", function()
	helpers.it("repeats as often as each quantifier allows", function()
		helpers.assert_eq(found("^ca*t", "ct"), "ct")
		helpers.assert_eq(found("^ca+t", "ct"), "")
		helpers.assert_eq(found("^ca+t", "cat"), "cat")
		helpers.assert_eq(found("^ca?t", "ct"), "ct")
		helpers.assert_eq(found("^ca?t", "caat"), "")
		helpers.assert_eq(found("a{2}b", "aab"), "aab")
		helpers.assert_eq(found("^(ab){2}", "ababab"), "ab")
		helpers.assert_eq(found("^(ab){1,2}c", "ababc"), "ab")
		helpers.assert_eq(found("^(ab){0,1}c", "ababc"), "")
		helpers.assert_eq(found("^(ab){2,}$", "ab"), "")
		helpers.assert_eq(found("(a*)*b", "aab"), "aa")
		helpers.assert_eq(found("a12}", "a12}"), "a12}")
		helpers.assert_eq(found("a{x}", "a{x}"), "a{x}")
	end)

	helpers.it("takes a group that did not take part as nothing", function()
		helpers.assert_eq(found("(a)|b", "b"), "")
		helpers.assert_eq(found("x(y)?z", "xz"), "")
	end)

	helpers.it("refuses a quantifier with nothing to repeat or out of bounds", function()
		refused("*a", "+a", "?a", "^*", "$+", "a*?", "a*+", "a**", "a+{2}", "a)", "(a", "a{3,2}", "a{1001}", "a{0,1001}",
			"a{1001,}", "a|*", "*|a")
		helpers.assert_true(Regex.compile("a{1000}", QUANTIFIER_MAX) ~= nil)
		helpers.assert_true(Regex.compile("a{2,2}", QUANTIFIER_MAX) ~= nil)
		helpers.assert_true(Regex.compile("a*{x", QUANTIFIER_MAX) ~= nil)
	end)
end)

helpers.describe("template regex: budgets (hotstring-templates)", function()
	helpers.it("counts one step for each node and each character a repeat takes or gives back", function()
		cost("a", "a", 2, 2)
		cost("a*", "aaa", 5, 2)
		cost("a*b", "aaab", 6, 3)
		cost("a*ab", "aaab", 9, 4)
		cost("(a)", "a", 4, 4)
		cost("a|b", "b", 5, 3)
		cost("(ab)*", "abab", 13, 13)
	end)

	helpers.it("raises any other failure as it is", function()
		local program = { groups = 0, root = setmetatable({}, { __index = function() error("boom", 0) end }) }
		local ok, failure = pcall(Regex.find, program, "a", 100, 100)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(failure, "boom")
	end)
end)

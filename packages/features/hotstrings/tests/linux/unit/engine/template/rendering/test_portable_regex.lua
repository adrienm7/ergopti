--- tests/unit/hotstrings/engine/template/rendering/test_portable_regex.lua

--- ==============================================================================
--- MODULE: Hotstring Template Portable Regex
--- DESCRIPTION:
--- What the regex subset matches, the patterns it refuses and the point where
--- its step and nesting budgets give up.
--- ==============================================================================

local helpers = require("tests.helpers")

local Regex = require("hotstrings.engine.template.regex")

local STEPS, DEPTH, QUANTIFIER = 20000, 1000, 1000

--- The match of a pattern that must compile.
local function find(pattern, text, steps, depth)
	local program = Regex.compile(pattern, QUANTIFIER)
	helpers.assert_true(program ~= nil, pattern)
	return Regex.find(program, text, steps or STEPS, depth or DEPTH)
end

--- Asserts each { pattern, text, match } row.
local function matches(rows)
	for _, row in ipairs(rows) do
		helpers.assert_eq(find(row[1], row[2]), row[3], row[1] .. " on " .. row[2])
	end
end

helpers.describe("template regex: atoms (hotstring-templates)", function()
	helpers.it("reads control, punctuation and shorthand escapes", function()
		matches({
			{ "a\\tb", "a\tb", "a\tb" }, { "a\\nb", "a\nb", "a\nb" }, { "\\.x", "..x", ".x" },
			{ "\\d+", "a12b", "12" }, { "\\.+y", "..y", "..y" },
		})
	end)

	helpers.it("reads classes, ranges and the dash that ends one", function()
		matches({
			{ "[ab]c", "abc", "bc" }, { "[\\d]+", "a42", "42" }, { "[a-]+", "x-a", "-a" },
			{ "[a-c]+", "-bcx", "bc" }, { "[!-\\.]+", "a#-.A", "#-." },
		})
	end)

	helpers.it("matches any character but a line break", function()
		matches({ { "a.c", "abc", "abc" }, { "a.c", "a\nc", "" }, { ".", "\nz", "z" } })
	end)

	helpers.it("anchors at the end of the text only", function()
		matches({ { "a$", "a", "a" }, { "a$", "ab", "" }, { "b$", "abb", "b" }, { "a$|x", "ax", "x" } })
	end)

	helpers.it("finds nothing when every alternative or the rest of a group fails", function()
		matches({ { "a|b", "xyz", "" }, { "(a)b", "ac", "" } })
	end)

	helpers.it("keeps braces that close no count as characters", function()
		matches({ { "a{2x", "a{2x", "a{2x" }, { "a{2}", "aaa", "aa" } })
	end)

	helpers.it("lets a group that may be empty still take a character", function()
		matches({ { "(|a)?", "a", "a" } })
	end)

	helpers.it("refuses a quantifier with nothing to repeat and an unopened group", function()
		for _, pattern in ipairs({ "**", "(?:a)", "a)", "a??" }) do
			helpers.assert_nil(Regex.compile(pattern, QUANTIFIER), pattern)
		end
	end)
end)

helpers.describe("template regex: budgets (hotstring-templates)", function()
	helpers.it("repeats one character, any or a class without nesting deeper", function()
		local long = string.rep("a", 1500)
		for _, pattern in ipairs({ "a*", ".*", "[a]*" }) do
			helpers.assert_eq(find(pattern, long), long, pattern)
		end
	end)

	helpers.it("counts each repeated character against the step budget", function()
		helpers.assert_eq(find("a*", "aaa", 5), "aaa")
		local value, reason = find("a*", "aaa", 4)
		helpers.assert_nil(value)
		helpers.assert_eq(reason, "regex_too_complex")
		value, reason = find("a*", string.rep("a", 100), 50)
		helpers.assert_eq(reason, "regex_too_complex")
	end)

	helpers.it("counts a repetition given back after a failure", function()
		helpers.assert_eq(find("a*b", "", 4), "")
		local value, reason = find("a*b", "", 3)
		helpers.assert_nil(value)
		helpers.assert_eq(reason, "regex_too_complex")
	end)
end)

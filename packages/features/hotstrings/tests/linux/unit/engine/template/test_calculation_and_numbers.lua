--- tests/unit/hotstrings/engine/template/test_calculation_and_numbers.lua

--- ==============================================================================
--- MODULE: Hotstring Template Calculations And Numbers
--- DESCRIPTION:
--- What a calculation types or refuses, how a number a person wrote is read and
--- rounded, and how it reads in words and in euros.
--- ==============================================================================

local helpers = require("tests.helpers")

local Calc = require("hotstrings.engine.template.calc")

local engine = require("hotstrings.engine.template.entry")
	.load_engine(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), require("core.fs.engine.file_head").read)

local INTEGER_MAX = engine.limits.calc_integer_max

--- The result of an expression, nil when it has none.
local function computed(expression)
	local tree = Calc.parse(expression)
	helpers.assert_true(tree ~= nil, "parses: " .. expression)
	return Calc.run(tree, INTEGER_MAX)
end

--- What a number filter types from a clipboard: the text, or the refusal.
local function filtered(filter, clipboard)
	local result = engine.render(engine.compile("{clipboard|" .. filter .. "}"),
		{ os = "linux", lang = "en", provider = function() return clipboard end })
	if not result.ok then return result.reason end
	return result.ops[1].text
end

local function each(filter, cases)
	for _, case in ipairs(cases) do helpers.assert_eq(filtered(filter, case[1]), case[2], filter .. " of " .. case[1]) end
end

helpers.describe("template calculations (hotstring-templates)", function()
	helpers.it("computes the functions, signs and operators", function()
		local cases = {
			{ "round(2.5)", "3" }, { "floor(2.9)", "2" }, { "ceil(1.2)", "2" }, { "abs(-4)", "4" }, { "sqrt(0)", "0" },
			{ "sqrt(1)", "1" }, { "sqrt(16)", "4" }, { "min(3,1,2)", "1" }, { "max(1,3,2)", "3" }, { "min(5)", "5" },
			{ "+5", "5" }, { "-5", "-5" }, { "5/1", "5" }, { "0/5", "0" }, { "0*-1", "0" }, { "7%3", "1" }, { ".5*2", "1" },
			{ "1", "1" }, { "(2+3)*2", "10" }, { "999999999999999", "999999999999999" }, { "1/8", "0.125" },
		}
		for _, case in ipairs(cases) do helpers.assert_eq(computed(case[1]), case[2], case[1]) end
	end)

	helpers.it("answers nothing for a result that is no number", function()
		for _, expression in ipairs({ "1/0", "1%0", "1+1/0", "1/0+1", "-(1/0)", "abs(1/0)", "max(1,1/0)", "min(sqrt(-1),1)",
			"sqrt(-1)", "10^400", "-(10^400)", "10^400-10^400" }) do
			helpers.assert_nil(computed(expression), expression)
		end
	end)

	helpers.it("refuses an expression that is not complete or not arithmetic", function()
		for _, expression in ipairs({ "", "(1+2", "(1+2(", "()", "(", "5.", "12.", "1+", "2*", "2^", "-", "+", "1 2)", "2)",
			"max(1,)", "max()", "max(1;2)", "max(1", "round(1,2)", "floor(1,2)", "ceil(1,2)", "abs(1,2)", "sqrt(1,2)",
			"cos(1)", "max 1", "1..2" }) do
			helpers.assert_nil(Calc.parse(expression), "refused: " .. expression)
		end
	end)

	helpers.it("prints a large value without the noise of its binary form", function()
		helpers.assert_eq(computed("1234567.89"), "1234567.89")
		helpers.assert_eq(computed("100000000.3"), "100000000.3")
		helpers.assert_eq(computed("10^15"), "1000000000000000")
		helpers.assert_eq(computed("123456789012345"), "123456789012345")
		helpers.assert_eq(computed("-1234567.89"), "-1234567.89")
		-- A small value keeps its ten decimals, rounded half up.
		helpers.assert_eq(computed("1/2048"), "0.0004882813")
		helpers.assert_eq(computed("12345+1/3"), "12345.3333333333")
	end)
end)

helpers.describe("template numbers (hotstring-templates)", function()
	helpers.it("reads every group separator", function()
		for _, separator in ipairs({ " ", "\194\160", "\226\128\175", "\226\128\137", "'", "’" }) do
			helpers.assert_eq(filtered("number:en", "1" .. separator .. "234"), "1,234", "separator " .. separator)
		end
	end)

	helpers.it("accepts only regular groups of digits", function()
		each("number:en", {
			{ "12,34,567", "1,234,567" }, { "1,234,567", "1,234,567" }, { "1234 567", "bad_number" },
			{ "1 23", "bad_number" }, { "1 2345", "bad_number" }, { "1 2 345", "bad_number" },
			{ "1 2345 678", "bad_number" }, { "1 234 56 789", "bad_number" }, { ",234,567", "bad_number" },
			{ "1234.", "bad_number" },
		})
		each("number:en,comma", { { "1,234,5", "bad_number" } })
	end)

	helpers.it("rounds on the first digit it drops", function()
		each("number:en,2,dot", { { "1.2951", "1.30" }, { "1.2949", "1.29" }, { "0.005", "0.01" }, { "99.999", "100.00" } })
		each("number:en,0", { { "2.5", "3" }, { "2.45", "2" } })
	end)

	helpers.it("writes English numbers around the tens and hundreds", function()
		each("number_words:en", {
			{ "20", "twenty" }, { "21", "twenty-one" }, { "99", "ninety-nine" }, { "100", "one hundred" },
			{ "101", "one hundred one" }, { "199", "one hundred ninety-nine" }, { "200", "two hundred" },
		})
		each("number_words:en-GB", {
			{ "5", "five" }, { "101", "one hundred and one" }, { "1099", "one thousand and ninety-nine" },
			{ "1100", "one thousand one hundred" },
		})
	end)

	helpers.it("speaks up to three French decimals as one number", function()
		each("number_words:fr,comma", {
			{ "3,141", "trois virgule cent quarante et un" }, { "3,1415", "trois virgule un quatre un cinq" },
			{ "1,00", "un virgule zéro zéro" },
		})
		each("number_words:fr,dot", { { "1,234", "mille deux cent trente-quatre" } })
	end)

	helpers.it("takes the euro sign or EUR on either side of an amount", function()
		each("amount_words:en,dot", {
			{ "EUR 2", "two euros" }, { "2 EUR", "two euros" }, { "€2", "two euros" }, { "2€", "two euros" },
			{ "1,005.001", "number_out_of_range" }, { "1.005", "number_out_of_range" }, { "1.50", "one euro and fifty cents" },
		})
	end)
end)

--- common/tests/lua/hotstrings/matcher/typed_sum_limits_contract.lua

--- ==============================================================================
--- MODULE: Typed Sum Limits Contract
--- DESCRIPTION:
--- A long whole result is written in full, never with an exponent. Shipped data that
--- cannot be used stops the driver at the file to repair, not at a wrong comma.
--- ==============================================================================

local TypedSum = require("hotstrings.engine.matcher.answers.typed_sum")
local Text = require("hotstrings.engine.matcher.answers.typed_sum.text")
local Functions = require("hotstrings.engine.matcher.answers.typed_sum.functions")
local Tokens = require("hotstrings.engine.matcher.answers.typed_sum.tokens")
local SumData = require("tests.lua.typed_sum_data")
local AutomaticSpace = require("hotstrings.engine.matcher.automatic_space")

local SHIPPED = { space = " ", quote = "'", blanks = " ", word_goes_on = "-", sticks = ",",
	no_break = "(", spaced_signs = "!" }
local PROFILES = { fr = { quote_space = " ", quote_close = "»", sign_spaces = { ["!"] = " " } },
	en = { quote_space = "", quote_close = "”", sign_spaces = {} } }

--- Builds the assertion that a call raises an error that contains a text.
--- @param helpers table The driver's test helpers.
--- @return function assert_refused(expected, call, ...)
local function refusal_of(helpers)
	return function(expected, call, ...)
		local ok, problem = pcall(call, ...)
		helpers.assert_eq(ok, false, expected)
		helpers.assert_contains(tostring(problem), expected)
	end
end

--- The broken data of the space rule.
--- @param helpers table The driver's test helpers.
--- @param assert_refused function See refusal_of.
local function test_automatic_space(helpers, assert_refused)
	helpers.it("(automatic-space-broken-data) names the broken member of the space rule", function()
		local function broken(name, value)
			local data = {}
			for key, shipped in pairs(SHIPPED) do data[key] = shipped end
			if name then data[name] = value end
			return data
		end
		local function is_code_app() return false end
		helpers.assert_eq(type(AutomaticSpace.new(broken(), PROFILES, is_code_app)), "table", "the whole data is accepted")
		for _, case in ipairs({ { "space", "  ", "space must be one character" }, { "quote", "", "quote must be one character" },
			{ "quote", 1, "quote must be one character" }, { "sticks", "", "sticks must list characters" },
			{ "no_break", {}, "no_break must list characters" } }) do
			assert_refused(case[3], AutomaticSpace.new, broken(case[1], case[2]), PROFILES, is_code_app)
		end
		for _, profiles in ipairs({ false, {} }) do
			assert_refused("the typography of the languages is missing", AutomaticSpace.new, broken(), profiles, is_code_app)
		end
		for _, profile in ipairs({ false, { quote_space = "", quote_close = "”" }, { quote_space = "", sign_spaces = {} },
			{ quote_close = "”", sign_spaces = {} } }) do
			assert_refused("the typography of en is malformed", AutomaticSpace.new, broken(), { en = profile }, is_code_app)
		end
	end)
end

--- @param helpers table The driver's test helpers (describe/it/assert_*).
return function(helpers)
	local assert_refused = refusal_of(helpers)

	helpers.describe("typed sums: long results and broken data (shared contract)", function()
		helpers.it("(typed-sum-long-result) writes every digit of a long whole result", function()
			helpers.assert_eq(TypedSum.of("1000000*1000000=", false, {}), "1000000000000")
			helpers.assert_eq(TypedSum.of("2000000*1000000=", true, {}), "2000000000000")
			helpers.assert_eq(TypedSum.of("0-3000000*10000000=", false, {}), "-30000000000000")
		end)

		helpers.it("(typed-sum-rule) the shared rule computes with what the other ports read", function()
			local rule = SumData.read("hotstrings/data/typed_sum.json").rule
			helpers.assert_eq(Text.OPERATORS, rule.signs)
			helpers.assert_eq(Text.SUPERSCRIPTS, rule.superscripts)
			helpers.assert_eq(Functions.DIGITS, rule.digits)
			helpers.assert_eq(Functions.PRECISION, rule.certain_digits)
			helpers.assert_eq(Tokens.EXPONENT_DIGITS, rule.exponent_digits)
			helpers.assert_eq(#tostring(rule.most_power), rule.exponent_digits, "the longest exponent that is multiplied out")
			local names = TypedSum.names(SumData.read)
			local largest = rule.most_factorial
			helpers.assert_true(TypedSum.of("ln(" .. largest .. "!) =", false, names) ~= nil, "the largest factorial")
			helpers.assert_eq(TypedSum.of("ln(" .. (largest + 1) .. "!) =", false, names), nil, "one more")
			helpers.assert_eq(TypedSum.of("pi - " .. rule.pi .. " =", false, names), "0")
			helpers.assert_eq(TypedSum.of("ln(" .. rule.e .. ") =", false, names), "1")
		end)

		helpers.it("(typed-sum-broken-data) names what a broken list of languages lacks", function()
			-- The list is read once: a fresh copy, so that no earlier case has read it.
			local fresh = assert(loadfile(assert(package.searchpath("hotstrings.engine.matcher.answers.typed_sum", package.path))))()
			local function named(changes)
				local functions = {}
				for _, name in ipairs({ "exp", "ln", "log", "sqrt", "sin", "cos", "tan", "abs", "round", "min", "max" }) do
					functions[name] = { en = { name } }
				end
				for name, names in pairs(changes or {}) do functions[name] = names or nil end
				return { schema_version = 1, decimal_comma_languages = { "fr" }, functions = functions }
			end
			local function read(data) return fresh.decimal_comma("fr", function() return data end) end
			for _, data in ipairs({ {}, { schema_version = 2, decimal_comma_languages = { "fr" } }, { schema_version = 1 } }) do
				assert_refused("decimal_comma_languages is missing", read, data)
			end
			assert_refused("a language must be a code", read, { schema_version = 1, decimal_comma_languages = { "" } })
			assert_refused("functions is missing", read, { schema_version = 1, decimal_comma_languages = { "fr" } })
			assert_refused("the function tan has no name", read, named({ tan = false }))
			assert_refused("no function is called sum", read, named({ sum = {} }))
			assert_refused("min names two functions", read, named({ max = { en = { "min" } } }))
			helpers.assert_eq(read(named()), true, "a refused list is not kept")
			helpers.assert_eq(fresh.names(function() error("read once") end).sqrt, "sqrt")
		end)

		helpers.it("(typed-sum-arguments) refuses a text, a choice or names of another type", function()
			assert_refused("the text must be a string", TypedSum.of, 12, true, {})
			assert_refused("decimal_comma must be a boolean", TypedSum.of, "1+1=", "yes", {})
			assert_refused("the names of the functions are missing", TypedSum.of, "1+1=", true)
		end)
		test_automatic_space(helpers, assert_refused)
	end)
end

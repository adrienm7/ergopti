--- common/tests/lua/hotstrings/matcher/typed_sum_limits_contract.lua

--- ==============================================================================
--- MODULE: Typed Sum Limits Contract
--- DESCRIPTION:
--- A long whole result is written in full, never with an exponent. Shipped data that
--- cannot be used stops the driver at the file to repair, not at a wrong comma.
--- ==============================================================================

local TypedSum = require("hotstrings.engine.matcher.typed_sum")
local AutomaticSpace = require("hotstrings.engine.matcher.automatic_space")

local SHIPPED = { space = " ", quote = "'", blanks = " ", word_goes_on = "-", sticks = ",",
	no_break = "(", spaced_signs = "!" }
local PROFILES = { fr = { quote_space = " ", quote_close = "»", sign_spaces = { ["!"] = " " } },
	en = { quote_space = "", quote_close = "”", sign_spaces = {} } }

--- @param helpers table The driver's test helpers (describe/it/assert_*).
return function(helpers)
	--- Asserts that a call raises an error that contains a text.
	local function assert_refused(expected, call, ...)
		local ok, problem = pcall(call, ...)
		helpers.assert_eq(ok, false, expected)
		helpers.assert_contains(tostring(problem), expected)
	end

	helpers.describe("typed sums: long results and broken data (shared contract)", function()
		helpers.it("(typed-sum-long-result) writes every digit of a long whole result", function()
			helpers.assert_eq(TypedSum.of("1000000*1000000=", false), "1000000000000")
			helpers.assert_eq(TypedSum.of("2000000*1000000=", true), "2000000000000")
			helpers.assert_eq(TypedSum.of("0-3000000*10000000=", false), "-30000000000000")
		end)

		helpers.it("(typed-sum-broken-data) names what a broken list of languages lacks", function()
			-- The list is read once: a fresh copy, so that no earlier case has read it.
			local fresh = assert(loadfile(assert(package.searchpath("hotstrings.engine.matcher.typed_sum", package.path))))()
			for _, data in ipairs({ {}, { schema_version = 2, decimal_comma_languages = { "fr" } }, { schema_version = 1 } }) do
				assert_refused("decimal_comma_languages is missing", fresh.decimal_comma, "fr", function() return data end)
			end
			assert_refused("a language must be a code", fresh.decimal_comma, "fr",
				function() return { schema_version = 1, decimal_comma_languages = { "" } } end)
			helpers.assert_eq(fresh.decimal_comma("fr", function() return { schema_version = 1, decimal_comma_languages = { "fr" } } end), true,
				"a refused list is not kept")
		end)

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
	end)
end

--- tests/unit/hotstrings/engine/template/test_calc_rounding_results.lua

--- ==============================================================================
--- MODULE: Calculations On Rounded Values (macOS)
--- DESCRIPTION:
--- Lua 5.4 has integers: a rounded value multiplied by another must not wrap
--- round 64 bits and type a negative number.
--- ==============================================================================

local helpers = require("tests.helpers")
local Calc = helpers.load_with_stubs("hotstrings.engine.template.calc")

local function computed(expression)
	return Calc.run(assert(Calc.parse(expression)), 1e15)
end

helpers.describe("template calculations: rounded values stay numbers (hotstring-templates)", function()
	helpers.it("multiplies rounded values past the 64-bit integers", function()
		for _, name in ipairs({ "floor", "ceil", "round" }) do
			local expression = name .. "(4000000000)*" .. name .. "(4000000000)"
			helpers.assert_eq(computed(expression), "16000000000000000000", expression)
		end
	end)

	helpers.it("multiplies large written numbers", function()
		helpers.assert_eq(computed("4000000000*4000000000"), "16000000000000000000")
		helpers.assert_eq(computed("9000000000000000000+9000000000000000000"), "18000000000000000000")
	end)

	helpers.it("rounds the eleventh decimal half up, as the other systems do", function()
		helpers.assert_eq(computed("1/2048"), "0.0004882813")
	end)

	helpers.it("still prints a rounded value without decimals", function()
		helpers.assert_eq(computed("floor(2.7)"), "2")
		helpers.assert_eq(computed("ceil(2.2)"), "3")
		helpers.assert_eq(computed("round(2.5)"), "3")
		helpers.assert_eq(computed("floor(0-0.5)*0"), "0")
	end)

	helpers.it("rounds a half away from zero when no decimal is left to print", function()
		helpers.assert_eq(computed("100000000000000.5"), "100000000000001")
		helpers.assert_eq(computed("0-100000000000000.5"), "-100000000000001")
	end)

	helpers.it("keeps the one decimal a fourteen-digit result has room for", function()
		helpers.assert_eq(computed("10000000000000.25"), "10000000000000.3")
	end)

	helpers.it("leaves a number too large to hold a half as it is", function()
		helpers.assert_eq(computed("4503599627370496+1"), "4503599627370497")
	end)

	helpers.it("prints no point after a whole number past the registry's limit", function()
		helpers.assert_eq(Calc.run(assert(Calc.parse("5")), 1), "5")
	end)
end)

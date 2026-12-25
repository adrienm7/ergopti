--- tests/unit/hotstrings/engine/template/rendering/test_calculator_results.lua

--- ==============================================================================
--- MODULE: Hotstring Template Calculator Results
--- DESCRIPTION:
--- What `{calc:...}` types: each operator, the digits it prints and the
--- expressions and divisions it refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.unit.hotstrings.engine.template.rendering.render_probe")

local function calc(expression)
	return Probe.typed("{calc:" .. expression .. "}")
end

helpers.describe("template calculator (hotstring-templates)", function()
	helpers.it("subtracts from left to right", function()
		helpers.assert_eq(calc("5-2"), "3")
		helpers.assert_eq(calc("10-2-3"), "5")
		helpers.assert_eq(calc("2*5-3"), "7")
	end)

	helpers.it("prints fifteen significant digits and no trailing zero", function()
		helpers.assert_eq(calc("1234567.89"), "1234567.89")
		helpers.assert_eq(calc("1.5"), "1.5")
		helpers.assert_eq(calc("99999999999999.96"), "100000000000000")
	end)

	helpers.it("refuses a power without a base when the entry loads", function()
		Probe.load_refused("{calc:^2}", "bad_expression")
	end)

	helpers.it("refuses a remainder by zero after a rounding function", function()
		Probe.render_refused("{calc:floor(5)%floor(0)}", "calc_error")
	end)

	helpers.it("refuses a division by zero even inside a function that would drop it", function()
		Probe.render_refused("{calc:min(1,5/0)}", "calc_error")
		Probe.render_refused("{calc:min(1,5%0)}", "calc_error")
	end)
end)

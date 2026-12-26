--- tests/unit/hotstrings/engine/template/parsing/test_numbers_read.lua

--- ==============================================================================
--- MODULE: Template Numbers Read And Written
--- DESCRIPTION:
--- Which clipboard texts `number` reads as a number, how it writes them for a
--- language, and the reason a text it cannot read gives.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

--- The text `number` types for a clipboard.
local function number(value, argument, lang)
	return World.typed("{clipboard|number" .. (argument and ":" .. argument or "") .. "}", value, lang)
end

--- Asserts that each text cancels with a reason.
local function cancels(reason, values)
	for _, value in ipairs(values) do World.cancels("{clipboard|number}", reason, value) end
end

helpers.describe("template numbers: reading (hotstring-templates)", function()
	helpers.it("reads a sign, spaced or not", function()
		helpers.assert_eq(number("-5"), "-5")
		helpers.assert_eq(number("\226\136\1465"), "-5")
		helpers.assert_eq(number("- 5"), "-5")
		helpers.assert_eq(number("+5"), "5")
	end)

	helpers.it("reads grouped digits, Indian groups too", function()
		helpers.assert_eq(number("123 456"), "123,456")
		helpers.assert_eq(number("1 234"), "1,234")
		helpers.assert_eq(number("12,34,567"), "1,234,567")
		helpers.assert_eq(number("1.234,5"), "1,234.5")
		helpers.assert_eq(number("007"), "7")
		helpers.assert_eq(number("42"), "42")
	end)

	helpers.it("reads a mark no thousands group could write", function()
		helpers.assert_eq(number("1234,567"), "1,234.567")
		helpers.assert_eq(number("0,125"), "0.125")
		cancels("ambiguous_number", { "1,234", "12.345", "123,456" })
	end)

	helpers.it("refuses what is no number", function()
		cancels("bad_number", { "abc", "1a234", "12a", "1 234.567,5", "1,234 567.5", "1.234.5", "12.34 567", "1 23", "-", "+" })
	end)

	helpers.it("limits the digits on each side", function()
		helpers.assert_eq(number("123456789012345"), "123,456,789,012,345")
		helpers.assert_eq(number("1.1234567891"), "1.1234567891")
		cancels("number_out_of_range", { "1234567890123456", "1.12345678912" })
	end)
end)

helpers.describe("template numbers: writing (hotstring-templates)", function()
	helpers.it("rounds half away from zero, carrying as far as needed", function()
		helpers.assert_eq(number("9.5", "0"), "10")
		helpers.assert_eq(number("19.95", "1"), "20.0")
		helpers.assert_eq(number("-2.3450", "2"), "-2.35")
	end)

	helpers.it("fills the decimals it was asked for with zeros", function()
		helpers.assert_eq(number("5", "2"), "5.00")
		helpers.assert_eq(number("5.5", "3"), "5.500")
	end)

	helpers.it("never writes a negative zero", function()
		helpers.assert_eq(number("-0"), "0")
		helpers.assert_eq(number("-0.00"), "0.00")
		helpers.assert_eq(number("-0.0010", "2"), "0.00")
	end)

	helpers.it("groups four digits only where the language does", function()
		helpers.assert_eq(number("1234", "es"), "1234")
		helpers.assert_eq(number("12345", "es"), "12.345")
		helpers.assert_eq(number("1234", "en"), "1,234")
	end)

	helpers.it("writes a regional language as its language", function()
		helpers.assert_eq(number("1234.5", "fr-CA"), "1\226\128\175234,5")
		helpers.assert_eq(number("1234.5", nil, "fr-XX"), "1\226\128\175234,5")
	end)
end)

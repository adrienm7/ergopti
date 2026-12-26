--- tests/unit/hotstrings/engine/template/rendering/test_letter_case.lua

--- ==============================================================================
--- MODULE: Hotstring Template Letter Case Filters
--- DESCRIPTION:
--- What the sentence, swapped, programming case and accent filters type.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.unit.hotstrings.engine.template.rendering.render_probe")

local function cased(filter, value)
	return Probe.of_clipboard("{clipboard|" .. filter .. "}", value)
end

helpers.describe("template letter case (hotstring-templates)", function()
	helpers.it("removes accents from small letters and ligatures", function()
		helpers.assert_eq(cased("unaccent", "é à œ Œuvre"), "e a oe Oeuvre")
	end)

	helpers.it("keeps a letter that follows the combining accents", function()
		helpers.assert_eq(cased("unaccent", "Ͱ"), "Ͱ")
	end)

	helpers.it("capitalizes only the start of each sentence", function()
		helpers.assert_eq(cased("sentence", "hello WORLD. next"), "Hello world. Next")
		helpers.assert_eq(cased("sentence", "one\ntwo\rthree"), "One\nTwo\rThree")
		helpers.assert_eq(cased("sentence", "(hello) there"), "(Hello) there")
		helpers.assert_eq(cased("sentence", "1.5 times. 2 more"), "1.5 times. 2 more")
	end)

	helpers.it("swaps the case of every letter", function()
		helpers.assert_eq(cased("swap_case", "Abc 1 É"), "aBC 1 é")
	end)

	helpers.it("splits words where a capital starts one, not inside a run of capitals", function()
		helpers.assert_eq(cased("snake", "ID ABC"), "id_abc")
		helpers.assert_eq(cased("snake", "HTTPServer"), "http_server")
		helpers.assert_eq(cased("constant", "hello world"), "HELLO_WORLD")
		helpers.assert_eq(cased("pascal", "hello WORLD"), "HelloWorld")
	end)
end)

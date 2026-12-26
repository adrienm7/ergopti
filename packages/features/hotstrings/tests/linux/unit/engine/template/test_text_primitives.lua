--- tests/unit/hotstrings/engine/template/test_text_primitives.lua

--- ==============================================================================
--- MODULE: Hotstring Template Text Primitives
--- DESCRIPTION:
--- The code point, line, split and escape primitives every template reads text
--- with, at their byte boundaries: the positions the editor shows, the letters a
--- tag separator may hide behind and the two escape layers of an argument.
--- ==============================================================================

local helpers = require("tests.helpers")

local Util = require("hotstrings.engine.template.util")

helpers.describe("template text primitives: code points (hotstring-templates)", function()
	helpers.it("reads the code point at every encoded width", function()
		local cases = {
			{ "A", 65 }, { "\127", 127 }, { "\194\128", 128 }, { "é", 233 }, { "\223\191", 2047 },
			{ "\224\160\128", 2048 }, { "€", 8364 }, { "\239\191\191", 65535 },
			{ "\240\144\128\128", 65536 }, { "\244\143\191\191", 1114111 },
		}
		for _, case in ipairs(cases) do helpers.assert_eq(Util.codepoint(case[1]), case[2], "code " .. case[2]) end
	end)

	helpers.it("reads a lead byte cut short as if continued with zeros", function()
		helpers.assert_eq(Util.codepoint("\195"), 192)
		helpers.assert_eq(Util.codepoint("\226"), 8192)
	end)

	helpers.it("counts the position of a byte in characters, not bytes", function()
		helpers.assert_eq(Util.position("abc", 1), 1)
		helpers.assert_eq(Util.position("é€x", 6), 3)
		helpers.assert_eq(Util.position("\127x", 2), 2)
		-- U+2000 and ¿ hold the continuation bytes 0x80 and 0xBF.
		helpers.assert_eq(Util.position("\226\128\128x", 4), 2)
		helpers.assert_eq(Util.position("¿x", 3), 2)
		helpers.assert_eq(Util.position("àx", 3), 2)
	end)
end)

helpers.describe("template text primitives: splitting (hotstring-templates)", function()
	helpers.it("splits at every unprotected separator, the trailing one included", function()
		helpers.assert_eq(Util.split("a,b", ","), { "a", "b" })
		helpers.assert_eq(Util.split("a,", ","), { "a", "" })
		helpers.assert_eq(Util.split(",a", ","), { "", "a" })
		helpers.assert_eq(Util.split("a,,b", ","), { "a", "", "b" })
		helpers.assert_eq(Util.split("a\\,b,c", ","), { "a\\,b", "c" })
		helpers.assert_eq(Util.split("a\\\\,b", ","), { "a\\\\", "b" })
	end)

	helpers.it("stops splitting at the asked number of pieces", function()
		helpers.assert_eq(Util.split("a,b,c", ",", 1), { "a,b,c" })
		helpers.assert_eq(Util.split("a,b,c", ",", 2), { "a", "b,c" })
		helpers.assert_eq(Util.split("a,b,c", ",", 3), { "a", "b", "c" })
	end)

	helpers.it("finds the first unprotected separator of a set", function()
		helpers.assert_eq(Util.find_unescaped("ab:c", ":|"), 3)
		helpers.assert_eq(Util.find_unescaped("\\::", ":"), 3)
		helpers.assert_eq(Util.find_unescaped("\\\\:", ":"), 3)
		helpers.assert_eq(Util.find_unescaped("a.=", "=~"), 3)
		helpers.assert_nil(Util.find_unescaped("abc", ":|"))
		helpers.assert_nil(Util.find_unescaped("a\\:", ":"))
	end)
end)

helpers.describe("template text primitives: escapes (hotstring-templates)", function()
	helpers.it("removes the backslash of a tag separator only", function()
		helpers.assert_eq(Util.unescape_tag("a\\|b"), "a|b")
		helpers.assert_eq(Util.unescape_tag("a\\.b\\d"), "a\\.b\\d")
		helpers.assert_eq(Util.unescape_tag("a\\\\,b"), "a\\\\,b")
		helpers.assert_eq(Util.unescape_tag("\\\\\\{x"), "\\\\{x")
		helpers.assert_eq(Util.unescape_tag("end\\"), "end\\")
	end)

	helpers.it("decodes the three text escapes and keeps any other", function()
		helpers.assert_eq(Util.unescape_text("a\\nb"), "a\nb")
		helpers.assert_eq(Util.unescape_text("a\\tb"), "a\tb")
		helpers.assert_eq(Util.unescape_text("a\\\\nb"), "a\\nb")
		helpers.assert_eq(Util.unescape_text("a\\\\b\\qc"), "a\\b\\qc")
		helpers.assert_eq(Util.unescape_text("end\\"), "end\\")
	end)

	helpers.it("applies both layers to a literal argument", function()
		helpers.assert_eq(Util.literal("\\{a\\}\\n"), "{a}\n")
	end)

	helpers.it("splits lines at every kind of break", function()
		helpers.assert_eq(Util.lines("a\r\nb\rc\nd"), { "a", "b", "c", "d" })
		helpers.assert_eq(Util.lines("a\n"), { "a", "" })
		helpers.assert_eq(Util.lines(""), { "" })
	end)

	helpers.it("replaces a plain text everywhere", function()
		helpers.assert_eq(Util.replace_all("a.b.c", ".", "--"), "a--b--c")
		helpers.assert_eq(Util.replace_all(".a.", ".", ""), "a")
		helpers.assert_eq(Util.replace_all("abc", "x", "y"), "abc")
	end)
end)

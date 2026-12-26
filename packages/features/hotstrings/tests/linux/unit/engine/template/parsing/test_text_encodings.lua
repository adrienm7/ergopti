--- tests/unit/hotstrings/engine/template/parsing/test_text_encodings.lua

--- ==============================================================================
--- MODULE: Template Base64 And JSON
--- DESCRIPTION:
--- What `base64`, `base64_decode` and `json_escape` type, and what cancels a
--- decoding instead of typing rubbish.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

--- The text typed when a clipboard is decoded.
local function decoded(value)
	return World.typed("{clipboard|base64_decode}", value)
end

helpers.describe("base64 (hotstring-templates)", function()
	helpers.it("encodes and decodes a text", function()
		helpers.assert_eq(World.typed("{clipboard|base64}", "hello"), "aGVsbG8=")
		helpers.assert_eq(decoded("aGVsbG8="), "hello")
	end)

	helpers.it("needs no padding and ignores spaces and line breaks", function()
		helpers.assert_eq(decoded("aGVsbG8"), "hello")
		helpers.assert_eq(decoded("aGVsbA"), "hell")
		helpers.assert_eq(decoded("aGVs\r\n bG8="), "hello")
	end)

	helpers.it("reads the URL alphabet as the usual one", function()
		helpers.assert_eq(decoded("fn5-"), "~~~")
		helpers.assert_eq(decoded("Pz8_"), "???")
		helpers.assert_eq(decoded("fn5+"), "~~~")
		helpers.assert_eq(decoded("Pz8/"), "???")
	end)

	helpers.it("cancels on a value that is not a Base64 text", function()
		for _, value in ipairs({
			"ab=c", "a=bcdefg", "aGVsbG8==", "!!!!",
			-- a NUL byte, then a byte that is not UTF-8
			"AA==", "/w==",
		}) do
			World.cancels("{clipboard|base64_decode}", "bad_base64", value)
		end
	end)
end)

helpers.describe("json_escape (hotstring-templates)", function()
	helpers.it("writes each escape the short way and adds no quotes", function()
		helpers.assert_eq(World.typed("{clipboard|json_escape}", "a\"b\\c"), "a\\\"b\\\\c")
		helpers.assert_eq(World.typed("{clipboard|json_escape}", "\b\f\n\r\t"), "\\b\\f\\n\\r\\t")
	end)

	helpers.it("writes another control character as a code and keeps spaces", function()
		helpers.assert_eq(World.typed("{clipboard|json_escape}", "a \1!"), "a \\u0001!")
	end)
end)

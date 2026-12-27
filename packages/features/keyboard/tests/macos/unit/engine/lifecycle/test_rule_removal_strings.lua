--- tests/unit/keyboard/engine/lifecycle/test_rule_removal_strings.lua

--- ==============================================================================
--- MODULE: Rule Removal, Strings of karabiner.json
--- DESCRIPTION:
--- The removal reads the user's own file byte by byte. A string it cannot prove
--- is refused by position and leaves the file as it was; a string it can read is
--- compared decoded, so an escaped member name is neither missed nor confused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.rule_removal_fixture")

-- The string under test opens at byte 6, so its first character is byte 7.
local OPENING = '{"k":"'

--- Checks one table of malformed strings.
--- @param cases table Rows of { text after the opening quote, expected refusal }.
local function assert_refusals(cases)
	for _, case in ipairs(cases) do
		helpers.assert_eq(Fixture.refusal(OPENING .. case[1]), "invalid JSON at byte " .. case[2])
	end
end

helpers.describe("Rule removal refuses a string it cannot read", function()
	helpers.it("names where an unterminated string ends", function()
		assert_refusals({
			{ "", "7: unterminated string" },
			{ "abc", "10: unterminated string" },
			{ "\\n", "9: unterminated string" },
		})
	end)

	helpers.it("names a raw control character, first or after other text", function()
		assert_refusals({
			{ '\1"}', "7: control character in string" },
			{ 'ab\nc"}', "9: control character in string" },
			{ 'a\31"}', "8: control character in string" },
		})
	end)

	helpers.it("names an escape JSON does not have", function()
		assert_refusals({
			{ '\\x"}', "7: invalid escape" },
			{ 'a\\', "8: invalid escape" },
			{ '\\u12G4"}', "7: invalid \\u escape" },
			{ 'a\\u00', "8: invalid \\u escape" },
		})
	end)

	helpers.it("names a surrogate without its other half", function()
		assert_refusals({
			{ '\\uD800"}', "13: unpaired surrogate" },
			{ '\\uD800\\n"}', "13: unpaired surrogate" },
			{ '\\uDBFF\\uDBFF"}', "13: unpaired surrogate" },
			{ '\\uD800\\uE000"}', "13: unpaired surrogate" },
			{ '\\uDC00"}', "13: unpaired surrogate" },
			{ '\\uDFFF"}', "13: unpaired surrogate" },
			{ '\\uDC00\\uDC00"}', "13: unpaired surrogate" },
		})
	end)
end)

--- Resolves escaped ASCII characters as the native decoder does; the test
--- decoder keeps « \\uXXXX » as text.
--- @param text string JSON source.
--- @param real function The test decoder.
--- @return any value
local function decode_escaped_names(text, real)
	return real((text:gsub("\\u00(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)))
end

helpers.describe("Rule removal reads every valid string", function()
	helpers.it("accepts each edge of the surrogate ranges and keeps its bytes", function()
		for _, text in ipairs({
			"\\uD800\\uDC00", "\\uD800\\uDFFF", "\\uDBFF\\uDC00", "\\uDBFF\\uDFFF",
			"\\uD7FF", "\\uE000", "\\uFFFF", "a\\uD83D\\uDE00b", "a b", "\127é",
		}) do
			local member = '"k":"' .. text .. '",'
			Fixture.accept(Fixture.document(Fixture.MANAGED, member), Fixture.document("", member), 1)
		end
	end)

	helpers.it("finds the rules behind an escaped member name", function()
		for _, name in ipairs({
			"\\u0070rofiles", "pro\\u0066iles", "profile\\u0073", "pro\\u0066\\u0069les",
		}) do
			local opening = '{"' .. name .. '":[{"complex_modifications":{"rules":['
			Fixture.accept(opening .. Fixture.MANAGED .. "]}}]}", opening .. "]}}]}", 1,
				{ decode = decode_escaped_names })
		end
	end)

	helpers.it("never takes a name holding an escaped character for a structural one", function()
		for _, escape in ipairs({ '"', "\\", "/", "b", "f", "n", "r", "t" }) do
			for _, name in ipairs({
				"\\" .. escape .. "profiles", "pro\\" .. escape .. "files", "profiles\\" .. escape,
			}) do
				local member = '"' .. name .. '":0,'
				Fixture.accept(Fixture.document(Fixture.MANAGED, member), Fixture.document("", member), 1)
			end
		end
	end)
end)

--- tests/unit/hotstrings/engine/dynamic/personal_info/test_personal_tag_names.lua

--- ==============================================================================
--- MODULE: Personal Named Tags
--- DESCRIPTION:
--- Which @-tag names one field, and how a tag letter's case shapes the value.
--- ==============================================================================

local helpers = require("tests.helpers")
local Tags = require("hotstrings.engine.personal_info.tags")

helpers.describe("personal named tags", function()
	helpers.it("names one field per tag, under the section of the @-tags", function()
		local expected = { bic = "bic", cb = "credit_card", cc = "credit_card", iban = "iban", rib = "iban",
			ss = "social_security_number", tel = "phone_number", ["tél"] = "phone_number" }
		for tag, field in pairs(expected) do helpers.assert_eq(Tags.field(tag), field, tag) end
		local count = 0
		for _ in pairs(Tags.FIELDS) do count = count + 1 end
		helpers.assert_eq(count, 8)
		helpers.assert_eq(Tags.SECTION, "personal_info")
	end)

	helpers.it("names the field whatever the case of the tag", function()
		helpers.assert_eq(Tags.field("IBAN"), "iban")
		helpers.assert_eq(Tags.field("TÉL"), "phone_number")
		helpers.assert_eq(Tags.field("Ss"), "social_security_number")
	end)

	helpers.it("answers nothing for another tag", function()
		for _, tag in ipairs({ "", "n", "ibans", "iba", "\255" }) do helpers.assert_nil(Tags.field(tag)) end
		helpers.assert_nil(Tags.field(nil))
		helpers.assert_nil(Tags.field(12))
	end)

	helpers.it("asks for capitals only for a cased letter typed in capitals", function()
		for _, letter in ipairs({ "N", "É" }) do helpers.assert_eq(Tags.letter_is_upper(letter), true, letter) end
		for _, letter in ipairs({ "n", "é", "1", "@", "" }) do
			helpers.assert_eq(Tags.letter_is_upper(letter), false, letter)
		end
		helpers.assert_eq(Tags.letter_is_upper(nil), false)
		helpers.assert_eq(Tags.letter_is_upper(7), false)
	end)

	helpers.it("types the value in capitals for a capital letter", function()
		helpers.assert_eq(Tags.cased_value("P", "Prénom"), "PRÉNOM")
		helpers.assert_eq(Tags.cased_value("p", "Prénom"), "Prénom")
		helpers.assert_eq(Tags.cased_value("1", "Prénom"), "Prénom")
	end)
end)

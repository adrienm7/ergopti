--- tests/unit/hotstrings/engine/catalogue/test_config_schema.lua

--- ==============================================================================
--- MODULE: Hotstrings Config Schema
--- DESCRIPTION:
--- Which identifiers, colors, delays and strings the override file accepts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Schema = require("hotstrings.engine.catalogue.config_schema")

helpers.describe("override schema", function()
	helpers.it("folds bare categories and extension ids to their key, refusing others", function()
		helpers.assert_eq(Schema.normalize_category("Rolls"), "rolls")
		helpers.assert_eq(Schema.normalize_category("EXT.Demo-1"), "ext.demo-1")
		for _, bad in ipairs({ "", "a b", "a.b", "ext.", "ext.a.b", 3 }) do
			helpers.assert_nil(Schema.normalize_category(bad))
			helpers.assert_eq(Schema.is_category(bad), false)
		end
		helpers.assert_eq(Schema.is_category("Rolls"), true)
		helpers.assert_eq(Schema.is_category(nil), false)
	end)

	helpers.it("accepts an absent or bare section", function()
		helpers.assert_eq(Schema.normalize_section("Caps_1-b"), "caps_1-b")
		helpers.assert_eq(Schema.is_section(nil), true)
		helpers.assert_eq(Schema.is_section("sfb"), true)
		for _, bad in ipairs({ "", "a b", "a.b", "é", false }) do
			helpers.assert_eq(Schema.is_section(bad), false)
			helpers.assert_nil(Schema.normalize_section(bad))
		end
	end)

	helpers.it("accepts only a hashed hexadecimal color", function()
		for _, good in ipairs({ "#abc", "#abcd", "#A1b2C3", "#11223344" }) do
			helpers.assert_eq(Schema.is_color(good), true, good)
		end
		for _, bad in ipairs({ "abc", "abcdef", "#ab", "#abcde", "#ggg", "", "x#abc" }) do
			helpers.assert_eq(Schema.is_color(bad), false, bad)
		end
		helpers.assert_eq(Schema.is_color(nil), false)
		helpers.assert_eq(Schema.is_color(123), false)
	end)

	helpers.it("accepts a delay that is finite and not negative, and any finite offset", function()
		helpers.assert_eq(Schema.is_delay(0), true)
		helpers.assert_eq(Schema.is_delay(0.5), true)
		helpers.assert_eq(Schema.is_delay(-0.1), false)
		helpers.assert_eq(Schema.is_delay("1"), false)
		helpers.assert_eq(Schema.is_delay(math.huge), false)
		helpers.assert_eq(Schema.is_delay_offset(-0.5), true)
		helpers.assert_eq(Schema.is_delay_offset(math.huge), false)
		helpers.assert_eq(Schema.is_delay_offset(0 / 0), false)
		helpers.assert_eq(Schema.is_delay_offset("0"), false)
	end)

	helpers.it("writes a string as a quoted TOML literal", function()
		helpers.assert_eq(Schema.encode_basic_string("#abc"), '"#abc"')
		helpers.assert_eq(Schema.encode_basic_string('a"b\\c'), '"a\\"b\\\\c"')
		helpers.assert_eq(Schema.encode_basic_string(""), '""')
		helpers.assert_nil(Schema.encode_basic_string(1))
		helpers.assert_nil(Schema.encode_basic_string(nil))
	end)
end)

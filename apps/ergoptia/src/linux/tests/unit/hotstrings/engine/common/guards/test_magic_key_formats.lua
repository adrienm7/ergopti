--- tests/unit/hotstrings/engine/common/guards/test_magic_key_formats.lua

--- ==============================================================================
--- MODULE: Magic Key Display Formats
--- DESCRIPTION:
--- The display format may put the configured character first, and the marker
--- is a literal character whatever it means in a Lua pattern.
--- ==============================================================================

local helpers = require("tests.helpers")
local MagicKey = require("hotstrings.engine.magic_key_rules")

local function rules(marker, display_format)
	return MagicKey.new({ marker = marker, display_format = display_format,
		layout_families = {}, literal_marker_keys = {} })
end

helpers.describe("common magic key: display formats", function()
	helpers.it("accepts a format that starts with the character", function()
		helpers.assert_eq(rules("★", "{char} !"):display("x"), "x !")
	end)

	helpers.it("replaces only the marker itself", function()
		helpers.assert_eq(rules(".", ". ({char})"):display_text("ab. c", "x"), "ab. (x) c")
	end)

	helpers.it("says that the configured character is missing", function()
		local ok, err = pcall(rules("★", "{char}").display, rules("★", "{char}"), "")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "magic_key: the configured character is missing")
	end)
end)

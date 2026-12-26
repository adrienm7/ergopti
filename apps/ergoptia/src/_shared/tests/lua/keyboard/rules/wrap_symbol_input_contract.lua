--- _shared/tests/lua/keyboard/rules/wrap_symbol_input_contract.lua

--- ==============================================================================
--- MODULE: Wrap Symbol Input Contract
--- DESCRIPTION:
--- What the « add a wrap symbol » dialog accepts
--- (keyboard/engine/wrap_symbol_input): one user-perceived character, however
--- many code points it takes, and no control character.
--- ==============================================================================

local M = {}

-- The first and last code point of each range that extends a character.
local EXTENDERS = {
	{ 0x0300, 0x036F }, { 0x1AB0, 0x1AFF }, { 0x1DC0, 0x1DFF }, { 0x20D0, 0x20FF },
	{ 0xFE00, 0xFE0F }, { 0xFE20, 0xFE2F }, { 0x1F3FB, 0x1F3FF }, { 0xE0020, 0xE007F },
	{ 0xE0100, 0xE01EF },
}
local JOINER = 0x200D
local RI_FIRST, RI_LAST = 0x1F1E6, 0x1F1FF

local function register_counting(helpers, Input, char)
	helpers.it("keeps every extender with the character before it, and nothing beside them", function()
		for _, range in ipairs(EXTENDERS) do
			for _, code in ipairs(range) do
				helpers.assert_eq(Input.count("a" .. char(code)), 1, string.format("U+%04X extends", code))
			end
			for _, code in ipairs({ range[1] - 1, range[2] + 1 }) do
				helpers.assert_eq(Input.count("a" .. char(code)), 2, string.format("U+%04X does not", code))
			end
		end
		helpers.assert_eq(Input.count("a" .. char(JOINER) .. "b"), 1, "a joiner takes both sides")
		helpers.assert_eq(Input.count("\r\n"), 1)
		helpers.assert_eq(Input.count("\n\r"), 2)
		helpers.assert_eq(Input.count("\ra"), 2)
		helpers.assert_eq(Input.count("a\n"), 2)
		helpers.assert_eq(Input.count(""), 0)
	end)

	helpers.it("counts a flag as two regional indicators and no more", function()
		for _, code in ipairs({ RI_FIRST, RI_LAST }) do
			local ri = char(code)
			helpers.assert_eq(Input.count(ri .. ri), 1)
			helpers.assert_eq(Input.count(ri .. ri .. ri), 2)
			helpers.assert_eq(Input.count(ri .. ri .. ri .. ri), 2)
			helpers.assert_eq(Input.count(ri .. "a"), 2)
			helpers.assert_eq(Input.count("a" .. ri), 2)
		end
		helpers.assert_eq(Input.count(char(RI_FIRST - 1) .. char(RI_FIRST - 1)), 2, "below the range is no flag")
		helpers.assert_eq(Input.count(char(RI_LAST + 1) .. char(RI_LAST + 1)), 2, "above it neither")
	end)

	helpers.it("pairs a regional indicator a joiner took with the next, as the Windows rule does", function()
		local ri = char(RI_FIRST)
		helpers.assert_eq(Input.count("a" .. char(JOINER) .. ri .. ri), 1)
	end)

	helpers.it("counts nothing that is no text", function()
		helpers.assert_nil(Input.count(nil))
		helpers.assert_nil(Input.count(12))
		helpers.assert_nil(Input.count("\255\254"))
	end)
end

local function register_acceptance(helpers, Input, char)
	helpers.it("refuses control characters and takes their neighbours", function()
		for _, code in ipairs({ 0x00, 0x09, 0x1F, 0x7F, 0x85, 0x9F }) do
			helpers.assert_eq(Input.is_symbol(char(code)), false, string.format("U+%04X", code))
		end
		for _, code in ipairs({ 0x20, 0x21, 0x7E, 0xA0, 0x2014 }) do
			helpers.assert_eq(Input.is_symbol(char(code)), true, string.format("U+%04X", code))
		end
		helpers.assert_eq(Input.is_symbol("\r\n"), false, "one character, but a control one")
		helpers.assert_eq(Input.is_symbol("ab"), false)
		helpers.assert_eq(Input.is_symbol(""), false)
	end)

	helpers.it("accepts an empty answer only for an optional closing symbol", function()
		helpers.assert_eq(Input.accepts("", true), true)
		helpers.assert_eq(Input.accepts("", false), false)
		helpers.assert_eq(Input.accepts("«", false), true)
		helpers.assert_eq(Input.accepts("«", true), true)
		helpers.assert_eq(Input.accepts("ab", true), false)
		helpers.assert_eq(Input.accepts(nil, true), false)
	end)
end

--- Registers the input checks.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	local Input = require("keyboard.engine.wrap_symbol_input")
	local char = require("core.lifecycle.engine.compat.utf8").char
	helpers.describe("wrap symbol input (shared-wrap-symbol-input)", function()
		register_counting(helpers, Input, char)
		register_acceptance(helpers, Input, char)
	end)
end

return M

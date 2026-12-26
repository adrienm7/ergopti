--- tests/unit/keyboard/common/test_keyboard_rules.lua

--- ==============================================================================
--- MODULE: Shared Keyboard Rules (macOS)
--- DESCRIPTION:
--- Registers the contracts of the keyboard rules both Lua drivers share.
--- ==============================================================================

local helpers = require("tests.helpers")

for _, name in ipairs({ "chord", "multi_tap", "wrap_symbol_input", "wrap_pair", "script_chords", "small_rules",
	"caps_word_policy", "keyboard_map_builder" }) do
	require("tests.lua.keyboard.rules." .. name .. "_contract").register(helpers)
end

return true

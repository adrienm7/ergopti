--- tests/unit/keyboard/engine/config/test_keyboard_names.lua

--- ==============================================================================
--- MODULE: Keyboards Set Apart, Edges (macOS registration)
--- DESCRIPTION:
--- Runs the shared contract tap_hold_keyboard_names_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.tap_hold_keyboard_names_contract").register(require("tests.helpers"), "macos")

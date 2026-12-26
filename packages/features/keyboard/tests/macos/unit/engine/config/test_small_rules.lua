--- tests/unit/keyboard/engine/config/test_small_rules.lua

--- ==============================================================================
--- MODULE: Tap-Hold Small Rules (macOS registration)
--- DESCRIPTION:
--- Runs the shared contract tap_hold_small_rules_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.tap_hold_small_rules_contract").register(require("tests.helpers"), "macos")

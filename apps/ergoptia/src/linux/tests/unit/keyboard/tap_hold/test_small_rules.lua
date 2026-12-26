--- tests/unit/keyboard/tap_hold/test_small_rules.lua

--- ==============================================================================
--- MODULE: Tap-Hold Small Rules (Linux registration)
--- DESCRIPTION:
--- Runs the shared contract tap_hold_small_rules_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.tap_hold_small_rules_contract").register(require("tests.helpers"), "linux")

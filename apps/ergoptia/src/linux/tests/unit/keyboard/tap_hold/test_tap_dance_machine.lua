--- tests/unit/keyboard/tap_hold/test_tap_dance_machine.lua

--- ==============================================================================
--- MODULE: Tap-Dance Machine (Linux registration)
--- DESCRIPTION:
--- Runs the shared contract tap_dance_machine_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.tap_dance_machine_contract").register(require("tests.helpers"), "linux")

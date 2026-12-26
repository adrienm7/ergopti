--- tests/unit/keyboard/engine/config/test_tap_dance_machine.lua

--- ==============================================================================
--- MODULE: Tap-Dance Machine (macOS registration)
--- DESCRIPTION:
--- Runs the shared contract tap_dance_machine_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.tap_dance_machine_contract").register(require("tests.helpers"), "macos")

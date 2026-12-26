--- tests/unit/keyboard/engine/config/test_copy_report.lua

--- ==============================================================================
--- MODULE: Copy Check Report and Ports (macOS registration)
--- DESCRIPTION:
--- Runs the shared contract tap_hold_copy_report_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.tap_hold_copy_report_contract").register(require("tests.helpers"), "macos")

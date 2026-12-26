--- tests/unit/keyboard/tap_hold/test_copy_report.lua

--- ==============================================================================
--- MODULE: Copy Check Report and Ports (Linux registration)
--- DESCRIPTION:
--- Runs the shared contract tap_hold_copy_report_contract in this suite.
--- ==============================================================================

require("tests.lua.keyboard.tap_hold_copy_report_contract").register(require("tests.helpers"), "linux")

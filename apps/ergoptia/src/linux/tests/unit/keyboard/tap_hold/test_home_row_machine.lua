--- tests/unit/keyboard/tap_hold/test_home_row_machine.lua

--- ==============================================================================
--- MODULE: Home Row Machine (Linux registration)
--- DESCRIPTION:
--- Runs the shared contract of tap_hold.engine.home_row in this suite.
--- ==============================================================================

require("tests.lua.keyboard.home_row_machine_contract").register(require("tests.helpers"), "linux")

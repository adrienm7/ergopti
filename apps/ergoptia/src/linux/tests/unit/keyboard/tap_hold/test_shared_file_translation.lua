--- tests/unit/keyboard/tap_hold/test_shared_file_translation.lua

--- ==============================================================================
--- MODULE: Shared Tap-Hold File Translation (Linux registration)
--- DESCRIPTION:
--- Runs the two shared contracts of tap_hold.engine.shared_file in this driver's
--- suite, so both interpreters judge the translation.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.keyboard.tap_hold_translation_reading_contract").register(helpers)
require("tests.lua.keyboard.tap_hold_translation_writing_contract").register(helpers)

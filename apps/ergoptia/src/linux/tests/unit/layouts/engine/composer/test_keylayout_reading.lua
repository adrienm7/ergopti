--- tests/unit/layouts/engine/composer/test_keylayout_reading.lua

--- ==============================================================================
--- MODULE: Keylayout Reading Rules
--- DESCRIPTION:
--- Runs the precedence and refusal contract of the .keylayout reader
--- this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout_reading_contract").register(helpers)

--- tests/unit/layouts/engine/composer/keylayout/test_keylayout_reading.lua

--- ==============================================================================
--- MODULE: Keylayout Reading Rules
--- DESCRIPTION:
--- Runs the precedence and refusal contract of the .keylayout reader
--- this driver and Linux share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout.keylayout_reading_contract").register(helpers)

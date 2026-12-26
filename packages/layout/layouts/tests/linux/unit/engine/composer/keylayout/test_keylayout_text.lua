--- tests/unit/layouts/engine/composer/keylayout/test_keylayout_text.lua

--- ==============================================================================
--- MODULE: Keylayout Text Helpers
--- DESCRIPTION:
--- Runs the tag, comment and element-position contract of the .keylayout reader
--- this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout.keylayout_text_contract").register(helpers)

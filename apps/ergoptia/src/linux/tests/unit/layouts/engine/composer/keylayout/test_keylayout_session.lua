--- tests/unit/layouts/engine/composer/keylayout/test_keylayout_session.lua

--- ==============================================================================
--- MODULE: Shared Keylayout Session
--- DESCRIPTION:
--- Runs the key-press decision contract of the layout emulation
--- this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout.keylayout_session_contract").register(helpers)

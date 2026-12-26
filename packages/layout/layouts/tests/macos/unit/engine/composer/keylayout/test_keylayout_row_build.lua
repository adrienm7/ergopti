--- tests/unit/layouts/engine/composer/keylayout/test_keylayout_row_build.lua

--- ==============================================================================
--- MODULE: Shared Keylayout Row Build
--- DESCRIPTION:
--- Runs the contract of the number-row rewrite of a .keylayout
--- this driver and Linux share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout.keylayout_row_build_contract").register(helpers)

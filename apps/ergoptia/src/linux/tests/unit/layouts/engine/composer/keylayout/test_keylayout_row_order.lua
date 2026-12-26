--- tests/unit/layouts/engine/composer/keylayout/test_keylayout_row_order.lua

--- ==============================================================================
--- MODULE: Shared Keylayout Row Order
--- DESCRIPTION:
--- Runs the contract of the keyMap copies the number-row rewrite writes,
--- which this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout.keylayout_row_order_contract").register(helpers)

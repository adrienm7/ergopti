--- tests/unit/layouts/engine/composer/keylayout/test_keylayout_row_cells.lua

--- ==============================================================================
--- MODULE: Shared Keylayout Row Cells
--- DESCRIPTION:
--- Runs the number-row cell, key code and naming contract
--- this driver and Linux share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout.keylayout_row_cells_contract").register(helpers)

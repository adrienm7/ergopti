--- tests/unit/layouts/engine/composer/keylayout/test_emulation_level_cells.lua

--- ==============================================================================
--- MODULE: Shared Emulation Level Cells
--- DESCRIPTION:
--- Runs the keyboard-map level contract of the layout emulation
--- this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout.emulation_level_cells_contract").register(helpers)

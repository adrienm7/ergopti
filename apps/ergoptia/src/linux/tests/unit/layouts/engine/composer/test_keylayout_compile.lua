--- tests/unit/layouts/engine/composer/test_keylayout_compile.lua

--- ==============================================================================
--- MODULE: Shared Keylayout Compilation
--- DESCRIPTION:
--- Runs the compilation contract of the layout emulation
--- this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout_compile_contract").register(helpers)

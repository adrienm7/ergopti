--- tests/unit/layouts/engine/composer/sources/test_source_emulation_table.lua

--- ==============================================================================
--- MODULE: Shared Layout Source Emulation Table
--- DESCRIPTION:
--- Holds the table of the layout source emulation engine to the
--- contract this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.sources.source_emulation_table_contract").register(helpers)

--- tests/unit/layouts/engine/composer/test_source_export.lua

--- ==============================================================================
--- MODULE: Shared Layout Source Export
--- DESCRIPTION:
--- Holds the conversion behind the layout editor's XKB and KLC exports to the
--- contract this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.source_export_contract").register(helpers)

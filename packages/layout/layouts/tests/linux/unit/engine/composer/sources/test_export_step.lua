--- tests/unit/layouts/engine/composer/sources/test_export_step.lua

--- ==============================================================================
--- MODULE: Shared Layout Editor Export Step
--- DESCRIPTION:
--- Holds the export step of the layout editor's XKB and KLC downloads to the
--- contract this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.sources.export_step_contract").register(helpers, require("core.fs.engine.paths").shared)

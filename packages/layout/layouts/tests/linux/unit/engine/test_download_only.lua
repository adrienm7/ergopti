--- tests/unit/layouts/engine/test_download_only.lua

--- ==============================================================================
--- MODULE: Download-Only Layouts
--- DESCRIPTION:
--- Replays the shared contract of the layouts the app lists but never ships
--- against the menu and the composer this driver runs.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.download_only_contract").register(helpers, require("core.fs.engine.paths").shared)

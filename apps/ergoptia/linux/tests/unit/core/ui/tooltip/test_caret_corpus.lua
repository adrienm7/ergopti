--- tests/unit/core/ui/tooltip/test_caret_corpus.lua

--- ==============================================================================
--- MODULE: Tooltip Caret Geometry Corpus (Linux)
--- DESCRIPTION:
--- Replays the shared caret vectors against the module the preview's AT-SPI
--- caret rung uses; macOS and Windows replay the same vectors.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.core_ui.tooltip_caret_contract").register(helpers, require("core.fs.engine.paths").shared)

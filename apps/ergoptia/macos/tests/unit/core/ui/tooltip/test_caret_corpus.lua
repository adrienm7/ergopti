--- tests/unit/core/ui/tooltip/test_caret_corpus.lua

--- ==============================================================================
--- MODULE: Tooltip Caret Geometry Corpus (macOS)
--- DESCRIPTION:
--- Replays the shared caret vectors against the module the renderer's caret
--- resolution uses; Linux and Windows replay the same vectors.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.core_ui.tooltip_caret_contract").register(helpers, helpers.shared)

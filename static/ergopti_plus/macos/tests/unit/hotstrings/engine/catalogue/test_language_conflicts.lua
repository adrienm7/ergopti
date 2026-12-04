--- tests/unit/hotstrings/engine/catalogue/test_language_conflicts.lua

--- ==============================================================================
--- MODULE: Shared Hotstring Language Conflicts
--- DESCRIPTION:
--- Replays the shared « Je tape aussi en » vectors against the rule this driver
--- and Linux share; Windows replays the same vectors.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.hotstrings.language_conflicts_contract").register(helpers, helpers.shared)

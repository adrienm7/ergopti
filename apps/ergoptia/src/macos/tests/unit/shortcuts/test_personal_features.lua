--- tests/unit/shortcuts/test_personal_features.lua

--- ==============================================================================
--- MODULE: Personal Features Registry (macOS)
--- DESCRIPTION:
--- Replays the shared personal-features contract on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.personal_features_contract").register(helpers)

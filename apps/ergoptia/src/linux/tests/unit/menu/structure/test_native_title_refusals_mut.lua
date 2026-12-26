--- tests/unit/menu/structure/test_native_title_refusals_mut.lua

--- ==============================================================================
--- MODULE: Declared Native Title Refusals
--- DESCRIPTION:
--- Replays the shared native title refusals against this driver's platform tag.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu.native_title_refusals_contract").register(helpers, "linux")

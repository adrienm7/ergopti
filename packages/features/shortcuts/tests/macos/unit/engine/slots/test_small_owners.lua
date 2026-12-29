--- tests/unit/shortcuts/engine/slots/test_small_owners.lua

--- ==============================================================================
--- MODULE: Small owners Test (macOS driver)
--- DESCRIPTION:
--- Replays _shared/tests/lua/shortcuts/small_owners_contract.lua on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.small_owners_contract").register(helpers)

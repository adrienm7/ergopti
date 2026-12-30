--- tests/unit/shortcuts/slots/test_small_owners.lua

--- ==============================================================================
--- MODULE: Small owners Test (Linux driver)
--- DESCRIPTION:
--- Replays _shared/tests/lua/shortcuts/small_owners_contract.lua on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.small_owners_contract").register(helpers)

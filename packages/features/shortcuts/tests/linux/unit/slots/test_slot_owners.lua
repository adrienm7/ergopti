--- tests/unit/shortcuts/slots/test_slot_owners.lua

--- ==============================================================================
--- MODULE: Slot owners Test (Linux driver)
--- DESCRIPTION:
--- Replays common/tests/lua/shortcuts/slot_owners_contract.lua on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.slot_owners_contract").register(helpers)

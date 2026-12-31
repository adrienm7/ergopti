--- tests/unit/shortcuts/engine/slots/test_slot_identity.lua

--- ==============================================================================
--- MODULE: Slot identity Test (macOS driver)
--- DESCRIPTION:
--- Replays common/tests/lua/shortcuts/slot_identity_contract.lua on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.slot_identity_contract").register(helpers)

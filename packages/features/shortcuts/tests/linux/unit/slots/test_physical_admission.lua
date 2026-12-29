--- tests/unit/shortcuts/slots/test_physical_admission.lua

--- ==============================================================================
--- MODULE: Physical admission Test (Linux driver)
--- DESCRIPTION:
--- Replays _shared/tests/lua/shortcuts/physical_admission_contract.lua on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.shortcuts.physical_admission_contract").register(helpers)

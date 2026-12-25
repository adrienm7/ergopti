--- tests/unit/diagnostics/engine/test_private_label_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Private Label Behaviour Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/private_label_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.private_label_behaviour_contract")(helpers)

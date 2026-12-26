--- tests/unit/diagnostics/engine/test_test_progress_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Test Progress Behaviour Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/test_progress_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.test_progress_behaviour_contract")(helpers)

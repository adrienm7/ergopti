--- tests/unit/diagnostics/engine/healthcheck/test_share_refusals_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostic Sharing Near Misses Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_share/refusals_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_share.refusals_behaviour_contract")(helpers)

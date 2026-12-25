--- tests/unit/diagnostics/engine/healthcheck/test_cleanup_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostic cleanup receipts Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_cleanup_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_cleanup_behaviour_contract")(helpers)

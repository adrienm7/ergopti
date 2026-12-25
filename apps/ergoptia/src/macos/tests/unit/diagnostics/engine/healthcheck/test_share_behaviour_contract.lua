--- tests/unit/diagnostics/engine/healthcheck/test_share_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Closed diagnostic sharing, rule by rule Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_share_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_share_behaviour_contract")(helpers)

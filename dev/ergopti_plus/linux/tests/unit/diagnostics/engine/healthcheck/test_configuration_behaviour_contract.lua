--- tests/unit/diagnostics/engine/healthcheck/test_configuration_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostics configuration reducer, boundaries Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_configuration_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_configuration_behaviour_contract")(helpers)

--- tests/unit/diagnostics/engine/healthcheck/test_unavailable_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostics feature availability Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_unavailable_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_unavailable_behaviour_contract")(helpers)

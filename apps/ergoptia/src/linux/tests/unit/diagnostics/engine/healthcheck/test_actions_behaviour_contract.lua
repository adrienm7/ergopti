--- tests/unit/diagnostics/engine/healthcheck/test_actions_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostics page actions, boundaries and refusals Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_actions_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_actions_behaviour_contract")(helpers)

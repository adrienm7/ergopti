--- tests/unit/diagnostics/engine/test_engine_survivors_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostic Engine Edges Behaviour Contract
--- DESCRIPTION:
--- Runs the shared contract
--- _shared/tests/lua/diagnostics/healthcheck_share/edges_behaviour_contract.lua on
--- this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_share.edges_behaviour_contract")(helpers)

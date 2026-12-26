--- tests/unit/diagnostics/engine/test_engine_edges_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostics Engine Edges (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/engine_edges_behaviour_contract.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.engine_edges_behaviour_contract")(helpers, helpers.driver_root() .. "/../_shared")

--- tests/unit/diagnostics/engine/healthcheck/test_snapshot_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostics snapshot logic Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/healthcheck_snapshot_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.healthcheck_snapshot_behaviour_contract")(helpers, helpers.shared(""))

--- tests/unit/diagnostics/engine/test_snapshot_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Boot diagnostic snapshot, boundaries Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/snapshot_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.snapshot_behaviour_contract")(helpers)

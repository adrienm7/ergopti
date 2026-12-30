--- tests/unit/diagnostics/engine/test_day_log_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Day Log Attachment Behaviour Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/day_log_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.day_log_behaviour_contract")(helpers, helpers.driver_root() .. "/../_shared")

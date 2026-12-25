--- tests/unit/diagnostics/engine/field_run/test_in_app_behaviour_contract.lua

--- ==============================================================================
--- MODULE: In-App Field Run Behaviour Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/field_run_in_app_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.field_run_in_app_behaviour_contract")(helpers)

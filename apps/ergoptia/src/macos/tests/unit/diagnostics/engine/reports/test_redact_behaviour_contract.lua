--- tests/unit/diagnostics/engine/reports/test_redact_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostics Redaction Behaviour Contract (macOS)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/redact_behaviour_contract.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.redact_behaviour_contract")(helpers)

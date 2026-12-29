--- tests/unit/diagnostics/engine/reports/test_redact_sent_secrets.lua

--- ==============================================================================
--- MODULE: Sent Secrets Masking Contract (Linux)
--- DESCRIPTION:
--- Runs the shared contract _shared/tests/lua/diagnostics/redaction/redact_sent_secrets.lua
--- on this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics.redaction.redact_sent_secrets")(helpers, function(path)
	local file = assert(io.open(helpers.driver_root() .. "/../_shared/" .. path, "r"))
	local text = file:read("*a")
	file:close()
	return text
end)

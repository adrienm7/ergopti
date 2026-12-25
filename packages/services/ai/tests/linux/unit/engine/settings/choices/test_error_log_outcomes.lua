--- tests/unit/ai/engine/settings/choices/test_error_log_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Error Diagnostics Outcomes (Linux)
--- DESCRIPTION:
--- Pins the closed vocabulary a backend failure may print: an HTTP status, one
--- of the fixed local outcomes, or the generic text. Nothing else leaks.
--- ==============================================================================

local helpers = require("tests.helpers")
local ErrorLog = helpers.load_module("ai.engine.settings.error_log")

local CASES = {
	{ "HTTP 401: the key sk-secret is wrong", "HTTP 401" },
	{ "HTTP 503", "HTTP 503" },
	{ "cancelled", "cancelled" },
	{ "empty reply", "empty reply" },
	{ "HTTP transport unavailable", "HTTP transport unavailable" },
	{ "request could not be encoded", "request could not be encoded" },
	{ "HTTP 40: short", "details withheld" },
	{ "HTTP 4011", "details withheld" },
	{ "HTTP 401 secret", "details withheld" },
	{ "secret HTTP 401: x", "details withheld" },
	{ "secret HTTP 401", "details withheld" },
	{ "cancelled by sk-secret", "details withheld" },
	{ "", "details withheld" },
}

helpers.describe("LLM error diagnostics", function()
	for _, case in ipairs(CASES) do
		helpers.it("describes " .. string.format("%q", case[1]), function()
			helpers.assert_eq(ErrorLog.describe(case[1]), case[2])
		end)
	end

	helpers.it("withholds every non-text reason", function()
		helpers.assert_eq(ErrorLog.describe(nil), "details withheld")
		helpers.assert_eq(ErrorLog.describe(401), "details withheld")
		helpers.assert_eq(ErrorLog.describe({ "HTTP 401" }), "details withheld")
	end)
end)

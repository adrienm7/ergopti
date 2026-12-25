--- _shared/tests/lua/ai/policy/failure_class_behaviour_contract.lua

--- ==============================================================================
--- MODULE: LLM Failure Classification Behaviour Contract
--- DESCRIPTION:
--- States which failed prediction calls are a refused credential, so that the
--- retry policy skips them: HTTP 401 and 403, the drivers' local credential
--- reasons, and each phrase a provider uses for a bad or missing key.
--- ==============================================================================

local M = {}
local FailureClass = require("ai.engine.policy.failure_class")

-- One provider sentence per recognised wording; each holds only its own phrase
local PHRASE_MESSAGES = {
	"Error: Invalid API key.",
	"code invalid_api_key",
	"Incorrect API key provided",
	"API key not valid.",
	"The API key is invalid.",
	"Your API key is missing.",
	"Invalid X-API-Key header",
	"invalid authentication credentials",
	"type: authentication_error",
	"Authentication failed for user",
	"401 Unauthorized",
	"Missing API key",
	"No API key was provided",
	"Invalid token.",
	"status PERMISSION_DENIED",
	"The token exchange answered HTTP 400",
}

-- { label, failure, refused }
local CASES = {
	{ "a 401 line is refused", "HTTP 401: nope", true },
	{ "a 403 line is refused", "HTTP 403", true },
	{ "a 402 line is not", "HTTP 402: payment required", false },
	{ "a 400 line is not", "HTTP 400: bad request", false },
	{ "a status must open the line", "got HTTP 403 upstream", false },
	{ "a plain message is not", "connection reset", false },
	{ "an empty string is not", "", false },
	{ "a 401 status is refused", { status = 401 }, true },
	{ "a 403 status is refused", { status = 403 }, true },
	{ "a textual 403 status is refused", { status = "403" }, true },
	{ "a 404 status is not", { status = 404 }, false },
	{ "a non-numeric status is not", { status = "denied" }, false },
	{ "no_credential is refused", { reason = "no_credential" }, true },
	{ "missing_credential is refused", { reason = "missing_credential" }, true },
	{ "invalid_credential is refused", { reason = "invalid_credential" }, true },
	{ "reason http_401 is refused", { reason = "http_401" }, true },
	{ "reason http_403 is refused", { reason = "http_403" }, true },
	{ "reason http_400 is not", { reason = "http_400" }, false },
	{ "a status reason must start with http_", { reason = "xhttp_401" }, false },
	{ "a status reason must end at the status", { reason = "http_4010" }, false },
	{ "a numeric reason is not", { reason = 401 }, false },
	{ "another reason still reads the message", { reason = "http_400", message = "invalid token" }, true },
	{ "a refused status outranks a harmless message", { status = 401, message = "ok" }, true },
	{ "another message is not", { status = 400, message = "max_tokens is too large" }, false },
	{ "a non-string message is not", { message = 401 }, false },
	{ "an empty table is not", {}, false },
	{ "a number is not", 401, false },
	{ "true is not", true, false },
	{ "false is not", false, false },
}

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("authentication failure verdict", function()
		for _, case in ipairs(CASES) do
			helpers.it(case[1], function()
				helpers.assert_eq(FailureClass.is_authentication_failure(case[2]), case[3], case[1])
			end)
		end
		helpers.it("no failure at all is not a refusal", function()
			helpers.assert_eq(FailureClass.is_authentication_failure(nil), false, "nil failure")
		end)
		helpers.it("every provider wording is refused, as a string and as a message", function()
			for _, message in ipairs(PHRASE_MESSAGES) do
				helpers.assert_eq(FailureClass.is_authentication_failure(message), true, message)
				helpers.assert_eq(FailureClass.is_authentication_failure({ status = 400, message = message }),
					true, "table: " .. message)
			end
		end)
	end)
end

return M

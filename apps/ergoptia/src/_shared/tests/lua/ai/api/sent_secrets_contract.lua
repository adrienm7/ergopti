--- _shared/tests/lua/ai/api/sent_secrets_contract.lua

--- ==============================================================================
--- MODULE: Secrets A Request Sent Contract
--- DESCRIPTION:
--- Which parts of a request _shared/ai/engine/api/sent_secrets.lua takes for
--- secrets, and how it words a refusal: the message of the provider, else the
--- error of the transport, never the key.
--- ==============================================================================

local SentSecrets = require("ai.engine.api.sent_secrets")

local M = {}

local KEY = "FAKEKEY-1234567890"

--- Reads the message a provider put in its answer.
local function message_of(body)
	return type(body) == "table" and body.message or nil
end

--- @param helpers table Driver assertions and case registration.
local function register_secrets(helpers)
	helpers.it("a known public header is no secret, whatever its case", function()
		for _, name in ipairs({ "content-type", "Content-Type", "accept", "Accept", "anthropic-version" }) do
			helpers.assert_eq(SentSecrets.of(nil, { [name] = "application/json" }), {}, name)
		end
		helpers.assert_eq(SentSecrets.mask("no application/json here", nil, { Accept = "application/json" }),
			"no application/json here")
	end)

	helpers.it("any other header is a secret, without its scheme", function()
		helpers.assert_eq(SentSecrets.of(nil, { Authorization = "Bearer " .. KEY }), { KEY })
		helpers.assert_eq(SentSecrets.of(nil, { ["x-later-key"] = KEY }), { KEY })
	end)
end

--- @param helpers table Driver assertions and case registration.
local function register_explainer(helpers)
	local explain = SentSecrets.explainer(message_of)

	helpers.it("a refusal is told in the words of the provider first", function()
		helpers.assert_eq(explain({ body = { message = "no credit" }, error = "timeout" }, KEY), "no credit")
		helpers.assert_eq(explain({ body = { message = "no credit" }, error = "timeout" }, KEY, true), "no credit")
		helpers.assert_eq(explain({ error = "timeout" }, KEY), "timeout")
	end)

	helpers.it("there is nothing to say without a message", function()
		helpers.assert_eq(explain({ error = "timeout" }, KEY, true), "")
		helpers.assert_eq(explain({}, KEY), "")
		for _, response in ipairs({ "timeout", 401, false }) do
			helpers.assert_eq(explain(response, KEY), "", tostring(response))
		end
		helpers.assert_eq(explain(nil, KEY), "")
	end)

	helpers.it("the key is masked in the words of the provider and of the transport", function()
		helpers.assert_eq(explain({ body = { message = "bad key " .. KEY } }, KEY), "bad key <secret>")
		helpers.assert_eq(explain({ error = "bad key " .. KEY }, KEY), "bad key <secret>")
	end)

	helpers.it("a request without a key hides nothing", function()
		for _, token in ipairs({ false, 1234567890 }) do
			helpers.assert_eq(explain({ error = "true, 1234567890 mutated" }, token),
				"true, 1234567890 mutated", tostring(token))
		end
		helpers.assert_eq(explain({ error = "mutated" }, nil), "mutated")
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Shared secrets a request sent", function()
		register_secrets(helpers)
		register_explainer(helpers)
	end)
end

return M

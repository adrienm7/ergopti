--- _shared/ai/engine/api/sent_secrets.lua

--- ==============================================================================
--- MODULE: Secrets A Request Sent
--- DESCRIPTION:
--- A provider may repeat a key in its refusal ("Incorrect API key provided:
--- ..."). This module reads the secrets of one request from its own address and
--- headers, and masks them in what the service answered, before that text is
--- kept in a log, a notification or a page.
---
--- FEATURES & RATIONALE:
--- 1. Read from the request itself, so an access token that replaced the stored
---    key is masked too, and no caller can name the wrong secret.
--- 2. Every header counts as a secret except the few that are known not to be:
---    a provider added later is covered without a change here.
--- 3. The masking is diagnostics/engine/reports/redact.lua mask_sent().
--- ==============================================================================

local M = {}

local Redact = require("diagnostics.engine.reports.redact")

-- The headers of a request that hold no secret, in lower case
local PUBLIC_HEADERS = { ["content-type"] = true, ["accept"] = true, ["anthropic-version"] = true }

--- The secrets of one request: its header values, an authorization scheme
--- removed, and the key of a Gemini address.
--- @param url any The request's address.
--- @param headers any The request's headers.
--- @return table secrets Array of strings.
function M.of(url, headers)
	local secrets = {}
	for name, value in pairs(type(headers) == "table" and headers or {}) do
		if not PUBLIC_HEADERS[tostring(name):lower()] then
			local text = tostring(value)
			secrets[#secrets + 1] = text:match("^%a+%s+(.+)$") or text
		end
	end
	local key = type(url) == "string" and url:match("[?&]key=([^&#]+)") or nil
	if key then
		secrets[#secrets + 1] = (key:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
	end
	return secrets
end

--- Masks in one text the secrets of the request it answers.
--- @param text string
--- @param url any The request's address.
--- @param headers any The request's headers.
--- @return string masked
function M.mask(text, url, headers)
	return Redact.mask_sent(text, M.of(url, headers))
end

--- Builds the function that words a failed response for a log or a
--- notification: the provider's own message, else the transport's error, the
--- credential of the request masked in it.
--- @param message_of function message_of(body) -> string|nil, the provider's message.
--- @return function explain explain(response, token, message_only) -> string: "" when
---   there is nothing to say; message_only leaves the transport's error out.
function M.explainer(message_of)
	return function(response, token, message_only)
		if type(response) ~= "table" then return "" end
		local text = message_of(response.body) or not message_only and response.error or ""
		return Redact.mask_sent(tostring(text), { type(token) == "string" and token or "" })
	end
end

return M

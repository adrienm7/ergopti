--- _shared/ai/engine/api/base_url.lua

--- ==============================================================================
--- MODULE: Remote Provider Base URL
--- DESCRIPTION:
--- Validates and normalizes one remote provider base URL without logging it.
--- Userinfo, query strings, fragments, whitespace, control characters and
--- backslashes are refused: each could smuggle a credential or change every
--- endpoint appended to it. A bracketed IPv6 host keeps its port apart.
---
--- FEATURES & RATIONALE:
--- 1. One boundary on both Lua drivers: the macOS and Linux remote backends
---    each carried a copy, and the copies had drifted on IPv6 zones and on
---    their refusal texts. This is the Linux copy, the one its vectors pin
---    (tests/unit/ai/engine/remote/api_remote/test_api_remote_base_url.lua).
--- 2. The reason is privacy-safe: it never quotes the URL.
--- ==============================================================================

local M = {}

--- Validates a base URL.
--- @param raw any Candidate base URL.
--- @return string|nil normalized Valid HTTP(S) base without trailing slashes.
--- @return string reason "ok", or the privacy-safe refusal reason.
function M.normalize(raw)
	if type(raw) ~= "string" or raw == "" then return nil, "base URL is empty" end
	if raw:find("[%c%s\\]") then return nil, "base URL contains whitespace, a control character or a backslash" end
	local scheme, authority, suffix = raw:match("^([%a][%w+%.%-]*)://([^/?#]+)(.*)$")
	if not scheme then return nil, "base URL must include a scheme and host" end
	scheme = scheme:lower()
	if scheme ~= "http" and scheme ~= "https" then return nil, "base URL scheme must be http or https" end
	if authority:find("@", 1, true) then return nil, "base URL must not contain userinfo" end
	if suffix:find("[?#]") then return nil, "base URL must not contain a query or fragment" end
	local host, port = authority:match("^(%[[%x:%.]+%]):(%d+)$")
	if not host then host, port = authority:match("^([^:]+):(%d+)$") end
	host = host or authority
	if not host:match("^[%w%._%-]+$") and not host:match("^%[[%x:%.]+%]$") then
		return nil, "base URL host is invalid"
	end
	if port and (tonumber(port) < 1 or tonumber(port) > 65535) then
		return nil, "base URL port is outside 1..65535"
	end
	return (scheme .. "://" .. authority .. suffix):gsub("/+$", ""), "ok"
end

return M

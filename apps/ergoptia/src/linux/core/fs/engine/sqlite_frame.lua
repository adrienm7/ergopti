--- core/fs/engine/sqlite_frame.lua

--- ==============================================================================
--- MODULE: SQLite Script Framing (Linux)
--- DESCRIPTION:
--- How a script is sent to a long-lived `sqlite3 -bail` and how its end is
--- recognised. The synchronous child of the metrics store and the flush
--- transport share it, so both refuse the same scripts and trust the same
--- acknowledgement.
---
--- FEATURES & RATIONALE:
--- 1. The acknowledgement is a `.print` of a random token drawn after the
---    script is known and absent from it: neither the script nor a stored row
---    can forge it.
--- 2. `BEGIN;` after the script fails, and so refuses it, when the script left
---    a transaction open: a process per script rolled that one back at exit.
--- ==============================================================================

local M = {}

local TOKEN_PREFIX, TOKEN_BYTES = "ERGOPTI_SQL_ACK_", 16

-- /dev/urandom, opened on the first token.
local _random = nil

--- Draws one token absent from the script. It holds letters, digits and
--- underscores only, so it can be searched as it is.
--- @param script string Complete SQL script.
--- @return string token
function M.draw_token(script)
	if not _random then
		_random = io.open("/dev/urandom", "rb")
		if not _random then error("sqlite frame: /dev/urandom could not be opened", 0) end
	end
	while true do
		local bytes = _random:read(TOKEN_BYTES)
		if type(bytes) ~= "string" or #bytes ~= TOKEN_BYTES then error("sqlite frame: /dev/urandom read failed", 0) end
		local token = TOKEN_PREFIX .. (bytes:gsub(".", function(c) return string.format("%02x", c:byte()) end))
		if not script:find(token) then return token end
	end
end

--- The bytes to send: the script, then what acknowledges it.
--- The `;` completes a final statement without one, which the end of the
--- standard input used to complete.
--- @param script string Complete SQL script.
--- @param token string Its token (draw_token).
--- @return string payload
function M.payload(script, token)
	return script .. "\n;\n.output stdout\nBEGIN;\nROLLBACK;\n.print " .. token .. "\n"
end

--- Splits the standard output of one script at its acknowledgement.
--- @param output string Bytes received since the script was sent.
--- @param token string The script's token.
--- @return string|nil body What the script printed, nil while the token has not come.
--- @return string|nil trailing Bytes after the acknowledgement, which belong to no script.
function M.split(output, token)
	local ack = token .. "\n"
	local first = output:sub(1, #ack) == ack and 1 or nil
	if not first then
		local newline = output:find("\n" .. ack)
		first = newline and newline + 1
	end
	if not first then return nil end
	return output:sub(1, first - 1), output:sub(first + #ack)
end

return M

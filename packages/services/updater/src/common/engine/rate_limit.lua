--- _shared/updater/engine/rate_limit.lua

--- ==============================================================================
--- MODULE: GitHub API Rate Limit Detail (Shared Lua)
--- DESCRIPTION:
--- Names an exhausted GitHub API rate limit for the update check on macOS and
--- Linux. Unauthenticated requests get 60 calls an hour per IP address, and the
--- update check, the changelog window and the health check all spend them, so
--- a 403 or 429 is usually that limit and not a network failure (#95).
---
--- FEATURES & RATIONALE:
--- 1. One sentence for both Lua drivers, built from the final response's
---    X-RateLimit-Remaining and X-RateLimit-Reset values as the driver read them.
--- 2. PURE Lua (LuaJIT and 5.4): no driver imports, no io and no clock.
--- ==============================================================================

local M = {}

local LocalTime = require("metrics.engine.local_time")

--- The first second of the year 10000: no reset time is that far, so such a value is noise.
local EPOCH_LIMIT = 253402300800

--- Describes an exhausted GitHub API rate limit.
--- @param status integer HTTP status of the final response.
--- @param remaining string|integer|nil Its X-RateLimit-Remaining value.
--- @param reset string|integer|nil Its X-RateLimit-Reset value, in epoch seconds.
--- @return string|nil detail The log and window detail, or nil when the response
--- is not an exhausted rate limit.
function M.exhausted_detail(status, remaining, reset)
	if status ~= 403 and status ~= 429 then return nil end
	if remaining ~= 0 and remaining ~= "0" then return nil end
	local epoch = tonumber(reset)
	local when = ""
	if epoch and epoch >= 0 and epoch < EPOCH_LIMIT and epoch % 1 == 0 then
		when = ", it resets at " .. LocalTime.utc_ts(epoch) .. " UTC"
	end
	return string.format("HTTP %d: the GitHub API rate limit is exhausted%s", status, when)
end

return M

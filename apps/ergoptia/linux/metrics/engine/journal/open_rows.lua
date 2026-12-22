--- metrics/engine/journal/open_rows.lua

--- ==============================================================================
--- MODULE: Open Typing Rows (Linux)
--- DESCRIPTION:
--- Keeps each application's open typing row out of a periodic flush, so the 5 s
--- tick no longer cuts a row in two: a row is flushed once the shared row rule
--- (metrics.engine.journal.row_format) closed it or it has been idle for the
--- cut. An explicit flush, and the final one at stop, take every row and never
--- come here.
---
--- FEATURES & RATIONALE:
--- 1. The pending streams stay the keystats module's: each call receives them,
---    and this module keeps no state between a flush and the next.
--- 2. Its own module because the keystats chunk is at LuaJIT's 200-local limit.
--- ==============================================================================

local M = {}

local RowFormat = require("metrics.engine.journal.row_format")

--- Takes the open run of every stream out of it, and closes the others.
--- @param streams table Pending typing streams by application id, each { runs }.
--- @param now_ms number Monotonic now.
--- @return table held Open run by application id, for reinstall().
function M.hold(streams, now_ms)
	local held = {}
	for app_id, stream in pairs(streams) do
		local runs = stream.runs
		for index = 1, #runs - 1 do runs[index].closed = true end
		local last = runs[#runs]
		if last and not last.closed then
			local since = last.last_key_ms or last.opened_ms
			if type(since) == "number" and not RowFormat.is_idle(now_ms - since) then
				held[app_id] = table.remove(runs)
			else
				last.closed = true
			end
		end
	end
	return held
end

--- Puts held open runs back at the end of their applications' streams.
--- @param streams table Pending typing streams by application id.
--- @param held table Result of hold().
function M.reinstall(streams, held)
	for app_id, run in pairs(held) do
		local stream = streams[app_id]
		if not stream then stream = { runs = {} }; streams[app_id] = stream end
		stream.runs[#stream.runs + 1] = run
	end
end

return M

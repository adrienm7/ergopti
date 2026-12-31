--- common/metrics/engine/aggregator/app_hours.lua

--- ==============================================================================
--- MODULE: Hours Of An Application
--- DESCRIPTION:
--- Gives each hour of one application's day the time it was in front, read from
--- the switches (query manifest.app_hours), for the readers of macOS and Linux.
--- ==============================================================================

local M = {}

--- Adds one row to the hours of an application; an hour without a key has none yet.
--- @param entry table One application of one day of the manifest.
--- @param row table The query's `hour` and `time_ms`.
function M.add(entry, row)
	local bucket = entry.hourly[row.hour] or { c = 0, e = 0, em = 0, es = 0, e_buckets = {} }
	entry.hourly[row.hour] = bucket
	bucket.time_ms = (bucket.time_ms or 0) + row.time_ms
end

return M

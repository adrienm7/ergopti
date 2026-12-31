--- common/hotstrings/engine/matcher/answers/quick_answers/zones.lua

--- ==============================================================================
--- MODULE: Time Zones (shared)
--- DESCRIPTION:
--- The offset a zone of places.json has at an instant, and the instant of an hour
--- there (quick_answers/times.lua).
---
--- FEATURES & RATIONALE:
--- 1. The rules ship with the app and are read the same way everywhere: a Windows PC
---    names its zones otherwise, and an old computer keeps old rules.
--- 2. Everything counts in minutes: no zone keeps seconds.
--- ==============================================================================

local M = {}

local Civil = require("core.timing.engine.civil")

local MINUTES_PER_DAY = 1440
local DAYS_PER_WEEK = 7
-- The week a rule calls the last of the month.
local LAST_WEEK = 5

--- When the clocks of a year change, on the wall of the zone.
--- @param change table { month, week, weekday, minute } of places.json.
--- @return number minute
local function change_in(year, change)
	local month, week, weekday, minute = change[1], change[2], change[3], change[4]
	local first = Civil.days_from_civil(year, month, 1)
	local day = (weekday - Civil.weekday_of(first)) % DAYS_PER_WEEK + (week - 1) * DAYS_PER_WEEK
	if week == LAST_WEEK and day >= Civil.month_length(year, month) then day = day - DAYS_PER_WEEK end
	return (first + day) * MINUTES_PER_DAY + minute
end

--- The offset of a zone at an instant.
--- @param zone table { offset, summer, from, to, changes } of places.json.
--- @param instant number Minutes since 1970 in UTC.
--- @return number minutes East of UTC.
function M.offset_at(zone, instant)
	local changes = zone.changes
	if changes and instant < changes[#changes][1] then
		local offset = changes[1][2]
		for _, change in ipairs(changes) do
			if change[1] <= instant then offset = change[2] end
		end
		return offset
	end
	if zone.summer == nil then return zone.offset end
	local year = Civil.civil_from_days(Civil.floor_div(instant + zone.offset, MINUTES_PER_DAY))
	local starts = change_in(year, zone.from) - zone.offset
	local ends = change_in(year, zone.to) - zone.summer
	local is_summer
	-- South of the equator the summer holds the new year.
	if starts < ends then is_summer = instant >= starts and instant < ends
	else is_summer = instant >= starts or instant < ends end
	return is_summer and zone.summer or zone.offset
end

--- The instant at which a clock shows an hour.
--- @param wall number Minutes since 1970 on that clock.
--- @param offset_at function(instant) -> minutes Of its zone.
--- @return number instant
function M.instant_of(wall, offset_at)
	local instant = wall - offset_at(wall)
	return wall - offset_at(instant)
end

return M

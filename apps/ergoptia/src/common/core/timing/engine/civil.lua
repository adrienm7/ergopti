--- common/core/timing/engine/civil.lua

--- ==============================================================================
--- MODULE: Civil Dates (shared)
--- DESCRIPTION:
--- Counts days between dates of the calendar, whatever the clock and the time zone:
--- the dates of the templates, the quick answers and the local time of the metrics
--- compute with it.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local M = {}

M.SECONDS_PER_DAY = 86400
local THURSDAY = 4
local DAYS_IN_MONTH = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

--- The quotient rounded down.
function M.floor_div(a, b) return math.floor(a / b) end

local function is_leap(year)
	return year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
end

--- How many days a month has.
function M.month_length(year, month)
	if month == 2 and is_leap(year) then return 29 end
	return DAYS_IN_MONTH[month]
end

--- Days since 1970-01-01 of a civil date.
function M.days_from_civil(year, month, day)
	if month <= 2 then year = year - 1 end
	local era = M.floor_div(year, 400)
	local year_of_era = year - era * 400
	local shifted = month > 2 and month - 3 or month + 9
	local day_of_year = M.floor_div(153 * shifted + 2, 5) + day - 1
	local day_of_era = year_of_era * 365 + M.floor_div(year_of_era, 4) - M.floor_div(year_of_era, 100) + day_of_year
	return era * 146097 + day_of_era - 719468
end

--- The civil date of a day count since 1970-01-01.
function M.civil_from_days(days)
	days = days + 719468
	local era = M.floor_div(days, 146097)
	local day_of_era = days - era * 146097
	local year_of_era = M.floor_div(day_of_era - M.floor_div(day_of_era, 1460) + M.floor_div(day_of_era, 36524)
		- M.floor_div(day_of_era, 146096), 365)
	local day_of_year = day_of_era - (365 * year_of_era + M.floor_div(year_of_era, 4) - M.floor_div(year_of_era, 100))
	local shifted = M.floor_div(5 * day_of_year + 2, 153)
	local day = day_of_year - M.floor_div(153 * shifted + 2, 5) + 1
	local month = shifted < 10 and shifted + 3 or shifted - 9
	local year = year_of_era + era * 400
	if month <= 2 then year = year + 1 end
	return year, month, day
end

--- Weekday of a day count: 0 is Sunday.
function M.weekday_of(days)
	local value = (days + THURSDAY) % 7
	return value
end

local function weeks_in_year(year)
	local function p(y) return (y + M.floor_div(y, 4) - M.floor_div(y, 100) + M.floor_div(y, 400)) % 7 end
	if p(year) == 4 or p(year - 1) == 3 then return 53 end
	return 52
end

--- ISO 8601 week number.
function M.iso_week(year, month, day)
	local days = M.days_from_civil(year, month, day)
	local iso_weekday = (M.weekday_of(days) + 6) % 7 + 1
	local day_of_year = days - M.days_from_civil(year, 1, 1) + 1
	local week = M.floor_div(day_of_year - iso_weekday + 10, 7)
	if week < 1 then return weeks_in_year(year - 1) end
	if week > weeks_in_year(year) then return 1 end
	return week
end

return M

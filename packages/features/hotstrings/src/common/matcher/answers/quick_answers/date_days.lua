--- common/hotstrings/engine/matcher/answers/quick_answers/date_days.lua

--- ==============================================================================
--- MODULE: Days Of A Date Question (shared)
--- DESCRIPTION:
--- Which day « lundi prochain », « 25/12 » or « Noël » is, and what a length of time
--- makes of it (dates.lua). A day is a number of days since 1970.
---
--- FEATURES & RATIONALE:
--- 1. A date typed without its year is the one the question is about: the next to
---    come, or the last one when it asks what has passed since.
--- 2. A month added to January 31 ends with February, as every calendar has it.
--- ==============================================================================

local M = {}

local Civil = require("core.timing.engine.civil")

local WEEK, MONTHS, CENTURY = 7, 12, 100

-- February 29 comes back after eight years at most, around a century.
local YEARS_TRIED = 8

--- Whether this day exists.
local function exists(year, month, day)
	return month >= 1 and month <= MONTHS and day >= 1 and day <= Civil.month_length(year, month)
end

--- The day of a date whose year is known.
--- @return number|nil
local function day_of(date, year)
	return exists(year, date.month, date.day) and Civil.days_from_civil(year, date.month, date.day) or nil
end

--- The year « 90 » or « 2026 » is.
--- @param coming number How many years after this one a year of two digits may be.
--- @param this_year number
function M.full_year(typed, this_year, coming)
	if typed >= CENTURY then return typed end
	local year = this_year - this_year % CENTURY + typed
	return year > this_year + coming and year - CENTURY or year
end

--- The first time a date of every year or a day of the week comes, `from` included.
--- @param step number 1 for the next one, -1 for the last one.
--- @return number|nil
local function nearest(date, from, step)
	if date.weekday then
		local ahead = (step * (date.weekday - Civil.weekday_of(from))) % WEEK
		return from + step * ahead
	end
	local year = Civil.civil_from_days(from)
	for index = 0, YEARS_TRIED do
		local day = day_of(date, year + step * index)
		if day and (day - from) * step >= 0 then return day end
	end
	return nil
end

--- The day of a week, this one or another, « 下周一 ».
local function in_week(today, weekday, weeks)
	local monday = today - (Civil.weekday_of(today) - 1) % WEEK
	return monday + (weekday - 1) % WEEK + weeks * WEEK
end

--- The day a part of the question is.
--- @param date table { relative } | { weekday, shift, is_in_week } | { year, month, day }.
--- @param today number
--- @param from number|nil The day a date without a year is counted from, today when nil.
--- @param step number 1 when it is still to come, -1 when it has passed.
--- @return number|nil day Nil when it does not exist.
function M.resolve(date, today, from, step)
	if date.relative then return today + date.relative end
	if date.year then return day_of(date, date.year) end
	if date.is_in_week then return in_week(today, date.weekday, date.shift) end
	if date.shift == -1 then step = -1 elseif date.shift == 1 then step = 1 end
	-- « lundi » said on a Monday is another one, « ce lundi » is today.
	local is_other = date.weekday and from == nil and date.shift ~= 0
	return nearest(date, (from or today) + (is_other and step or 0), step)
end

--- A day and a length of time later, or sooner when `count` is below zero.
--- @param unit string "day", "week", "month" or "year".
function M.moved(day, count, unit)
	if unit == "day" then return day + count end
	if unit == "week" then return day + count * WEEK end
	local year, month, of_month = Civil.civil_from_days(day)
	local months = year * MONTHS + month - 1 + count * (unit == "year" and MONTHS or 1)
	year, month = Civil.floor_div(months, MONTHS), months % MONTHS + 1
	return Civil.days_from_civil(year, month, math.min(of_month, Civil.month_length(year, month)))
end

--- How many whole units stand between two days.
local function count_of(from, last, unit)
	if unit == "day" then return last - from end
	if unit == "week" then return Civil.floor_div(last - from, WEEK) end
	local year, month = Civil.civil_from_days(from)
	local last_year, last_month = Civil.civil_from_days(last)
	local count = unit == "year" and last_year - year or (last_year - year) * MONTHS + last_month - month
	return M.moved(from, count, unit) > last and count - 1 or count
end

--- How much time there is between two days, the sooner first.
--- @param units table Those it is told in, the longest first: what is left of one goes to the next.
--- @return table parts { { count, unit } }, the zeros left out.
function M.between(first, last, units)
	local parts, from = {}, first
	for _, unit in ipairs(units) do
		local count = count_of(from, last, unit)
		from = M.moved(from, count, unit)
		if count > 0 then parts[#parts + 1] = { count = count, unit = unit } end
	end
	if #parts == 0 then parts[1] = { count = 0, unit = units[1] } end
	return parts
end

--- The first and the last day of the week a day is in.
function M.week_of(day)
	local monday = in_week(day, 1, 0)
	return monday, monday + WEEK - 1
end

-- What the Windows port has of its own; a test holds the two together.
M.RULE = { years_tried = YEARS_TRIED }

return M

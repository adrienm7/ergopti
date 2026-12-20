--- _shared/hotstrings/engine/template/datetime.lua

--- ==============================================================================
--- MODULE: Hotstring Template Dates
--- DESCRIPTION:
--- The civil-time arithmetic and formatting behind the `date`, `time`,
--- `datetime`, `weekday`, `week` and related template variables. The driver
--- supplies the local wall clock once (`env.now`); everything else (offsets such
--- as `+7d` or `-1m`, ISO weeks, weekday names, the format tokens) is computed
--- here, so the three drivers print the same date for the same clock.
---
--- FEATURES & RATIONALE:
--- 1. Offsets move the civil time, not an instant: `+1d` is the same wall clock
---    time tomorrow, a month offset clamps the day to the target month's length.
--- 2. Names come from the driver's i18n date helpers (`env.names`); without
---    them the English names of the registry are used.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")

local M = {}

local SECONDS_PER_DAY = 86400
local THURSDAY = 4
local DAYS_IN_MONTH = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local UNIT_SECONDS = { s = 1, min = 60, h = 3600, d = SECONDS_PER_DAY, w = 7 * SECONDS_PER_DAY }





-- =============================================
-- =============================================
-- ======= 1/ Civil arithmetic =================
-- =============================================
-- =============================================

local function floor_div(a, b) return math.floor(a / b) end

local function is_leap(year)
	return year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
end

local function month_length(year, month)
	if month == 2 and is_leap(year) then return 29 end
	return DAYS_IN_MONTH[month]
end

--- Days since 1970-01-01 of a civil date.
local function days_from_civil(year, month, day)
	if month <= 2 then year = year - 1 end
	local era = floor_div(year, 400)
	local year_of_era = year - era * 400
	local shifted = month > 2 and month - 3 or month + 9
	local day_of_year = floor_div(153 * shifted + 2, 5) + day - 1
	local day_of_era = year_of_era * 365 + floor_div(year_of_era, 4) - floor_div(year_of_era, 100) + day_of_year
	return era * 146097 + day_of_era - 719468
end

--- The civil date of a day count since 1970-01-01.
local function civil_from_days(days)
	days = days + 719468
	local era = floor_div(days, 146097)
	local day_of_era = days - era * 146097
	local year_of_era = floor_div(day_of_era - floor_div(day_of_era, 1460) + floor_div(day_of_era, 36524)
		- floor_div(day_of_era, 146096), 365)
	local day_of_year = day_of_era - (365 * year_of_era + floor_div(year_of_era, 4) - floor_div(year_of_era, 100))
	local shifted = floor_div(5 * day_of_year + 2, 153)
	local day = day_of_year - floor_div(153 * shifted + 2, 5) + 1
	local month = shifted < 10 and shifted + 3 or shifted - 9
	local year = year_of_era + era * 400
	if month <= 2 then year = year + 1 end
	return year, month, day
end

--- Weekday of a day count: 0 is Sunday.
local function weekday_of(days)
	local value = (days + THURSDAY) % 7
	return value
end

local function weeks_in_year(year)
	local function p(y) return (y + floor_div(y, 4) - floor_div(y, 100) + floor_div(y, 400)) % 7 end
	if p(year) == 4 or p(year - 1) == 3 then return 53 end
	return 52
end

--- ISO 8601 week number.
local function iso_week(year, month, day)
	local days = days_from_civil(year, month, day)
	local iso_weekday = (weekday_of(days) + 6) % 7 + 1
	local day_of_year = days - days_from_civil(year, 1, 1) + 1
	local week = floor_div(day_of_year - iso_weekday + 10, 7)
	if week < 1 then return weeks_in_year(year - 1) end
	if week > weeks_in_year(year) then return 1 end
	return week
end

--- Adds a signed amount of one unit to a civil time table.
local function add(now, amount, unit)
	local year, month, day = now.year, now.month, now.day
	if unit == "m" or unit == "y" then
		local months = (year * 12 + month - 1) + (unit == "y" and amount * 12 or amount)
		year, month = floor_div(months, 12), months % 12 + 1
		day = math.min(day, month_length(year, month))
		return { year = year, month = month, day = day, hour = now.hour, min = now.min, sec = now.sec }
	end
	local total = days_from_civil(year, month, day) * SECONDS_PER_DAY + now.hour * 3600 + now.min * 60 + now.sec
		+ amount * UNIT_SECONDS[unit]
	local days = floor_div(total, SECONDS_PER_DAY)
	local rest = total - days * SECONDS_PER_DAY
	local y, m, d = civil_from_days(days)
	return { year = y, month = m, day = d, hour = floor_div(rest, 3600), min = floor_div(rest % 3600, 60), sec = rest % 60 }
end





-- =============================================
-- =============================================
-- ======= 2/ Public API =======================
-- =============================================
-- =============================================

--- Applies a list of `{ amount, unit }` offsets to a civil time, left to right.
--- @param now table { year, month, day, hour, min, sec }
--- @param offsets table|nil
--- @return table shifted
function M.shift(now, offsets)
	local current = now
	for _, offset in ipairs(offsets or {}) do current = add(current, offset.amount, offset.unit) end
	return current
end

--- The weekday of a civil time: 0 is Sunday.
--- @param time table
--- @return integer
function M.weekday(time)
	return weekday_of(days_from_civil(time.year, time.month, time.day))
end

--- The ISO week number of a civil time.
--- @param time table
--- @return integer
function M.week(time)
	return iso_week(time.year, time.month, time.day)
end

local function two(value) return string.format("%02d", value) end

--- Formats a civil time with the tokens of the registry.
--- @param time table { year, month, day, hour, min, sec }
--- @param tokens table The format split by `parse_format`.
--- @param names table { months, weekdays, months_short?, weekdays_short? }
--- @param short_chars number Characters of a derived short name (registry limits.short_name_chars).
--- @return string
function M.format(time, tokens, names, short_chars)
	local function short(list, index)
		local chosen = list[index]
		return chosen
	end
	local out = {}
	for _, token in ipairs(tokens) do
		if token.literal then out[#out + 1] = token.literal
		else
			local name = token.token
			local text
			if name == "YYYY" then text = string.format("%04d", time.year)
			elseif name == "YY" then text = two(time.year % 100)
			elseif name == "MM" then text = two(time.month)
			elseif name == "DD" then text = two(time.day)
			elseif name == "HH" then text = two(time.hour)
			elseif name == "mm" then text = two(time.min)
			elseif name == "ss" then text = two(time.sec)
			elseif name == "dddd" then text = names.weekdays[M.weekday(time) + 1]
			elseif name == "ddd" then
				text = short(names.weekdays_short or {}, M.weekday(time) + 1)
					or table.concat(Util.chars(names.weekdays[M.weekday(time) + 1]), "", 1, short_chars)
			elseif name == "MMMM" then text = names.months[time.month]
			else
				text = short(names.months_short or {}, time.month)
					or table.concat(Util.chars(names.months[time.month]), "", 1, short_chars)
			end
			out[#out + 1] = text
		end
	end
	return table.concat(out)
end

--- Splits a format into tokens and literals; `[text]` is a literal.
--- @param format string
--- @param token_list table The registry's `date_tokens`, longest first.
--- @return table tokens { { token = "YYYY" } | { literal = "-" } ... }
function M.parse_format(format, token_list)
	local characters = Util.chars(format)
	local tokens, index = {}, 1
	local function literal(text)
		local last = tokens[#tokens]
		if last and last.literal then last.literal = last.literal .. text
		else tokens[#tokens + 1] = { literal = text } end
	end
	while index <= #characters do
		local character = characters[index]
		local closing
		if character == "[" then
			for scan = index + 1, #characters do
				if characters[scan] == "]" then closing = scan; break end
			end
		end
		if closing then
			literal(table.concat(characters, "", index + 1, closing - 1))
			index = closing + 1
		else
			local matched
			local rest = table.concat(characters, "", index, math.min(#characters, index + 3))
			for _, token in ipairs(token_list) do
				if rest:sub(1, #token) == token then matched = token; break end
			end
			if matched then
				tokens[#tokens + 1] = { token = matched }
				index = index + #matched
			else
				literal(character)
				index = index + 1
			end
		end
	end
	return tokens
end

return M

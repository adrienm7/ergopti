--- common/hotstrings/engine/template/datetime.lua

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
--- 2. Names, styles and day halves come from the registry's `locales` record of
---    the driver language, generated from the Unicode CLDR.
--- 3. `h`, `hh`, `A` and `a` are the 12-hour clock only in a format that holds an
---    hour and a day half and no `H`: `h:mm a` is 2:05 pm, while `HHhmm` still
---    prints 14h05 and a stray « a » stays a letter.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")
local Case = require("core.text.engine.unicode_case")
local Civil = require("core.timing.engine.civil")

local M = {}

local SECONDS_PER_DAY = Civil.SECONDS_PER_DAY
local UNIT_SECONDS = { s = 1, min = 60, h = 3600, d = SECONDS_PER_DAY, w = 7 * SECONDS_PER_DAY }





-- =============================================
-- =============================================
-- ======= 1/ Civil arithmetic =================
-- =============================================
-- =============================================

--- Adds a signed amount of one unit to a civil time table.
local function add(now, amount, unit)
	local year, month, day = now.year, now.month, now.day
	if unit == "m" or unit == "y" then
		local months = (year * 12 + month - 1) + (unit == "y" and amount * 12 or amount)
		year, month = Civil.floor_div(months, 12), months % 12 + 1
		day = math.min(day, Civil.month_length(year, month))
		return { year = year, month = month, day = day, hour = now.hour, min = now.min, sec = now.sec }
	end
	local total = Civil.days_from_civil(year, month, day) * SECONDS_PER_DAY + now.hour * 3600 + now.min * 60 + now.sec
		+ amount * UNIT_SECONDS[unit]
	local days = Civil.floor_div(total, SECONDS_PER_DAY)
	local rest = total - days * SECONDS_PER_DAY
	local y, m, d = Civil.civil_from_days(days)
	return { year = y, month = m, day = d, hour = Civil.floor_div(rest, 3600), min = Civil.floor_div(rest % 3600, 60), sec = rest % 60 }
end





-- =============================================
-- =============================================
-- ======= 2/ Public API =======================
-- =============================================
-- =============================================

--- The days from a weekday to the next (direction 1) or previous (-1) wanted
--- one, never zero: from a Monday, the next Monday is a week away.
local function days_to_weekday(now, wanted, direction)
	local distance = ((wanted - Civil.weekday_of(Civil.days_from_civil(now.year, now.month, now.day))) * direction) % 7
	return direction * (distance == 0 and 7 or distance)
end

--- Applies a list of offsets, `{ amount, unit }` or `{ amount = 1 or -1, weekday }`,
--- to a civil time, left to right.
--- @param now table { year, month, day, hour, min, sec }
--- @param offsets table|nil
--- @return table shifted
function M.shift(now, offsets)
	local current = now
	for _, offset in ipairs(offsets or {}) do
		if offset.weekday then
			current = add(current, days_to_weekday(current, offset.weekday, offset.amount), "d")
		else
			current = add(current, offset.amount, offset.unit)
		end
	end
	return current
end

--- The weekday of a civil time: 0 is Sunday.
--- @param time table
--- @return integer
function M.weekday(time)
	return Civil.weekday_of(Civil.days_from_civil(time.year, time.month, time.day))
end

--- The ISO week number of a civil time.
--- @param time table
--- @return integer
function M.week(time)
	return Civil.iso_week(time.year, time.month, time.day)
end

local function two(value) return string.format("%02d", value) end
local function plain(value) return string.format("%d", value) end
local function twelve_hour(hour) return (hour + 11) % 12 + 1 end

--- The number of the day in its year.
local function day_of_year(time)
	return Civil.days_from_civil(time.year, time.month, time.day) - Civil.days_from_civil(time.year, 1, 1) + 1
end

--- Each format token: fn(time, locale, beside_day) -> text. `beside_day` says a day
--- number stands in the format: Russian then writes « декабря », not « декабрь ».
local TOKENS = {
	YYYY = function(time) return string.format("%04d", time.year) end,
	YY = function(time) return two(time.year % 100) end,
	Q = function(time) return plain(Civil.floor_div(time.month - 1, 3) + 1) end,
	MM = function(time) return two(time.month) end,
	M = function(time) return plain(time.month) end,
	MMMM = function(time, locale, beside_day)
		return (not beside_day and locale.months_alone or locale.months)[time.month]
	end,
	MMM = function(time, locale, beside_day)
		return (not beside_day and locale.months_short_alone or locale.months_short)[time.month]
	end,
	WW = function(time) return two(M.week(time)) end,
	DDD = function(time) return plain(day_of_year(time)) end,
	DD = function(time) return two(time.day) end,
	D = function(time) return plain(time.day) end,
	dddd = function(time, locale) return locale.weekdays[M.weekday(time) + 1] end,
	ddd = function(time, locale) return locale.weekdays_short[M.weekday(time) + 1] end,
	HH = function(time) return two(time.hour) end,
	H = function(time) return plain(time.hour) end,
	hh = function(time) return two(twelve_hour(time.hour)) end,
	h = function(time) return plain(twelve_hour(time.hour)) end,
	mm = function(time) return two(time.min) end,
	ss = function(time) return two(time.sec) end,
	A = function(time, locale) return locale.meridiem[time.hour < 12 and 1 or 2] end,
	a = function(time, locale) return Case.lower(locale.meridiem[time.hour < 12 and 1 or 2]) end,
}

--- Formats a civil time with the tokens of the registry.
--- @param time table { year, month, day, hour, min, sec }
--- @param tokens table The format split by `parse_format`.
--- @param locale table The registry's `locales` record of a language.
--- @return string
function M.format(time, tokens, locale)
	local beside_day = false
	for _, token in ipairs(tokens) do
		if token.token == "D" or token.token == "DD" then beside_day = true end
	end
	local out = {}
	for index, token in ipairs(tokens) do
		out[index] = token.literal or TOKENS[token.token](time, locale, beside_day)
	end
	return table.concat(out)
end

--- Whether the 12-hour tokens of a split format are tokens: it holds an hour and
--- a day half, and no 24-hour hour.
local function has_twelve_hour_clock(tokens)
	local hour, half, day_hour = false, false, false
	for _, token in ipairs(tokens) do
		hour = hour or token.token == "h" or token.token == "hh"
		half = half or token.token == "a" or token.token == "A"
		day_hour = day_hour or token.token == "H" or token.token == "HH"
	end
	return hour and half and not day_hour
end

--- Splits a format into tokens and literals; `[text]` is a literal.
--- @param format string
--- @param registry table From `registry.index`; its `date_tokens` stand longest first.
--- @return table tokens { { token = "YYYY" } | { literal = "-" } ... }
function M.parse_format(format, registry)
	local token_list = registry.data.date_tokens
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
	if not has_twelve_hour_clock(tokens) then
		for _, token in ipairs(tokens) do
			if registry.twelve_hour[token.token] then token.literal = token.token end
		end
	end
	return tokens
end

return M

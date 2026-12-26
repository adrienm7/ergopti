--- tests/unit/hotstrings/engine/template/test_calendar.lua

--- ==============================================================================
--- MODULE: Hotstring Template Calendar
--- DESCRIPTION:
--- The dates a template types, checked day after day against a calendar walked
--- one day at a time: leap years, centuries, ISO week numbers, weekday offsets
--- and the carry between seconds, minutes, hours and days.
--- ==============================================================================

local helpers = require("tests.helpers")

local Datetime = require("hotstrings.engine.template.datetime")

local LENGTHS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local THURSDAY = 4

--- Whether a year of the Gregorian calendar has a 29 February.
local function leap(year)
	if year % 400 == 0 then return true end
	if year % 100 == 0 then return false end
	return year % 4 == 0
end

local function length_of(year, month)
	if month == 2 and leap(year) then return 29 end
	return LENGTHS[month]
end

--- The day after a date `{ year, month, day, weekday, ordinal }`.
local function tomorrow(date)
	local year, month, day, ordinal = date.year, date.month, date.day + 1, date.ordinal + 1
	if day > length_of(year, month) then day, month = 1, month + 1 end
	if month > 12 then month, year, ordinal = 1, year + 1, 1 end
	return { year = year, month = month, day = day, weekday = (date.weekday + 1) % 7, ordinal = ordinal }
end

--- The ISO week: the week of a day is the week of its Thursday.
local function iso_week(date)
	local monday_based = (date.weekday + 6) % 7 + 1
	local thursday = date.ordinal + THURSDAY - monday_based
	if thursday < 1 then thursday = thursday + (leap(date.year - 1) and 366 or 365) end
	local days = leap(date.year) and 366 or 365
	if thursday > days and date.month == 12 then thursday = thursday - days end
	return math.floor((thursday - 1) / 7) + 1
end

local function noon(year, month, day)
	return { year = year, month = month, day = day, hour = 12, min = 0, sec = 0 }
end

local function written(time)
	return string.format("%04d-%02d-%02d %02d:%02d:%02d", time.year, time.month, time.day, time.hour, time.min, time.sec)
end

--- The first difference between the engine and the walked calendar over years.
local function first_difference(first_year, last_year, weeks)
	-- 1 January 1600 was a Saturday.
	local date = { year = 1600, month = 1, day = 1, weekday = 6, ordinal = 1 }
	local start = noon(1600, 1, 1)
	local elapsed = 0
	while date.year <= last_year do
		if date.year >= first_year then
			local shifted = Datetime.shift(start, { { amount = elapsed, unit = "d" } })
			local label = string.format("%04d-%02d-%02d", date.year, date.month, date.day)
			if shifted.year ~= date.year or shifted.month ~= date.month or shifted.day ~= date.day or shifted.hour ~= 12 then
				return label .. " reached as " .. written(shifted)
			end
			if Datetime.weekday(shifted) ~= date.weekday then return label .. " weekday " .. Datetime.weekday(shifted) end
			if weeks and Datetime.week(shifted) ~= iso_week(date) then return label .. " week " .. Datetime.week(shifted) end
		end
		date, elapsed = tomorrow(date), elapsed + 1
	end
	return nil
end

helpers.describe("template calendar (hotstring-templates)", function()
	helpers.it("walks eight centuries of days, weekdays and ISO weeks", function()
		helpers.assert_eq(first_difference(1600, 2401, true), nil)
	end)

	helpers.it("clamps a month or year offset to the end of the target month", function()
		local function after(time, amount, unit) return written(Datetime.shift(time, { { amount = amount, unit = unit } })) end
		for year = 1897, 2405 do
			for month = 1, 12 do
				local expected = string.format("%04d-%02d-%02d 12:00:00", year, month, length_of(year, month))
				local got = after(noon(year, 1, 31), month - 1, "m")
				if got ~= expected then helpers.assert_eq(got, expected) end
			end
		end
		helpers.assert_eq(after(noon(2024, 2, 29), 1, "y"), "2025-02-28 12:00:00")
		helpers.assert_eq(after(noon(2026, 1, 15), -1, "m"), "2025-12-15 12:00:00")
		helpers.assert_eq(after(noon(2026, 12, 15), 1, "m"), "2027-01-15 12:00:00")
	end)

	helpers.it("carries seconds into minutes, hours and days", function()
		local last = { year = 2026, month = 12, day = 31, hour = 23, min = 59, sec = 59 }
		local function after(amount, unit) return written(Datetime.shift(last, { { amount = amount, unit = unit } })) end
		helpers.assert_eq(after(1, "s"), "2027-01-01 00:00:00")
		helpers.assert_eq(after(-59, "s"), "2026-12-31 23:59:00")
		helpers.assert_eq(after(1, "min"), "2027-01-01 00:00:59")
		helpers.assert_eq(after(-59, "min"), "2026-12-31 23:00:59")
		helpers.assert_eq(after(1, "h"), "2027-01-01 00:59:59")
		helpers.assert_eq(after(-23, "h"), "2026-12-31 00:59:59")
		helpers.assert_eq(after(1, "d"), "2027-01-01 23:59:59")
		helpers.assert_eq(after(1, "w"), "2027-01-07 23:59:59")
		helpers.assert_eq(after(3600, "s"), "2027-01-01 00:59:59")
		helpers.assert_eq(after(3599, "s"), "2027-01-01 00:59:58")
	end)

	helpers.it("moves to the next or the previous weekday, never staying put", function()
		for start = 1, 7 do
			local time = noon(2026, 6, start)
			for wanted = 0, 6 do
				for _, direction in ipairs({ 1, -1 }) do
					local moved = Datetime.shift(time, { { amount = direction, weekday = wanted } })
					helpers.assert_eq(Datetime.weekday(moved), wanted)
					local distance = (moved.day + (moved.month - 6) * (direction > 0 and 30 or 31)) - time.day
					helpers.assert_true(distance * direction >= 1 and distance * direction <= 7,
						"from day " .. start .. " to weekday " .. wanted .. " moved " .. distance)
				end
			end
		end
	end)
end)

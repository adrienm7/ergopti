--- tests/unit/metrics/engine/reader/test_reader_calendar.lua

--- ==============================================================================
--- MODULE: The Calendar The Dashboard Counts Days With
--- DESCRIPTION:
--- The dashboards add yesterday's history to today's live typing. A day before or
--- after that is wrong by one at the turn of a month counts a day twice or loses
--- it, and a stored day that does not exist must be named to whoever asked.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_reader = require("tests.support.metrics.reader_fixture")

local MONTH_DAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

local function day(year, month, number) return string.format("%04d-%02d-%02d", year, month, number) end

--- @param body function fn(reader)
local function with_calendar(body)
	with_reader({}, function() return {} end, body)
end

helpers.describe("the days the dashboard counts", function()
	helpers.it("join at the end of every month, both ways", function()
		with_calendar(function(reader)
			for month, last in ipairs(MONTH_DAYS) do
				local first = month < 12 and day(2026, month + 1, 1) or day(2027, 1, 1)
				helpers.assert_eq(reader.next_day(day(2026, month, last)), first)
				helpers.assert_eq(reader.split_bounds(nil, nil, first).historical_end, day(2026, month, last))
			end
		end)
	end)

	helpers.it("stay in the month from its second day on", function()
		with_calendar(function(reader)
			helpers.assert_eq(reader.split_bounds(nil, nil, "2026-11-02").historical_end, "2026-11-01")
		end)
	end)

	helpers.it("reach both ends of the calendar", function()
		with_calendar(function(reader)
			helpers.assert_eq(reader.next_day("0000-05-05"), "0000-05-06")
			helpers.assert_eq(reader.next_day("9999-05-05"), "9999-05-06")
		end)
	end)

	helpers.it("name a day that does not exist, and who asked for it", function()
		with_calendar(function(reader)
			local ask = assert(load("local read, today = ...\nlocal bounds = read(nil, nil, today)\nreturn bounds", "=dashboard"))
			for today, reason in pairs({
				["yesterday"] = "invalid date yesterday", ["2026-02-30"] = "invalid date 2026-02-30",
				["0000-01-01"] = "date outside supported range",
			}) do
				local ok, message = pcall(ask, reader.split_bounds, today)
				helpers.assert_eq({ ok, message }, { false, "dashboard:2: sqlite_reader: " .. reason })
			end
		end)
	end)
end)

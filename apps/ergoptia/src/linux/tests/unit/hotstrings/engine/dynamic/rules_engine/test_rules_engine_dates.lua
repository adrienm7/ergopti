--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_rules_engine_dates.lua

--- ==============================================================================
--- MODULE: Dynamic Date Rules
--- DESCRIPTION:
--- The three date triggers and their French wording, for every weekday and
--- month of a fixed clock.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("hotstrings.engine.dynamic.core")

local real_date = os.date

--- The local day, as a driver reads it.
local function local_day() return os.date("*t") end

--- Runs `body` with the clock at noon of a given day.
local function on(year, month, day, body)
	local at = os.time({ year = year, month = month, day = day, hour = 12 })
	os.date = function(format, time) return real_date(format, time or at) end
	local ok, failure = pcall(body)
	os.date = real_date
	if not ok then error(failure, 0) end
end

helpers.describe("dynamic date rules", function()
	helpers.it("types the date in three forms at a word start", function()
		Core.reset_rules()
		Core.register_date_rules("★", local_day)
		on(2026, 3, 5, function()
			local expected = { { "td", "date", "2026_03_05" }, { "dt", "datefr", "05/03/2026" },
				{ "date", "datelongfr", "jeudi 5 mars 2026" } }
			local rules = Core.get_rules()
			helpers.assert_eq(#rules, 3)
			for index, entry in ipairs(expected) do
				helpers.assert_eq(rules[index].suffix, entry[1])
				helpers.assert_eq(rules[index].section, entry[2])
				helpers.assert_eq(rules[index].require_word_boundary, true)
				helpers.assert_eq(rules[index].resolver(), entry[3])
			end
		end)
		Core.reset_rules()
	end)

	helpers.it("snapshots one day for the previews", function()
		on(2026, 3, 5, function()
			local today = Core.today_date_strings(local_day)
			helpers.assert_eq(today.iso, "2026_03_05")
			helpers.assert_eq(today.fr, "05/03/2026")
			helpers.assert_eq(today.long_fr, "jeudi 5 mars 2026")
		end)
	end)

	helpers.it("words every weekday and month", function()
		local days = { "dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi" }
		for index, day in ipairs(days) do
			-- The first of March 2026 is a Sunday.
			on(2026, 3, index, function()
				helpers.assert_eq(Core.today_date_strings(local_day).long_fr, day .. " " .. index .. " mars 2026")
			end)
		end
		local months = { "janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre",
			"octobre", "novembre", "décembre" }
		for index, month in ipairs(months) do
			on(2026, index, 15, function()
				helpers.assert_contains(Core.today_date_strings(local_day).long_fr, " 15 " .. month .. " 2026")
			end)
		end
	end)
end)

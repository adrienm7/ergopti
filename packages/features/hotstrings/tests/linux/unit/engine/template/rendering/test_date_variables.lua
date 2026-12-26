--- tests/unit/hotstrings/engine/template/rendering/test_date_variables.lua

--- ==============================================================================
--- MODULE: Hotstring Template Date Variables
--- DESCRIPTION:
--- What the clock variables and the date format tokens type on a fixed Sunday,
--- and the month forms a language writes with and without a day.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.unit.hotstrings.engine.template.rendering.render_probe")

local typed = Probe.typed

helpers.describe("template date variables (hotstring-templates)", function()
	helpers.it("types each part of the clock under its own name", function()
		local cases = {
			weekday = "Sunday", day = "01", month = "03", year = "2026", hour = "14", minute = "05", second = "09",
			week = "09", quarter = "1", day_of_year = "60", timestamp = "1772370309",
		}
		for name, expected in pairs(cases) do helpers.assert_eq(typed("{" .. name .. "}"), expected, name) end
	end)

	helpers.it("types the default date and time", function()
		helpers.assert_eq(typed("{datetime}"), "2026-03-01 14:05")
	end)

	helpers.it("formats the short tokens", function()
		helpers.assert_eq(typed("{date:YY WW DDD ddd ss}"), "26 09 60 Sun 09")
	end)

	helpers.it("writes a month alone or beside a day, as Russian does", function()
		local ru = { lang = "ru" }
		helpers.assert_eq(typed("{date:MMMM YYYY}", ru), "март 2026")
		helpers.assert_eq(typed("{date:MMM}", ru), "март")
		helpers.assert_eq(typed("{date:D MMMM}", ru), "1 марта")
		helpers.assert_eq(typed("{date:DD MMMM}", ru), "01 марта")
		helpers.assert_eq(typed("{date:D MMM}", ru), "1 мар.")
	end)

	helpers.it("refuses a language the registry has no calendar for", function()
		local ok, failure = pcall(Probe.render, "{date}", { lang = "xx" })
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("names no driver language", 1, true) ~= nil, tostring(failure))
	end)
end)

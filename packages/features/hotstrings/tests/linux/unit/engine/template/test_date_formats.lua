--- tests/unit/hotstrings/engine/template/test_date_formats.lua

--- ==============================================================================
--- MODULE: Hotstring Template Date Formats
--- DESCRIPTION:
--- The tokens of a date or time format: quarters, the two halves of a day, when
--- the 12-hour letters are only letters, and bracketed literals.
--- ==============================================================================

local helpers = require("tests.helpers")

local Datetime = require("hotstrings.engine.template.datetime")

local engine = require("hotstrings.engine.template.entry")
	.load_engine(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), require("core.fs.engine.file_head").read)

local MERIDIEM = engine.registry.data.locales.en.meridiem

--- What a template types at a date and time.
local function at(template, month, hour)
	local result = engine.render(engine.compile(template), { os = "linux", lang = "en", provider = function() end,
		now = { year = 2026, month = month or 12, day = 1, hour = hour or 9, min = 5, sec = 7 } })
	helpers.assert_eq(result.reason, nil, template)
	return result.ops[1] and result.ops[1].text or ""
end

helpers.describe("template date formats (hotstring-templates)", function()
	helpers.it("names the quarter of every month", function()
		local quarters = {}
		for month = 1, 12 do quarters[month] = at("{quarter}", month) end
		helpers.assert_eq(table.concat(quarters), "111222333444")
	end)

	helpers.it("turns the half of the day at noon", function()
		for hour, half in pairs({ [0] = 1, [11] = 1, [12] = 2, [23] = 2 }) do
			helpers.assert_eq(at("{time:h A}", 12, hour):match(" (.+)$"), MERIDIEM[half], "capital at " .. hour)
			helpers.assert_eq(at("{time:h a}", 12, hour):match(" (.+)$"), MERIDIEM[half]:lower(), "small at " .. hour)
		end
		helpers.assert_eq(at("{time:hh A}", 12, 13), "01 " .. MERIDIEM[2])
	end)

	helpers.it("keeps the 12-hour letters as letters without an hour and a half", function()
		helpers.assert_eq(at("{time:A}"), "A")
		helpers.assert_eq(at("{time:a mm}"), "a 05")
		helpers.assert_eq(at("{time:h mm}"), "h 05")
		helpers.assert_eq(at("{time:hh}"), "hh")
		helpers.assert_eq(at("{time:H h a}"), "9 h a")
		helpers.assert_eq(at("{time:HH h A}"), "09 h A")
	end)

	helpers.it("reads an empty pair of brackets as nothing and joins literals", function()
		helpers.assert_eq(at("{date:[]YYYY}"), "2026")
		helpers.assert_eq(at("{date:[a]YYYY}"), "a2026")
		helpers.assert_eq(at("{date:[YYYY}"), "[2026")
		helpers.assert_eq(at("{date:x][YYYY]}"), "x]YYYY")
		helpers.assert_eq(Datetime.parse_format("-[b]_", engine.registry), { { literal = "-b_" } })
	end)
end)

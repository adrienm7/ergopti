--- tests/unit/hotstrings/engine/template/rendering/test_tag_arguments.lua

--- ==============================================================================
--- MODULE: Hotstring Template Tag Arguments
--- DESCRIPTION:
--- What each argument of a tag accepts and what it refuses when the entry
--- loads: names, numbers, durations, key chords, date offsets and styles,
--- number options, addresses and lists.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.unit.hotstrings.engine.template.rendering.render_probe")

local typed, refused = Probe.typed, Probe.load_refused

helpers.describe("template arguments: names, numbers and durations (hotstring-templates)", function()
	helpers.it("takes a name of letters, digits and underscores only", function()
		helpers.assert_eq(typed("{set:a_1=x}{get:a_1}"), "x")
		refused("{set:a b=x}", "bad_argument")
		refused("{counter:a-b}", "bad_argument")
	end)

	helpers.it("reads no number of ten digits", function()
		helpers.assert_eq(typed("{random:0-999999999}"), "0")
		refused("{random:0-1000000000}", "bad_argument")
	end)

	helpers.it("reads a whole number of milliseconds or a decimal number of seconds", function()
		helpers.assert_eq(typed("{wait:1.5s}{wait:20ms}{sleep:2}"), "[wait 1500][wait 20][wait 2000]")
		refused("{wait:1.5}", "bad_duration")
		refused("{wait:1.5ms}", "bad_duration")
		refused("{wait:5h}", "bad_duration")
	end)
end)

helpers.describe("template arguments: chords, addresses and lists (hotstring-templates)", function()
	helpers.it("names the key or the modifier it does not know", function()
		refused("{key:ctrl+nope}", "bad_key", "nope")
		refused("{key:hyper+a}", "bad_key", "hyper")
	end)

	helpers.it("reports each modifier of a chord as held", function()
		local chord = Probe.compile("{key:ctrl+shift+a*3}").nodes[1].chord
		helpers.assert_eq(chord.modifiers.ctrl, true)
		helpers.assert_eq(chord.modifiers.shift, true)
		helpers.assert_eq(chord.count, 3)
	end)

	helpers.it("opens http and https addresses only", function()
		helpers.assert_eq(typed("{open:https://example.org/a}"), "[open https://example.org/a]")
		refused("{open:ftp://example.org}", "bad_argument")
		refused("{open:https://a b}", "bad_argument")
	end)

	helpers.it("draws from a list of a single choice", function()
		helpers.assert_eq(typed("{choose:only}"), "only")
		helpers.assert_eq(typed("{random_choice:solo}"), "solo")
	end)

	helpers.it("accepts only a language it can write numbers in", function()
		refused("{calc:1|number_words:zz}", "bad_argument")
		refused("{calc:1|number:zz}", "bad_argument")
	end)
end)

helpers.describe("template arguments: date offsets and styles (hotstring-templates)", function()
	local function day(offsets)
		return typed("{date:" .. offsets .. ",DD/MM/YYYY}")
	end

	helpers.it("moves a date by signed amounts, one after the other", function()
		helpers.assert_eq(day("+1d"), "02/03/2026")
		helpers.assert_eq(day("-1d"), "28/02/2026")
		helpers.assert_eq(day("+7d"), "08/03/2026")
		helpers.assert_eq(day("-7d"), "22/02/2026")
		helpers.assert_eq(day("+1d+1d"), "03/03/2026")
		helpers.assert_eq(day("+1m-1d"), "31/03/2026")
	end)

	helpers.it("moves a date to the next or previous weekday, then on", function()
		helpers.assert_eq(day("+mon"), "02/03/2026")
		helpers.assert_eq(day("-fri"), "27/02/2026")
		helpers.assert_eq(day("+mon+1d"), "03/03/2026")
		helpers.assert_eq(typed("{date:+tue}"), "2026-03-03")
	end)

	helpers.it("keeps the default format when only offsets are written", function()
		helpers.assert_eq(typed("{date:+1d}"), "2026-03-02")
		helpers.assert_eq(typed("{date:+1d,}"), "2026-03-02")
	end)

	helpers.it("reads a bracketed weekday name as a literal, not as an offset", function()
		helpers.assert_eq(typed("{date:[mon]}"), "mon")
	end)

	helpers.it("refuses text stuck after an offset", function()
		refused("{date:+1dx}", "bad_argument")
	end)

	helpers.it("refuses a style the variable does not have", function()
		refused("{time:long}", "bad_argument", "time")
		helpers.assert_eq(typed("{time:short}"), "2:05 PM")
		helpers.assert_eq(typed("{date:long}"), "March 1, 2026")
		helpers.assert_eq(typed("{datetime:long}"), "March 1, 2026 2:05 PM")
	end)
end)

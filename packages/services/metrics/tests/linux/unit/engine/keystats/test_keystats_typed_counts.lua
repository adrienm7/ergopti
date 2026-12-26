--- tests/unit/metrics/engine/keystats/test_keystats_typed_counts.lua

--- ==============================================================================
--- MODULE: Keystats Typed Counts (Linux)
--- DESCRIPTION:
--- What one typed key adds to the statistics, followed to the rows a flush hands
--- the database: the daily characters and typing time of its application, the
--- raw event with its delay and physical key, the row's text and speed, and the
--- live totals the dashboard reads before any flush.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Json = require("core.text.engine.json")
local Timings = require("core.timing.engine.timings")

local DAY = "2026-03-10"
local CAP_MS = Timings.ms("keystats", "max_keystroke_delay_ms")

--- The decoded events of one typing row.
local function events(row) return Json.decode(row.events_json) end

--- The delay column of one typing row.
local function delays(row)
	local list = {}
	for _, event in ipairs(events(row)) do list[#list + 1] = event[2] end
	return list
end

helpers.describe("keystats counts each typed key once", function()
	World.it("counts repeated keys, per application and per day, and never again on the next flush", function(w)
		w.type("code", "aaa")
		w.type("mail", "bb")
		w.kl.flush()
		helpers.assert_eq(w.app_day("code", DAY).chars, 3)
		helpers.assert_eq(w.app_day("mail", DAY).chars, 2)
		helpers.assert_eq(w.ngrams("code", "ngram_chars").a.c, 3)
		helpers.assert_eq(w.ngrams("mail", "ngram_chars").b.c, 2)
		helpers.assert_nil(w.ngrams("mail", "ngram_chars").a)
		w.kl.flush()
		helpers.assert_eq(w.app_day("code", DAY).chars, 3, "an idle flush adds nothing")
		w.type("code", "a")
		w.kl.flush()
		helpers.assert_eq(w.app_day("code", DAY).chars, 4, "a later flush adds only what came after")
		helpers.assert_eq(w.ngrams("code", "ngram_chars").a.c, 4)
		helpers.assert_eq(w.kl.get_app_stats().code.keystrokes, 4)
	end)

	World.it("adds up typing time from the gaps between keys, each capped at the shared limit", function(w)
		w.kl.on_keydown("a", w.advance(100), "code")
		w.kl.on_keydown("b", w.advance(250), "code")
		w.kl.on_keydown("c", w.advance(CAP_MS + 7000), "code")
		w.kl.on_keydown("d", w.advance(CAP_MS), "code")
		helpers.assert_eq(w.kl.get_app_stats().code.typing_time_ms, 250 + CAP_MS + CAP_MS)
		w.kl.flush()
		helpers.assert_eq(w.app_day("code", DAY).time_ms, 250 + 2 * CAP_MS)
	end)

	World.it("gives no typing time to the first key, to a key at the same instant or to an earlier stamp", function(w)
		local at = w.advance(100)
		w.kl.on_keydown("a", at, "code")
		helpers.assert_eq(w.kl.get_app_stats().code.typing_time_ms, 0)
		w.kl.on_keydown("b", at, "code")
		w.kl.on_keydown("c", at - 40, "code")
		helpers.assert_eq(w.kl.get_app_stats().code.typing_time_ms, 0)
		w.kl.flush()
		helpers.assert_eq(delays(w.raw("typing")[1]), { 0, 0, 0 }, "a delay is never negative")
	end)

	World.it("keeps each application's own clock when the user alternates between two", function(w)
		w.kl.on_keydown("a", w.advance(100), "code")
		w.kl.on_keydown("x", w.advance(100), "mail")
		w.kl.on_keydown("b", w.advance(100), "code")
		local stats = w.kl.get_app_stats()
		helpers.assert_eq(stats.code.typing_time_ms, 200)
		helpers.assert_eq(stats.mail.typing_time_ms, 0)
		helpers.assert_eq(stats.code.first_seen, 100100)
		helpers.assert_eq(stats.mail.first_seen, 100200)
	end)

	World.it("files a key with no application under Unknown", function(w)
		w.kl.on_keydown("a", w.advance(100), nil)
		w.kl.on_keydown("b", w.advance(100), "")
		w.kl.flush()
		helpers.assert_eq(w.app_day("Unknown", DAY).chars, 2)
		helpers.assert_eq(w.raw("typing")[1].app, "Unknown")
		helpers.assert_eq(w.raw("typing")[1].text, "ab")
		helpers.assert_nil(w.kl.get_app_stats()[""])
	end)

	World.it("records nothing for an absent or empty character", function(w)
		w.kl.on_keydown(nil, w.advance(100), "code")
		w.kl.on_keydown("", w.advance(100), "code")
		w.kl.on_keydown(7, w.advance(100), "code")
		helpers.assert_nil(w.kl.get_app_stats().code)
		helpers.assert_eq(w.kl.get_session_stats().keystrokes, 0)
		w.kl.flush()
		helpers.assert_eq(#w.raw("typing"), 0)
		helpers.assert_eq(#w.upserts("app_day"), 0)
	end)
end)

helpers.describe("keystats counts each typed key once (2)", function()
	World.it("counts a Backspace as an event and an error, never as a typed character", function(w)
		w.type("code", "ab")
		w.kl.record_correction("code", w.advance(100))
		w.kl.flush()
		helpers.assert_eq(w.app_day("code", DAY).chars, 2)
		helpers.assert_eq(w.kl.get_session_stats().keystrokes, 2)
		local row = w.raw("typing")[1]
		helpers.assert_eq(w.tokens(row), "a b [BS]")
		helpers.assert_eq(row.text, "ab[BS]")
		helpers.assert_eq(events(row)[3][3], { sk = 14 }, "the physical key is Backspace")
		helpers.assert_eq(w.upserts("errors")[1][1].bs_total, 1)
		helpers.assert_eq(w.ngrams("code", "ngram_chars")["[BS]"].c, 1)
	end)

	World.it("counts a key that types nothing as one event of its own, outside the text", function(w)
		w.type("code", "a")
		w.kl.record_marker("code", "[ESC]", w.advance(100), 1)
		w.kl.flush()
		local row = w.raw("typing")[1]
		helpers.assert_eq(row.text, "a")
		helpers.assert_eq(w.tokens(row), "a [ESC]")
		helpers.assert_eq(w.app_day("code", DAY).chars, 2, "a press is a keystroke")
	end)

	World.it("keeps the physical key only for a real evdev code, as a whole number", function(w)
		w.kl.on_keydown("a", w.advance(100), "code", 30)
		w.kl.on_keydown("b", w.advance(100), "code", 48.6)
		w.kl.on_keydown("c", w.advance(100), "code", 0)
		w.kl.on_keydown("d", w.advance(100), "code", -3)
		w.kl.on_keydown("e", w.advance(100), "code", "31")
		w.kl.on_keydown("f", w.advance(100), "code")
		w.kl.flush()
		local metas = {}
		for _, event in ipairs(events(w.raw("typing")[1])) do metas[#metas + 1] = Json.encode(event[3]) end
		helpers.assert_eq(metas, { '{"sk":30}', '{"sk":48}', "{}", "{}", "{}", "{}" })
		helpers.assert_true(w.raw("typing")[1].events_json:find("[]", 1, true) == nil,
			"a plain key's metadata is an object, never an array")
	end)
end)

helpers.describe("keystats writes the typing row it counted", function()
	World.it("stamps the row with its application, day, instant, layout and speed", function(w)
		w.kl.on_keydown("a", w.advance(100), "org.mozilla.firefox")
		for _ = 1, 4 do w.kl.on_keydown("b", w.advance(150), "org.mozilla.firefox") end
		w.kl.flush()
		local rows = w.raw("typing")
		helpers.assert_eq(#rows, 1)
		local row = rows[1]
		helpers.assert_eq(row.app, "org.mozilla.firefox", "a dotted identifier is kept whole")
		helpers.assert_eq(row.date, DAY)
		helpers.assert_eq(row.ts, os.date("!%Y-%m-%d %H:%M:%S", World.NOON))
		helpers.assert_eq(row.text, "abbbb")
		helpers.assert_eq(delays(row), { 0, 150, 150, 150, 150 })
		-- Five characters are one word, typed in 600 ms.
		helpers.assert_true(math.abs(row.wpm - 100) < 1e-9, "speed was " .. tostring(row.wpm))
		helpers.assert_eq(row.mouse_clicks, 0)
		helpers.assert_eq(row.mouse_scrolls, 0)
		helpers.assert_eq(row.mouse_distance_px, 0)
		helpers.assert_eq(row.layout, "qwerty")
	end)

	World.it("measures the first key of a new row from the last key of the written one", function(w)
		w.kl.on_keydown("a", w.advance(100), "code")
		w.kl.flush()
		w.kl.on_keydown("b", w.advance(300), "code")
		w.kl.flush()
		helpers.assert_eq(delays(w.raw("typing")[2]), { 300 })
		helpers.assert_eq(w.app_day("code", DAY).time_ms, 300)
	end)

	World.it("records a line break and a tab as the markers of the other drivers", function(w)
		w.type("code", "a")
		w.kl.on_keydown("\n", w.advance(100), "code")
		w.type("code", "b")
		w.kl.on_keydown("\t", w.advance(100), "code")
		w.kl.flush()
		local rows = w.raw("typing")
		helpers.assert_eq(w.tokens(rows[1]), "a [ENTER]")
		helpers.assert_eq(w.tokens(rows[2]), "b [TAB]")
		helpers.assert_eq(rows[1].text, "a\n")
		helpers.assert_eq(rows[2].text, "b\t")
	end)

	World.it("closes a row once it is full, so no keystroke is lost or doubled", function(w)
		local RowFormat = require("metrics.engine.journal.row_format")
		w.type("code", string.rep("a", RowFormat.MAX_EVENTS + 1))
		w.kl.flush()
		local rows = w.raw("typing")
		helpers.assert_eq(#rows, 2)
		helpers.assert_eq(#events(rows[1]), RowFormat.MAX_EVENTS)
		helpers.assert_eq(#events(rows[2]), 1)
	end)

	World.it("opens a new row after a silence of the idle cut, and not one millisecond before", function(w)
		local RowFormat = require("metrics.engine.journal.row_format")
		w.kl.on_keydown("a", w.advance(100), "code")
		w.kl.on_keydown("b", w.advance(RowFormat.IDLE_CUT_MS - 1), "code")
		w.kl.on_keydown("c", w.advance(RowFormat.IDLE_CUT_MS), "code")
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "ab", "c" })
	end)
end)

helpers.describe("keystats live totals before any flush", function()
	World.it("answers the session's keys, words and duration", function(w)
		w.type("code", "abcdefghijk")
		local stats = w.kl.get_session_stats()
		helpers.assert_eq(stats.keystrokes, 11)
		helpers.assert_eq(stats.words, 2)
		helpers.assert_eq(stats.duration_ms, 1000)
		local export = w.kl.export_session()
		helpers.assert_eq(export.keystrokes, 11)
		helpers.assert_eq(export.words, 2)
		helpers.assert_eq(export.duration_ms, 1000)
		helpers.assert_eq(export.apps.code.keystrokes, 11)
		helpers.assert_eq(export.suppressed, false)
	end)

	World.it("answers the rolling speed, which a correction does not raise", function(w)
		helpers.assert_eq(w.kl.get_wpm(), 0)
		w.type("code", "abcde")
		local speed = w.kl.get_wpm()
		helpers.assert_true(speed > 0, "five keys 100 ms apart are a speed")
		w.kl.record_correction("code", w.advance(1))
		helpers.assert_eq(w.kl.get_wpm(), speed, "a Backspace is not typed text")
		helpers.assert_eq(w.kl.export_session().wpm, speed)
	end)

	World.it("answers the most typed sequences", function(w)
		w.type("code", "aaab")
		local top = w.kl.get_ngrams(1)
		helpers.assert_eq(#top, 1)
		helpers.assert_true(top[1].count >= 2, "the repeated sequence leads")
	end)

	World.it("feeds the live readout with typed text only", function(w)
		for index = 1, 30 do w.kl.on_keydown("a", w.advance(200), "code") end
		local typed = w.kl.get_live_stats(w.now)
		helpers.assert_true(typed.wpm > 0, "thirty characters are a live speed")
		for _ = 1, 10 do w.kl.record_correction("code", w.advance(1)) end
		helpers.assert_eq(w.kl.get_live_stats(w.now - 10).wpm, typed.wpm, "corrections add no speed")
		helpers.assert_eq(w.kl.get_live_stats().source, typed.source)
	end)

	World.it("hands out copies, so a reader cannot change the counts", function(w)
		w.kl.record_physical_key("code", 30, w.advance(100))
		local first = w.kl.get_app_stats()
		first.code.physical_scancodes[30] = 99
		first.code.keystrokes = 99
		local second = w.kl.get_app_stats()
		helpers.assert_eq(second.code.physical_scancodes[30], 1)
		helpers.assert_eq(second.code.keystrokes, 0)
	end)
end)

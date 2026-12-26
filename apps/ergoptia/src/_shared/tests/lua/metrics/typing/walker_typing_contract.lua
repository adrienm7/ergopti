--- _shared/tests/lua/metrics/typing/walker_typing_contract.lua

--- ==============================================================================
--- MODULE: Keystats Walker Typing Contract
--- DESCRIPTION:
--- What typed, generated and shortcut keystrokes add to each table the
--- dashboards read. walker_correction_contract.lua covers corrections and what
--- a context still holds.
--- ==============================================================================

local M = {}

local World = require("tests.lua.metrics.typing.walker_world")

-- Set by register().
local helpers

local FAMILIES = { "ngram_chars", "ngram_bigrams", "ngram_trigrams", "ngram_quadgrams", "ngram_pentagrams",
	"ngram_hexagrams", "ngram_heptagrams" }

local function timing_cases()
	helpers.it("(metrics-walker) refuses a config that misses a timing, a finger port or itself", function()
		local Walker = require("metrics.engine.walker.walker")
		local function refused(config, message)
			local ok, failure = pcall(Walker.new, config)
			helpers.assert_eq(ok, false, message)
			helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
		end
		refused(nil, "walker config must be a table")
		refused({}, "walker config requires timings")
		refused({ timings = World.TIMINGS }, "walker config requires finger_of(char, meta)")
		for name in pairs(World.TIMINGS) do
			for _, bad in ipairs({ 0, -1, "5", 0 / 0, math.huge }) do
				local timings = {}
				for key, value in pairs(World.TIMINGS) do timings[key] = value end
				timings[name] = bad
				refused({ timings = timings }, "walker timing " .. name .. " must be a positive number")
			end
		end
	end)

	helpers.it("(metrics-walker) accepts a timing of one millisecond", function()
		local timings = {}
		for key in pairs(World.TIMINGS) do timings[key] = 1 end
		helpers.assert_type(World.walker(timings).walk_typing, "function")
	end)

	helpers.it("(metrics-walker) takes the hour and five-minute slot from the timestamp itself", function()
		local slot = require("metrics.engine.walker.walker").timestamp_slot
		helpers.assert_eq(slot("2026-03-04 14:27:09"), { hour = "14", min5 = "14:25" })
		helpers.assert_eq(slot("2026-03-04 09:05"), { hour = "09", min5 = "09:05" })
		helpers.assert_eq(slot("2026-03-04 23:xx"), { hour = "23", min5 = "23:00" })
		for _, timestamp in ipairs({ 5, "2026-03-04", "2026-03-04 1x:00", "2026-03-04 1:00" }) do
			helpers.assert_nil(slot(timestamp), tostring(timestamp))
		end
	end)
end

local function ngram_cases()
	helpers.it("(metrics-walker) credits every sequence of one to seven characters to its last keystroke", function()
		local world = World.new()
		local events = {}
		for index = 1, 8 do events[index] = { ("abcdefgh"):sub(index, index), 100 + index } end
		world.walk(events)
		for length, family in ipairs(FAMILIES) do
			local expected = {}
			for first = 1, 9 - length do expected[#expected + 1] = ("abcdefgh"):sub(first, first + length - 1) end
			helpers.assert_eq(world.tokens(family), expected, family)
			local last = ("abcdefgh"):sub(9 - length)
			helpers.assert_eq(world.gram(family, last), { c = 1, td = 108, cd = 1, e = 0, esrc = {} }, family)
		end
	end)

	helpers.it("(metrics-walker) keeps a typed bracket distinct from a key name", function()
		local world = World.new()
		world.walk({ { "a", 100 }, { "[", 100 } })
		helpers.assert_eq(world.tokens("ngram_bigrams"), { "a" .. require("metrics.engine.privacy.token_encoding").event_token("[") })
	end)

	helpers.it("(metrics-walker) counts the character after a long pause but links it to nothing", function()
		local world = World.new()
		world.walk({ { "a", 100 }, { "b", 999 }, { "c", 1000 }, { "d", 100 } })
		helpers.assert_eq(world.tokens("ngram_chars"), { "a", "b", "c", "d" })
		helpers.assert_eq(world.tokens("ngram_bigrams"), { "ab", "cd" })
		helpers.assert_eq(world.tokens("ngram_trigrams"), {})
		helpers.assert_eq(world.gram("ngram_chars", "b").td, 999)
		helpers.assert_eq(world.gram("ngram_chars", "c"), { c = 1, td = 0, cd = 0, e = 0, esrc = {} })
		helpers.assert_eq(world.tokens("ngram_words"), { "ab" }, "the pause ended the word")
	end)

	helpers.it("(metrics-walker) lets no generated keystroke break the chain, however late it arrives", function()
		local world = World.new()
		world.walk({ { "a", 100 }, { "b", 5000, { s = true, st = "llm" } } })
		helpers.assert_eq(world.tokens("ngram_bigrams"), { "ab" })
		helpers.assert_eq(world.gram("ngram_bigrams", "ab"), { c = 1, td = 0, cd = 0, e = 0, esrc = { llm = 1 } })
	end)
end

local function word_cases()
	helpers.it("(metrics-walker) records each word and its pair with the word before it", function()
		for _, separator in ipairs({ " ", "\n", "\t", ".", ",", "!", "?", ";", ":", "\"", "\x27", "(", ")", "%", "{", "}", "[",
			"]", "<", ">", "=", "+", "*", "/", "\\", "|", "-", "\194\160", "\226\128\175" }) do
			local world = World.new()
			local events = World.typed("ab")
			events[#events + 1] = { separator, 100 }
			events[#events + 1] = { "c", 100 }
			events[#events + 1] = { separator, 100 }
			events[#events + 1] = { separator, 100 }
			world.walk(events)
			helpers.assert_eq(world.tokens("ngram_words"), { "ab", "c" }, "[" .. separator .. "]")
			helpers.assert_eq(world.tokens("ngram_word_bigrams"), { "ab c" }, "[" .. separator .. "]")
			helpers.assert_eq(world.gram("ngram_words", "ab"), { c = 1, td = 0, cd = 0, e = 0, esrc = {} })
		end
	end)

	helpers.it("(metrics-walker) starts the word pairs afresh after a long pause", function()
		local world = World.new()
		world.walk(World.typed("ab "))
		world.walk({ { "c", 2000 }, { "d", 100 }, { " ", 100 } })
		helpers.assert_eq(world.tokens("ngram_words"), { "ab", "cd" })
		helpers.assert_eq(world.tokens("ngram_word_bigrams"), {})
		helpers.assert_eq({ world.gram("ngram_words", "cd").c, world.gram("ngram_words", "cd").e }, { 1, 0 })
	end)

	helpers.it("(metrics-walker) pairs words across a doubled separator", function()
		local world = World.new()
		world.walk(World.typed("a  b "))
		helpers.assert_eq(world.tokens("ngram_word_bigrams"), { "a b" })
	end)
end

local function activity_cases()
	helpers.it("(metrics-walker) counts each class of typed character and the first and last slot", function()
		local world = World.new()
		local slots = { "14:00", "14:05", "14:10", "14:15", "14:20" }
		world.walk({ { "a", 100 }, { "7", 100 }, { ".", 100 }, { " ", 100 }, { "€", 100 } }, nil, function(index)
			return { hour = "14", min5 = slots[index] }
		end)
		helpers.assert_eq(world.row("chars_class"), { date = World.DATE, app = World.APP, letter = 1, digit = 1,
			punct = 1, space = 1, other = 1, first_typed_min = "14:00", last_typed_min = "14:20" })
	end)

	helpers.it("(metrics-walker) splits typing time from thinking time", function()
		local world = World.new()
		world.walk({ { "a", 300 }, { "b", 301 } })
		local day = world.day()
		helpers.assert_eq({ day.chars, day.time_ms, day.think_time_ms, day.pauses, day._category_seed }, { 2, 300, 301, 1, 0 })
		helpers.assert_eq({ day.date, day.app }, { World.DATE, World.APP })
	end)

	helpers.it("(metrics-walker) counts no time for a keystroke without a delay", function()
		local world = World.new()
		world.walk({ { "a" } })
		helpers.assert_eq({ world.day().time_ms, world.day().chars }, { 0, 1 })
	end)

	helpers.it("(metrics-walker) fills the hour and five-minute rows from the entry timestamp", function()
		local world = World.new()
		world.walk(World.typed("ab"))
		helpers.assert_eq(world.row("hourly", "14"),
			{ date = World.DATE, app = World.APP, hour = "14", c = 2, e = 0, em = 0, es = 0, e_buckets = {} })
		helpers.assert_eq(world.row("hourly_min5", "14:25"),
			{ date = World.DATE, app = World.APP, slot = "14:25", c = 2, e = 0, es = 0, e_buckets = {} })
	end)

	helpers.it("(metrics-walker) counts characters without a time of day when the entry has none", function()
		local world = World.new()
		world.walker.walk_typing(world.batch, world.ctx, { app = World.APP, date = World.DATE, events = World.typed("a") })
		helpers.assert_eq(next(world.batch.hourly), nil)
		helpers.assert_eq(next(world.batch.hourly_min5), nil)
		helpers.assert_nil(world.row("chars_class").first_typed_min)
		helpers.assert_eq(world.day().chars, 1)
	end)

	helpers.it("(metrics-walker) adds each delay to every pause threshold it fits under", function()
		local world = World.new()
		world.walk({ { "a", 1000 }, { "b", 30000 } })
		local rows = {}
		for _, row in pairs(world.batch.app_buckets) do
			rows[#rows + 1] = { row.bucket_ms, row.time_sum, row.credited, row.hs_in_t + row.hs_in_c + row.llm_in_t + row.llm_in_c,
				row.date, row.app }
		end
		table.sort(rows, function(a, b) return a[1] < b[1] end)
		local expected = {}
		for index, bucket in ipairs({ 1000, 2000, 3000, 5000, 10000, 20000, 30000, 60000 }) do
			local sum, credited = 1000, 1
			if bucket >= 30000 then sum, credited = 31000, 2 end
			expected[index] = { bucket, sum, credited, 0, World.DATE, World.APP }
		end
		helpers.assert_eq(rows, expected)
	end)
end

local function context_cases()
	helpers.it("(metrics-walker) counts the layout and window title of each entry", function()
		local world = World.new()
		world.walk({}, { layout = "ergol", title = "Notes" })
		world.walk({}, { layout = "ergol", title = "Notes" })
		world.walk({}, { layout = "", title = "" })
		world.walk({}, { layout = 5, title = 5 })
		helpers.assert_eq(world.row("layouts", "ergol"), { date = World.DATE, app = World.APP, layout = "ergol", count = 2 })
		helpers.assert_eq(world.row("titles", "Notes"), { date = World.DATE, app = World.APP, title = "Notes", c = 2, ms = 0 })
		local layouts, titles = 0, 0
		for _ in pairs(world.batch.layouts) do layouts = layouts + 1 end
		for _ in pairs(world.batch.titles) do titles = titles + 1 end
		helpers.assert_eq({ layouts, titles }, { 1, 1 })
	end)

	helpers.it("(metrics-walker) dates an entry by its timestamp and names an unknown application", function()
		local world = World.new()
		world.walker.walk_typing(world.batch, world.ctx, { timestamp = "2025-12-31 23:59:59", events = World.typed("a") })
		helpers.assert_eq(world.batch.app_day["2025-12-31\1Unknown"].chars, 1)
		for _, entry in ipairs({ { events = {} }, { date = "yesterday", events = {} }, { timestamp = 5, events = {} } }) do
			local ok, failure = pcall(world.walker.walk_typing, world.batch, world.ctx, entry)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("a typing entry requires its date or timestamp", 1, true) ~= nil,
				tostring(failure))
		end
		local untouched = World.new()
		untouched.walker.walk_typing(untouched.batch, untouched.ctx, { app = "x" })
		helpers.assert_eq(next(untouched.batch.app_day), nil, "an entry without keystrokes adds nothing")
	end)

	helpers.it("(metrics-walker) counts physical keycodes of typed keys only", function()
		local world = World.new()
		world.walk({ { "a", 100, { kc = 12 } }, { "a", 100, { kc = 12 } }, { "b", 100, { kc = 13, s = true } },
			{ "c", 100, { kc = "14" } }, { "d", 100, "not a table" } })
		helpers.assert_eq(world.row("kc_ngram", "12"), { date = World.DATE, app = World.APP, keycode = 12, count = 2 })
		local rows = 0
		for _ in pairs(world.batch.kc_ngram) do rows = rows + 1 end
		helpers.assert_eq(rows, 1)
	end)
end

local function shortcut_cases()
	helpers.it("(metrics-walker) counts shortcuts apart, in pairs until a long pause", function()
		local world = World.new()
		world.walk({ { "c", 100, { sc = "Ctrl+C" } }, { "a", 100 }, { "v", 100, { sc = "Ctrl+V" } },
			{ "x", 100, { sc = "" } } })
		world.walk({ { "b", 2000 }, { "s", 100, { sc = "Ctrl+S" } } })
		helpers.assert_eq(world.batch.sc_ngram.ngram_shortcuts[World.key("Ctrl+C")],
			{ date = World.DATE, app = World.APP, token = "Ctrl+C", count = 1 })
		helpers.assert_eq(world.batch.sc_ngram.ngram_shortcut_bigrams,
			{ [World.key("Ctrl+C→Ctrl+V")] = { date = World.DATE, app = World.APP, token = "Ctrl+C→Ctrl+V", count = 1 } })
		helpers.assert_eq(world.tokens("ngram_chars"), { "a", "b", "x" })
		helpers.assert_eq(world.tokens("ngram_bigrams"), { "ax" }, "a shortcut takes no part in the chain")
	end)
end

local function generated_cases()
	helpers.it("(metrics-walker) counts one trigger per generated burst and its characters", function()
		local world = World.new()
		local hs, llm, other = { s = true, st = "hotstring" }, { s = 1, st = "llm" }, { s = true, st = "macro" }
		world.walk({ { "a", 100, hs }, { "b", 100, hs }, { "c", 100, llm }, { "d", 100, llm }, { "e", 100, other },
			{ "f", 100 }, { "g", 100, hs }, { "h", 100, { s = true } } })
		local day = world.day()
		helpers.assert_eq({ day.hs_triggers, day.llm_triggers, day.hs_chars, day.llm_chars }, { 2, 1, 3, 2 })
		helpers.assert_eq({ day.chars, day.time_ms }, { 1, 100 }, "generated text is not typing")
		helpers.assert_eq(world.row("chars_class").letter, 1)
		helpers.assert_eq(world.row("hourly", "14").c, 1)
		helpers.assert_eq(world.gram("ngram_chars", "e"), { c = 1, td = 0, cd = 0, e = 0, esrc = { macro = 1 } })
		helpers.assert_eq(world.gram("ngram_chars", "h"), { c = 1, td = 100, cd = 1, e = 0, esrc = {} })
	end)
end

local function record_cases()
	helpers.it("(metrics-walker) cuts bursts and sessions at their own gaps", function()
		local world = World.new()
		world.walk({ { "a", 100 }, { "b", 200 }, { "c", 500 }, { "d", 501 }, { "e", 5001 }, { "f", 100 } })
		helpers.assert_eq(world.ctx.current_burst, { char_count = 2, sum_delays = 100, sum_delays_sq = 10000, max_delay = 100 })
		helpers.assert_eq(world.ctx.current_session, { char_count = 2, total_ms = 100 })
		local bursts, sessions = world.row("bursts"), world.row("sessions")
		helpers.assert_eq({ bursts.count_total, bursts.max_chars, bursts.inter_sum, bursts.inter_sumsq }, { 2, 3, 700, 290000 })
		helpers.assert_eq({ sessions.count_total, sessions.durations }, { 1, { 1201 } })
	end)

	helpers.it("(metrics-walker) opens a burst and a session on one keystroke", function()
		local world = World.new()
		world.walk({ { "a", 100 } })
		helpers.assert_eq(world.ctx.current_burst, { char_count = 1, sum_delays = 0, sum_delays_sq = 0, max_delay = 0 })
		helpers.assert_eq(world.ctx.current_session, { char_count = 1, total_ms = 0 })
	end)

	helpers.it("(metrics-walker) keeps the longest pause of the open burst", function()
		local world = World.new()
		world.walk({ { "a", 0 }, { "b", 400 }, { "c", 100 } })
		helpers.assert_eq(world.ctx.current_burst.max_delay, 400)
	end)

	helpers.it("(metrics-walker) cuts sessions on the driver's uncapped gap", function()
		local world = World.new()
		local asked = {}
		world.walk({ { "z", 100 }, { "z", 100 } }, nil, nil, function(index) return index == 2 and 5000 or 1 end)
		helpers.assert_eq(world.ctx.current_session, { char_count = 2, total_ms = 100 }, "a gap at the limit continues")
		world = World.new()
		world.walk(World.typed("abc"), nil, nil, function(index, delay)
			asked[#asked + 1] = { index, delay }
			return index == 3 and 9000 or 1
		end)
		helpers.assert_eq(asked, { { 1, 100 }, { 2, 100 }, { 3, 100 } })
		helpers.assert_eq(world.ctx.current_session, { char_count = 1, total_ms = 0 })
		helpers.assert_eq(world.row("sessions").count_total, 1)
	end)

	helpers.it("(metrics-walker) tracks the longest runs of one finger and one hand", function()
		local world = World.new()
		local events = {}
		for index, finger in ipairs({ "l_idx", "l_idx", "l_mid", "r_idx", "r_idx", "r_idx" }) do
			events[index] = { tostring(index), 100, { f = finger } }
		end
		world.walk(events)
		helpers.assert_eq({ world.row("ergo").same_finger_streak_max, world.row("ergo").same_hand_streak_max }, { 3, 3 })
		helpers.assert_eq({ world.ctx.same_finger_run, world.ctx.same_hand_run, world.ctx.last_finger }, { 3, 3, "r_idx" })
		world.walk({ { "y", 100, { f = "l_idx" } } })
		helpers.assert_eq({ world.row("ergo").same_finger_streak_max, world.row("ergo").same_hand_streak_max }, { 3, 3 },
			"a shorter run does not replace the longest")
		world.walk({ { "x", 100 } })
		helpers.assert_eq({ world.ctx.same_finger_run, world.ctx.same_hand_run, world.ctx.last_finger }, { 0, 0, nil })
	end)

	helpers.it("(metrics-walker) starts the runs from a context that has none yet", function()
		local ergo = { same_finger_streak_max = 0, same_hand_streak_max = 0 }
		local ctx = { last_finger = "l_idx" }
		require("metrics.engine.walker.walker").advance_streak(ergo, ctx, "l_idx")
		helpers.assert_eq({ ctx.same_finger_run, ctx.same_hand_run }, { 2, 2 })
		helpers.assert_eq(ergo, { same_finger_streak_max = 2, same_hand_streak_max = 2 })
	end)

	helpers.it("(metrics-walker) counts a key the keyboard repeated", function()
		local world = World.new()
		world.walk({ { "a", 40 }, { "a", 50 }, { "a", 1 }, { "a", 51 }, { "a", 0 }, { "b", 10 } })
		helpers.assert_eq(world.row("ergo"), { date = World.DATE, app = World.APP, same_finger_streak_max = 0,
			same_hand_streak_max = 0, auto_repeat_count = 2, focus_to_first_key_sum_ms = 0, focus_to_first_key_count = 0 })
	end)

	helpers.it("(metrics-walker) remembers the last fifty delays for a generated correction", function()
		local world = World.new()
		local events = {}
		for index = 1, 51 do events[index] = { "a", index } end
		world.walk(events)
		helpers.assert_eq({ #world.ctx.recent_typing, world.ctx.recent_typing[1].delay }, { 50, 2 })
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	helpers.describe("keystats walker, typing (metrics-walker)", function()
		timing_cases()
		ngram_cases()
		word_cases()
		activity_cases()
		context_cases()
		shortcut_cases()
		generated_cases()
		record_cases()
	end)
end

return M

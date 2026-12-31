--- tests/unit/metrics/engine/storage/reader/test_reader_day_totals.lua

--- ==============================================================================
--- MODULE: Day Totals the Dashboard Shows (Linux)
--- DESCRIPTION:
--- What a page is given for a day of a real store: the counters of two devices
--- added, their records kept, the zeros of what was never recorded, and nothing
--- invented for a counter an older store left empty or a histogram it damaged.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.metrics.engine.storage.reader_store")

local DAY = "2026-03-10"
local row = Fixture.row

--- What a page counts for every application, and what it lists for each.
local COUNTERS = "chars pauses time think_time hs_chars llm_chars hs_triggers llm_triggers hs_suggested "
	.. "llm_suggested hs_input_chars llm_input_chars app_time_ms"
local LISTS = "media_keys media_hold hourly hourly_min5 time_buckets credited_buckets hs_input_time_buckets "
	.. "hs_input_credited_buckets llm_input_time_buckets llm_input_credited_buckets"

--- An application entry before any table says something about it.
local function untouched(fields)
	local entry = { category = "Unknown" }
	for name in COUNTERS:gmatch("%S+") do entry[name] = 0 end
	for name in LISTS:gmatch("%S+") do entry[name] = {} end
	for name, value in pairs(fields) do entry[name] = value end
	return entry
end

--- Compares the day's applications field by field, so a failure names one.
local function assert_day(db, reader, expected)
	local manifest, complete = reader.read_manifest(db, DAY, DAY)
	helpers.assert_eq(complete, true)
	for app, entry in pairs(expected) do
		local shown = manifest[DAY][app] or {}
		for name, value in pairs(entry) do helpers.assert_eq(shown[name], value, app .. "." .. name) end
		for name in pairs(shown) do helpers.assert_true(entry[name] ~= nil, app .. "." .. name .. " was never recorded") end
	end
	for app in pairs(manifest[DAY]) do helpers.assert_true(expected[app], app .. " is not in the store") end
end

helpers.describe("the day totals of the dashboard", function()
	helpers.it("adds the counters of two devices and keeps the record of each", function()
		Fixture.with({ rows = {
			row("agg_app_day", { "a", DAY, "editor", 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, "Work" }),
			row("agg_app_day", { "b", DAY, "editor", 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 1100, 1200, 1300, "NULL" }),
			row("agg_app_day_chars_class", { "a", DAY, "editor", 1, 2, 3, 4, 5, "09:05", "17:00" }),
			row("agg_app_day_chars_class", { "b", DAY, "editor", 10, 20, 30, 40, 50, "08:00", "18:30" }),
			row("agg_app_day_errors", { "a", DAY, "editor", 1, 2, 9, 4, 5 }),
			row("agg_app_day_errors", { "b", DAY, "editor", 10, 20, 6, 40, 50 }),
			row("agg_app_day_ergo", { "a", DAY, "editor", 7, 3, 1, 2, 3 }),
			row("agg_app_day_ergo", { "b", DAY, "editor", 4, 8, 10, 20, 30 }),
			row("ngram_media_keys", { "a", DAY, "editor", "media.play_pause", 2 }),
			row("ngram_media_keys", { "b", DAY, "editor", "media.play_pause", 3 }),
			row("agg_app_day_media_hold", { "a", DAY, "editor", "media.next_track", 300, 3, 200, 1, 2 }),
			row("agg_app_day_media_hold", { "b", DAY, "editor", "media.next_track", 50, 1, 50, 1, 0 }),
			row("agg_app_day_kc_hold", { "a", DAY, "editor", 30, 500, 5, 150, 4, 1 }),
			row("agg_app_day_kc_hold", { "b", DAY, "editor", 30, 60, 1, 60, 0, 1 }),
			row("agg_app_day_layouts", { "a", DAY, "editor", "ergopti", 2 }),
			row("agg_app_day_layouts", { "b", DAY, "editor", "ergopti", 5 }),
			row("agg_app_day_titles", { "a", DAY, "editor", "notes", 2, 30 }),
			row("agg_app_day_titles", { "b", DAY, "editor", "notes", 5, 400 }),
			row("agg_app_day_buckets", { "a", DAY, "editor", 1000, 1, 2, 3, 4, 5, 6 }),
			row("agg_app_day_buckets", { "b", DAY, "editor", 1000, 10, 20, 30, 40, 50, 60 }),
			row("agg_app_day_burst", { "a", DAY, "editor", 1, 300.5, 40, '{"5":2}', 3, 4, 5 }),
			row("agg_app_day_burst", { "b", DAY, "editor", 10, 200, 60, '{"5":1,"10":1,"20":"many"}', 30, 40, 50 }),
			row("agg_app_day_session", { "a", DAY, "editor", 1, 900, 70, 1000, "[900,100]" }),
			row("agg_app_day_session", { "b", DAY, "editor", 2, 400, 50, 600, "[400]" }),
			row("agg_app_day_switches_to", { "a", DAY, "editor", "browser", 2 }),
			row("agg_app_day_switches_to", { "b", DAY, "editor", "browser", 5 }),
		} }, function(reader, db)
			assert_day(db, reader, { editor = untouched({
				chars = 101, pauses = 202, time = 303, think_time = 404, hs_chars = 505, llm_chars = 606, hs_triggers = 707,
				llm_triggers = 808, hs_suggested = 909, llm_suggested = 1010, hs_input_chars = 1111, llm_input_chars = 1212,
				app_time_ms = 1313, category = "Work",
				char_letter = 11, char_digit = 22, char_punct = 33, char_space = 44, char_other = 55,
				first_typed_min = "08:00", last_typed_min = "18:30",
				bs_total = 11, cascade_count_total = 22, cascade_max_len = 9, recovery_time_sum_ms = 44, recovery_time_count = 55,
				same_finger_streak_max = 7, same_hand_streak_max = 8, auto_repeat_count = 11,
				focus_to_first_key_sum_ms = 22, focus_to_first_key_count = 33,
				media_keys = { ["media.play_pause"] = 5 },
				media_hold = { ["media.next_track"] = { s = 350, n = 4, m = 200, tap = 2, hold = 2 } },
				kc_hold = { ["30"] = { s = 560, n = 6, m = 150, tap = 4, hold = 2 } },
				layouts_seen = { ergopti = 7 }, win_titles = { notes = { c = 7, ms = 430 } },
				time_buckets = { ["1000"] = 11 }, credited_buckets = { ["1000"] = 22 },
				hs_input_time_buckets = { ["1000"] = 33 }, hs_input_credited_buckets = { ["1000"] = 44 },
				llm_input_time_buckets = { ["1000"] = 55 }, llm_input_credited_buckets = { ["1000"] = 66 },
				burst_count_total = 11, burst_max_cpm = 300.5, burst_max_chars = 60, burst_inter_delay_count = 33,
				burst_inter_delay_sum = 44, burst_inter_delay_sumsq = 55, burst_length_buckets = { ["5"] = 3, ["10"] = 1, ["20"] = 0 },
				session_count_total = 3, session_longest_ms = 900, session_longest_chars = 70, session_total_active_ms = 1600,
				session_durations = { 900, 100, 400 }, switches_to = { browser = 7 },
			}) })
		end)
	end)

	helpers.it("counts the mistakes of every device, equal histograms included", function()
		local hours, slots = "agg_app_day_hourly", "agg_app_day_hourly_min5"
		Fixture.with({ rows = {
			row(hours, { "a", DAY, "editor", "09", 1, 2, 3, 4, '{"short":2}' }),
			row(hours, { "b", DAY, "editor", "09", 1, 2, 3, 4, '{"short":2}' }),
			row(hours, { "c", DAY, "editor", "09", 10, 20, 30, 40, '{"short":1,"long":"many"}' }),
			row(slots, { "a", DAY, "editor", "09:05", 1, 2, 3, '{"short":2}' }),
			row(slots, { "b", DAY, "editor", "09:05", 1, 2, 3, '{"short":2}' }),
			row(slots, { "c", DAY, "editor", "09:05", 10, 20, 30, '{"short":1,"long":"many"}' }),
		} }, function(reader, db)
			local mistakes = { short = 5, long = 0 }
			assert_day(db, reader, { editor = untouched({
				hourly = { ["09"] = { c = 12, e = 24, em = 36, es = 48, e_buckets = mistakes } },
				hourly_min5 = { ["09:05"] = { c = 12, e = 24, es = 36, e_buckets = mistakes } },
			}) })
		end)
	end)
end)

helpers.describe("the day totals of an incomplete or damaged store", function()
	helpers.it("shows zeros, not guesses, for the counters a store left empty", function()
		local none = "NULL"
		Fixture.with({ nullable = true, rows = {
			row("agg_app_day", { "a", DAY, "empty", none, none, none, none, none, none, none, none, none, none, none, none, none, none }),
			row("agg_app_day_chars_class", { "a", DAY, "empty", none, none, none, none, none, none, none }),
			row("agg_app_day_errors", { "a", DAY, "empty", none, none, none, none, none }),
			row("agg_app_day_ergo", { "a", DAY, "empty", none, none, none, none, none }),
			row("agg_app_day_kc_hold", { "a", DAY, "empty", 30, none, none, none, none, none }),
			row("agg_app_day_layouts", { "a", DAY, "empty", "ergopti", none }),
			row("agg_app_day_titles", { "a", DAY, "empty", "notes", none, none }),
			row("agg_app_day_hourly", { "a", DAY, "empty", "09", none, none, none, none, none }),
			row("agg_app_day_hourly_min5", { "a", DAY, "empty", "09:05", none, none, none, none }),
			row("agg_app_day_buckets", { "a", DAY, "empty", 1000, none, none, none, none, none, none }),
			row("agg_app_day_burst", { "a", DAY, "empty", none, none, none, none, none, none, none }),
			row("agg_app_day_session", { "a", DAY, "empty", none, none, none, none, none }),
			row("agg_app_day_switches_to", { "a", DAY, "empty", "browser", none }),
			-- One device timed half a millisecond, the other left its record empty.
			row("agg_app_day_session", { "a", DAY, "brief", 1, 0.5, 0.5, 1, "[]" }),
			row("agg_app_day_session", { "b", DAY, "brief", 1, none, none, 1, "[]" }),
		} }, function(reader, db)
			local zero = { ["1000"] = 0 }
			assert_day(db, reader, {
				empty = untouched({
					char_letter = 0, char_digit = 0, char_punct = 0, char_space = 0, char_other = 0,
					bs_total = 0, cascade_count_total = 0, cascade_max_len = 0, recovery_time_sum_ms = 0, recovery_time_count = 0,
					same_finger_streak_max = 0, same_hand_streak_max = 0, auto_repeat_count = 0,
					focus_to_first_key_sum_ms = 0, focus_to_first_key_count = 0,
					kc_hold = { ["30"] = { s = 0, n = 0, m = 0, tap = 0, hold = 0 } },
					layouts_seen = { ergopti = 0 }, win_titles = { notes = { c = 0, ms = 0 } },
					hourly = { ["09"] = { c = 0, e = 0, em = 0, es = 0, e_buckets = {} } },
					hourly_min5 = { ["09:05"] = { c = 0, e = 0, es = 0, e_buckets = {} } },
					time_buckets = zero, credited_buckets = zero, hs_input_time_buckets = zero, hs_input_credited_buckets = zero,
					llm_input_time_buckets = zero, llm_input_credited_buckets = zero,
					burst_count_total = 0, burst_max_cpm = 0, burst_max_chars = 0, burst_inter_delay_count = 0,
					burst_inter_delay_sum = 0, burst_inter_delay_sumsq = 0, burst_length_buckets = {},
					session_count_total = 0, session_total_active_ms = 0, session_durations = {},
					switches_to = { browser = 0 },
				}),
				brief = untouched({ session_count_total = 2, session_longest_ms = 0.5, session_longest_chars = 0.5,
					session_total_active_ms = 2, session_durations = {} }),
			})
		end)
	end)

	helpers.it("gives an application known by one table the zeros of all the others", function()
		Fixture.with({ rows = {
			row("agg_app_day_layouts", { "a", DAY, "seen once", "ergopti", 1 }),
			-- The smallest session is a record, and a session never timed is not.
			row("agg_app_day_session", { "a", DAY, "smallest", 1, 1, 1, 1, "[1]" }),
			row("agg_app_day_session", { "a", DAY, "untimed", 1, 0, 0, 0, "[]" }),
		} }, function(reader, db)
			assert_day(db, reader, {
				["seen once"] = untouched({ layouts_seen = { ergopti = 1 } }),
				smallest = untouched({ session_count_total = 1, session_longest_ms = 1, session_longest_chars = 1,
					session_total_active_ms = 1, session_durations = { 1 } }),
				untimed = untouched({ session_count_total = 1, session_total_active_ms = 0, session_durations = {} }),
			})
		end)
	end)

	helpers.it("keeps the totals beside a histogram the store damaged", function()
		local rows, expected = {}, {}
		for app, damaged in pairs({ cut = "{oops", number = "5", text = '"text"', nothing = "" }) do
			rows[#rows + 1] = row("agg_app_day_hourly", { "a", DAY, app, "09", 1, 2, 3, 4, damaged })
			rows[#rows + 1] = row("agg_app_day_hourly_min5", { "a", DAY, app, "09:05", 1, 2, 3, damaged })
			rows[#rows + 1] = row("agg_app_day_burst", { "a", DAY, app, 1, 2, 3, damaged, 4, 5, 6 })
			rows[#rows + 1] = row("agg_app_day_session", { "a", DAY, app, 1, 2, 3, 4, damaged })
			expected[app] = untouched({
				hourly = { ["09"] = { c = 1, e = 2, em = 3, es = 4, e_buckets = {} } },
				hourly_min5 = { ["09:05"] = { c = 1, e = 2, es = 3, e_buckets = {} } },
				burst_count_total = 1, burst_max_cpm = 2, burst_max_chars = 3, burst_inter_delay_count = 4,
				burst_inter_delay_sum = 5, burst_inter_delay_sumsq = 6, burst_length_buckets = {},
				session_count_total = 1, session_longest_ms = 2, session_longest_chars = 3, session_total_active_ms = 4,
				session_durations = {},
			})
		end
		Fixture.with({ rows = rows }, function(reader, db) assert_day(db, reader, expected) end)
	end)
end)

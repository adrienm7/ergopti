--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_aggregates.lua

--- ==============================================================================
--- MODULE: The Aggregate Rows The Writer Keeps
--- DESCRIPTION:
--- Every derived upsert written twice to a real database and read back: which
--- counters add up, which keep a record (the maximum, the first or last minute),
--- what a row that says nothing writes, and what each call answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")
local Json = require("core.text.engine.json")

local DEVICE = Store.DEVICE
local DAY = "2026-10-15"

local function with_writer(body)
	Store.with({ mode = Store.MODES[#Store.MODES] }, body)
end

--- One row as "column=value" text, NULL spelled out.
local function row(db, table_name, columns)
	local parts = {}
	for index, column in ipairs(columns) do
		parts[index] = "'" .. column .. "=' || coalesce(" .. column .. ", 'NULL')"
	end
	return Store.sql(db, "SELECT " .. table.concat(parts, " || ' ' || ") .. " FROM " .. table_name .. ";")
end

local function count(db, table_name)
	return Store.value(db, "SELECT count(*) FROM " .. table_name .. ";")
end

local function at(extra)
	extra.date, extra.app = DAY, "kate"
	return extra
end

--- method, table, columns, first row, second row, expected after both, and the
--- expected row for one that says nothing.
local UPSERTS = {
	{ "upsert_chars_class", "agg_app_day_chars_class",
		{ "device_id", "date", "app", "letter", "digit", "punct", "space", "other", "first_typed_min", "last_typed_min" },
		{ letter = 5.9, digit = 4, punct = 3, space = 2, other = 1, first_typed_min = "09:10", last_typed_min = "09:20" },
		{ letter = 10, digit = 10, punct = 10, space = 10, other = 10, first_typed_min = "10:00", last_typed_min = "08:00" },
		"letter=15 digit=14 punct=13 space=12 other=11 first_typed_min=09:10 last_typed_min=09:20",
		"letter=0 digit=0 punct=0 space=0 other=0 first_typed_min=NULL last_typed_min=NULL" },
	{ "upsert_errors", "agg_app_day_errors",
		{ "device_id", "date", "app", "bs_total", "cascade_count", "cascade_max_len", "recovery_sum_ms", "recovery_count" },
		{ bs_total = 5, cascade_count = 2, cascade_max_len = 9, recovery_sum_ms = 100.8, recovery_count = 3 },
		{ bs_total = 1, cascade_count = 1, cascade_max_len = 4, recovery_sum_ms = 1, recovery_count = 1 },
		"bs_total=6 cascade_count=3 cascade_max_len=9 recovery_sum_ms=101 recovery_count=4",
		"bs_total=0 cascade_count=0 cascade_max_len=0 recovery_sum_ms=0 recovery_count=0" },
	{ "upsert_ergo", "agg_app_day_ergo",
		{ "device_id", "date", "app", "same_finger_streak_max", "same_hand_streak_max", "auto_repeat_count",
			"focus_to_first_key_sum_ms", "focus_to_first_key_count" },
		{ same_finger_streak_max = 3, same_hand_streak_max = 8, auto_repeat_count = 2, focus_to_first_key_sum_ms = 500,
			focus_to_first_key_count = 1 },
		{ same_finger_streak_max = 5, same_hand_streak_max = 2, auto_repeat_count = 3, focus_to_first_key_sum_ms = 100,
			focus_to_first_key_count = 2 },
		"same_finger_streak_max=5 same_hand_streak_max=8 auto_repeat_count=5 focus_to_first_key_sum_ms=600"
			.. " focus_to_first_key_count=3",
		"same_finger_streak_max=0 same_hand_streak_max=0 auto_repeat_count=0 focus_to_first_key_sum_ms=0"
			.. " focus_to_first_key_count=0" },
	{ "upsert_app_bucket", "agg_app_day_buckets",
		{ "device_id", "date", "app", "bucket_ms", "time_sum", "credited", "hs_input_time_sum", "hs_input_credited",
			"llm_input_time_sum", "llm_input_credited" },
		{ bucket_ms = 0, time_sum = 100, credited = 2, hs_in_t = 30, hs_in_c = 1, llm_in_t = 40, llm_in_c = 3 },
		{ bucket_ms = 0, time_sum = 1, credited = 1, hs_in_t = 1, hs_in_c = 1, llm_in_t = 1, llm_in_c = 1 },
		"bucket_ms=0 time_sum=101 credited=3 hs_input_time_sum=31 hs_input_credited=2 llm_input_time_sum=41"
			.. " llm_input_credited=4",
		"bucket_ms=0 time_sum=0 credited=0 hs_input_time_sum=0 hs_input_credited=0 llm_input_time_sum=0"
			.. " llm_input_credited=0" },
	{ "upsert_kc_hold", "agg_app_day_kc_hold",
		{ "device_id", "date", "app", "keycode", "sum_ms", "count", "max_ms", "tap_count", "hold_count" },
		{ keycode = 58, sum_ms = 900, count = 3, max_ms = 600, tap_count = 2, hold_count = 1 },
		{ keycode = "58", sum_ms = 100, count = 1, max_ms = 100, tap_count = 1, hold_count = 0 },
		"keycode=58 sum_ms=1000 count=4 max_ms=600 tap_count=3 hold_count=1", nil },
	{ "upsert_layout", "agg_app_day_layouts", { "device_id", "date", "app", "layout", "count" },
		{ layout = "custom-layout", count = 7 }, { layout = "custom-layout", count = 2 }, "layout=custom-layout count=9", nil },
}

helpers.describe("metrics writer: one aggregate row per application-day", function()
	for _, case in ipairs(UPSERTS) do
		local method, table_name, columns, first, second, expected, empty = (unpack or table.unpack)(case)
		local head = "device_id=" .. DEVICE .. " date=" .. DAY .. " app=kate "

		helpers.it(method .. " adds the counts and keeps the records across two flushes", function()
			with_writer(function(writer, db)
				helpers.assert_eq(writer[method](DEVICE, at(first)), true)
				helpers.assert_eq(writer[method](DEVICE, at(second)), true)
				helpers.assert_eq(row(db, table_name, columns), head .. expected .. "\n")
			end)
		end)

		helpers.it(method .. " answers nothing for a row that is not a table or a closed store", function()
			with_writer(function(writer, db)
				helpers.assert_nil(writer[method](DEVICE, nil))
				helpers.assert_nil(writer[method](DEVICE, "row"))
				helpers.assert_eq(count(db, table_name), "0")
				writer.close_db()
				helpers.assert_nil(writer[method](DEVICE, at(first)))
			end)
		end)

		if empty then
			helpers.it(method .. " counts zero for what a row does not say", function()
				with_writer(function(writer, db)
					local bare = at({})
					if method == "upsert_app_bucket" then bare.bucket_ms = 0 end
					helpers.assert_eq(writer[method](DEVICE, bare), true)
					helpers.assert_eq(row(db, table_name, columns), head .. empty .. "\n")
				end)
			end)
		end
	end

	helpers.it("ignores a key without a code, a title without text and a layout without a name", function()
		with_writer(function(writer, db)
			helpers.assert_nil(writer.upsert_kc_hold(DEVICE, at({ count = 1 })))
			helpers.assert_nil(writer.upsert_kc_hold(DEVICE, at({ keycode = "capslock", count = 1 })))
			helpers.assert_nil(writer.upsert_layout(DEVICE, at({ count = 1 })))
			helpers.assert_nil(writer.upsert_layout(DEVICE, at({ layout = "", count = 1 })))
			helpers.assert_nil(writer.upsert_layout(DEVICE, at({ layout = 3, count = 1 })))
			helpers.assert_nil(writer.upsert_title(DEVICE, at({ c = 1 })))
			helpers.assert_nil(writer.upsert_title(DEVICE, at({ title = "", c = 1 })))
			helpers.assert_nil(writer.upsert_title(DEVICE, at({ title = 4, c = 1 })))
			for _, name in ipairs({ "agg_app_day_kc_hold", "agg_app_day_layouts", "agg_app_day_titles" }) do
				helpers.assert_eq(count(db, name), "0", name)
			end
		end)
	end)

	helpers.it("counts zero for a key hold or a layout that reports no number", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_kc_hold(DEVICE, at({ keycode = 30.9 })), true)
			helpers.assert_eq(row(db, "agg_app_day_kc_hold",
				{ "keycode", "sum_ms", "count", "max_ms", "tap_count", "hold_count" }),
				"keycode=30 sum_ms=0 count=0 max_ms=0 tap_count=0 hold_count=0\n")
			helpers.assert_eq(writer.upsert_layout(DEVICE, at({ layout = "azerty" })), true)
			helpers.assert_eq(row(db, "agg_app_day_layouts", { "layout", "count" }), "layout=azerty count=0\n")
		end)
	end)

	helpers.it("adds the switches of each pair of applications", function()
		with_writer(function(writer, db)
			local pair = { date = DAY, app_from = "kate", app_to = "firefox", count = 2.9 }
			helpers.assert_eq(writer.upsert_switch_to(DEVICE, pair), true)
			helpers.assert_eq(writer.upsert_switch_to(DEVICE, pair), true)
			helpers.assert_eq(writer.upsert_switch_to(DEVICE, { date = DAY, app_from = "kate", app_to = "vlc" }), true)
			helpers.assert_eq(Store.sql(db, "SELECT app_from, app_to, count FROM agg_app_day_switches_to ORDER BY app_to;"),
				"kate|firefox|4\nkate|vlc|0\n")
			helpers.assert_nil(writer.upsert_switch_to(DEVICE, "pair"))
			writer.close_db()
			helpers.assert_nil(writer.upsert_switch_to(DEVICE, pair))
		end)
	end)
end)

helpers.describe("metrics writer: a value that is absent or of the wrong kind", function()
	helpers.it("answers nothing for a row that is a number or a flag", function()
		with_writer(function(writer, db)
			local methods = { "upsert_title", "upsert_system_day", "upsert_switch_to", "upsert_session" }
			for _, case in ipairs(UPSERTS) do methods[#methods + 1] = case[1] end
			for _, method in ipairs(methods) do
				helpers.assert_nil(writer[method](DEVICE, 4), method)
				helpers.assert_nil(writer[method](DEVICE, true), method)
			end
			helpers.assert_eq(count(db, "agg_app_day_titles"), "0")
		end)
	end)

	helpers.it("keeps no first or last minute for one that is not a written time", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_chars_class(DEVICE, at({ first_typed_min = "", last_typed_min = 930 })), true)
			helpers.assert_eq(row(db, "agg_app_day_chars_class", { "first_typed_min", "last_typed_min" }),
				"first_typed_min=NULL last_typed_min=NULL\n")
		end)
	end)

	helpers.it("files a pause bucket without a threshold under zero", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_app_bucket(DEVICE, at({ time_sum = 4 })), true)
			helpers.assert_eq(row(db, "agg_app_day_buckets", { "bucket_ms", "time_sum" }), "bucket_ms=0 time_sum=4\n")
		end)
	end)
end)

helpers.describe("metrics writer: the hourly histograms", function()
	helpers.it("adds each hour and each five-minute slot, error buckets included", function()
		with_writer(function(writer, db)
			local hour = at({ hour = "09", c = 4, e = 2, em = 1, es = 1, e_buckets = { typo = 2 } })
			local slot = at({ slot = "09:05", c = 4, e = 2, es = 1, e_buckets = { typo = 2 } })
			for _ = 1, 2 do
				helpers.assert_eq(writer.upsert_hourly(DEVICE, hour), true)
				helpers.assert_eq(writer.upsert_hourly_min5(DEVICE, slot), true)
			end
			helpers.assert_eq(row(db, "agg_app_day_hourly", { "hour", "c", "e", "em", "es" }),
				"hour=09 c=8 e=4 em=2 es=2\n")
			helpers.assert_eq(row(db, "agg_app_day_hourly_min5", { "slot", "c", "e", "es" }), "slot=09:05 c=8 e=4 es=2\n")
			for _, name in ipairs({ "agg_app_day_hourly", "agg_app_day_hourly_min5" }) do
				helpers.assert_eq(Json.decode(Store.value(db, "SELECT e_buckets_json FROM " .. name .. ";")), { typo = 4 }, name)
			end
		end)
	end)

	helpers.it("counts zero and no hour for what a row does not say", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_hourly(DEVICE, at({})), true)
			helpers.assert_eq(writer.upsert_hourly_min5(DEVICE, at({})), true)
			helpers.assert_eq(row(db, "agg_app_day_hourly", { "hour", "c", "e", "em", "es" }), "hour= c=0 e=0 em=0 es=0\n")
			helpers.assert_eq(row(db, "agg_app_day_hourly_min5", { "slot", "c", "e", "es" }), "slot= c=0 e=0 es=0\n")
			helpers.assert_nil(writer.upsert_hourly(DEVICE, 1))
			helpers.assert_nil(writer.upsert_hourly_min5(DEVICE, 1))
			writer.close_db()
			helpers.assert_nil(writer.upsert_hourly(DEVICE, at({})))
			helpers.assert_nil(writer.upsert_hourly_min5(DEVICE, at({})))
		end)
	end)
end)

helpers.describe("metrics writer: bursts, sessions and titles", function()
	local COLUMNS = { "count_total", "max_cpm", "max_chars", "inter_delay_count", "inter_delay_sum",
		"inter_delay_sumsq" }

	helpers.it("keeps the burst records and merges the length histogram", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_burst(DEVICE, at({ count_total = 2, max_cpm = 410.5, max_chars = 30,
				inter_count = 4, inter_sum = 800, inter_sumsq = 90000,
				length_buckets = { ["1-5"] = 2.9, ["6+"] = 1, none = 0, bad = "x" } })), true)
			helpers.assert_eq(writer.upsert_burst(DEVICE, at({ count_total = 1, max_cpm = 90, max_chars = 40,
				inter_count = 1, inter_sum = 1, inter_sumsq = 1, length_buckets = { ["1-5"] = 1 } })), true)
			helpers.assert_eq(row(db, "agg_app_day_burst", COLUMNS),
				"count_total=3 max_cpm=410.5 max_chars=40 inter_delay_count=5 inter_delay_sum=801 inter_delay_sumsq=90001\n")
			helpers.assert_eq(Json.decode(Store.value(db, "SELECT length_buckets_json FROM agg_app_day_burst;")),
				{ ["1-5"] = 3, ["6+"] = 1 })
		end)
	end)

	helpers.it("writes an empty burst as zeros with an empty histogram", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_burst(DEVICE, at({})), true)
			helpers.assert_eq(row(db, "agg_app_day_burst", COLUMNS),
				"count_total=0 max_cpm=0.0 max_chars=0 inter_delay_count=0 inter_delay_sum=0 inter_delay_sumsq=0\n")
			helpers.assert_eq(Store.value(db, "SELECT length_buckets_json FROM agg_app_day_burst;"), "{}")
			helpers.assert_nil(writer.upsert_burst(DEVICE, 1))
			writer.close_db()
			helpers.assert_nil(writer.upsert_burst(DEVICE, at({})))
		end)
	end)

	helpers.it("adds the typing sessions, keeps the longest and caps the sampled durations", function()
		with_writer(function(writer, db)
			local cap = require("metrics.engine.aggregator.helpers").SESSION_DURATIONS_CAP
			local many = {}
			for index = 1, cap do many[index] = index end
			helpers.assert_eq(writer.upsert_session(DEVICE, at({ count_total = 2, longest_ms = 500, longest_chars = 9,
				total_active_ms = 700, durations = { 500.9, "200", "x" } })), true)
			local columns = { "count_total", "longest_ms", "longest_chars", "total_active_ms" }
			helpers.assert_eq(Store.value(db, "SELECT durations_json FROM agg_app_day_session;"), "[500,200,0]")
			helpers.assert_eq(writer.upsert_session(DEVICE, at({ count_total = 1, longest_ms = 100, longest_chars = 12,
				total_active_ms = 100, durations = many })), true)
			helpers.assert_eq(row(db, "agg_app_day_session", columns),
				"count_total=3 longest_ms=500 longest_chars=12 total_active_ms=800\n")
			helpers.assert_eq(#Json.decode(Store.value(db, "SELECT durations_json FROM agg_app_day_session;")), cap)
		end)
	end)

	helpers.it("writes a session row that reports nothing as zeros", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_session(DEVICE, at({})), true)
			helpers.assert_eq(row(db, "agg_app_day_session",
				{ "count_total", "longest_ms", "longest_chars", "total_active_ms", "durations_json" }),
				"count_total=0 longest_ms=0 longest_chars=0 total_active_ms=0 durations_json=[]\n")
			helpers.assert_nil(writer.upsert_session(DEVICE, 1))
			writer.close_db()
			helpers.assert_nil(writer.upsert_session(DEVICE, at({})))
		end)
	end)

	helpers.it("adds a title's counters and keeps only the day's most used titles", function()
		with_writer(function(writer, db)
			local cap = require("metrics.engine.aggregator.helpers").TITLE_CAP_PER_APP_DAY
			helpers.assert_eq(writer.upsert_title(DEVICE, at({ title = "glance" })), true)
			helpers.assert_eq(row(db, "agg_app_day_titles", { "title", "c", "ms" }), "title=glance c=0 ms=0\n")
			for index = 1, cap do
				helpers.assert_eq(writer.upsert_title(DEVICE, at({ title = "work " .. index, c = 2, ms = 10 })), true)
			end
			helpers.assert_eq(writer.upsert_title(DEVICE, at({ title = "work 1", c = 3.9, ms = 5.9 })), true)
			helpers.assert_eq(count(db, "agg_app_day_titles"), tostring(cap))
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM agg_app_day_titles WHERE title='glance';"), "0")
			helpers.assert_eq(Store.value(db, "SELECT c || '/' || ms FROM agg_app_day_titles WHERE title='work 1';"), "5/15")
			writer.close_db()
			helpers.assert_nil(writer.upsert_title(DEVICE, at({ title = "late", c = 1 })))
		end)
	end)
end)

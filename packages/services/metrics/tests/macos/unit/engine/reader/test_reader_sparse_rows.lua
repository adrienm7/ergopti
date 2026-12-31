--- tests/unit/metrics/engine/reader/test_reader_sparse_rows.lua

--- ==============================================================================
--- MODULE: An Application Day With Nothing But Its Name
--- DESCRIPTION:
--- A table may hold a row for a day whose counters were never written, or whose
--- stored list is damaged. The dashboard must show zero there, keep the other
--- tables of the day, and the log must name the table that could not be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_reader = require("tests.support.metrics.reader_fixture")

local DAY = "2026-11-04"

local function bare(fields)
	local row = { date = DAY, app = "Editor" }
	for name, value in pairs(fields or {}) do row[name] = value end
	return row
end

-- One row a statement, with only what the row is filed under
local BARE_ROWS = {
	app_day = bare(), buckets = bare({ bucket_ms = 500 }), burst = bare({ source_rows = 1 }), session = bare(),
	chars_class = bare(), errors = bare(), ergo = bare(), layouts = bare({ layout = "fr" }),
	kc_hold = bare({ keycode = 12 }), titles = bare({ title = "Notes" }), hourly = bare({ hour = 9 }),
	hourly_min5 = bare({ slot = 3 }), switches_to = bare({ app_to = "Mail" }),
}

-- The counters that start at zero, and the lists that start empty
local COUNTERS = [[
	app_time_ms auto_repeat_count bs_total burst_count_total burst_inter_delay_count burst_inter_delay_sum
	burst_inter_delay_sumsq burst_max_chars burst_max_cpm cascade_count_total cascade_max_len char_digit
	char_letter char_other char_punct char_space chars hs_chars hs_input_chars hs_suggested hs_triggers
	llm_chars llm_input_chars llm_suggested llm_triggers pauses recovery_time_count recovery_time_sum_ms
	same_finger_streak_max same_hand_streak_max session_count_total session_longest_chars session_longest_ms
	session_total_active_ms think_time time
]]
local LISTS = [[
	burst_length_buckets credited_buckets hourly hourly_min5 hs_input_credited_buckets hs_input_time_buckets
	kc_hold layouts_seen llm_input_credited_buckets llm_input_time_buckets media_hold media_keys
	session_durations time_buckets win_titles
]]

local EMPTY_DAY = {}
for name in COUNTERS:gmatch("%S+") do EMPTY_DAY[name] = 0 end
for name in LISTS:gmatch("%S+") do EMPTY_DAY[name] = {} end

local FILED_AS_ZERO = {
	focus_to_first_key_sum_ms = 0, focus_to_first_key_count = 0,
	layouts_seen = { fr = 0 }, kc_hold = { ["12"] = { s = 0, n = 0, m = 0, tap = 0, hold = 0 } },
	win_titles = { Notes = { c = 0, ms = 0 } }, switches_to = { Mail = 0 },
	hourly = { [9] = { c = 0, e = 0, em = 0, es = 0, e_buckets = {} } },
	hourly_min5 = { [3] = { c = 0, e = 0, es = 0, e_buckets = {} } },
	time_buckets = { ["500"] = 0 }, credited_buckets = { ["500"] = 0 }, hs_input_time_buckets = { ["500"] = 0 },
	hs_input_credited_buckets = { ["500"] = 0 }, llm_input_time_buckets = { ["500"] = 0 },
	llm_input_credited_buckets = { ["500"] = 0 },
}

--- Reads the manifest over rows filed under the name of their statement.
--- @return table manifest, boolean complete, string log
local function manifest_of(rows, refused, first_day)
	local world, lines = { refuse = refused }, {}
	local manifest, complete
	with_reader(world, function(_, sql) return rows[sql:match("^<manifest%.([%w_]+):")] or {} end, function(reader)
		package.loaded["core.logger.engine.logger"].error = function(_, message, ...)
			lines[#lines + 1] = string.format(message, ...)
		end
		manifest, complete = reader.read_manifest("/db", first_day)
	end)
	return manifest, complete, table.concat(lines, "\n"), world
end

helpers.describe("an application day whose counters were never written", function()
	helpers.it("reads as zero in every table", function()
		local rows, expected = {}, {}
		for name, row in pairs(BARE_ROWS) do rows[name] = { row } end
		for name, value in pairs(EMPTY_DAY) do expected[name] = value end
		for name, value in pairs(FILED_AS_ZERO) do expected[name] = value end
		local manifest, complete, log = manifest_of(rows)
		helpers.assert_eq({ complete, log }, { true, "" })
		helpers.assert_eq(manifest[DAY].Editor, expected)
	end)

	helpers.it("reads as zero for the tables that have no row of it", function()
		for _, only in ipairs({ "chars_class", "errors" }) do
			helpers.assert_eq(manifest_of({ [only] = { bare() } })[DAY].Editor, EMPTY_DAY, only)
		end
	end)
end)

helpers.describe("the records of an application day kept by several devices", function()
	helpers.it("are the highest of all, whichever device comes first", function()
		local app = manifest_of({
			burst = { bare({ max_cpm = 500, max_chars = 90, source_rows = 1 }), bare({ max_cpm = 400, max_chars = 9, source_rows = 1 }) },
			session = { bare({ longest_ms = 900, longest_chars = 50 }), bare({ longest_ms = 800, longest_chars = 5 }) },
		})[DAY].Editor
		helpers.assert_eq({ app.burst_max_cpm, app.burst_max_chars, app.session_longest_ms, app.session_longest_chars },
			{ 500, 90, 900, 50 })
	end)
end)

helpers.describe("a table of the statistics", function()
	for statement, column in pairs({ burst = "length_buckets_json", session = "durations_json",
		hourly = "e_buckets_json", hourly_min5 = "e_buckets_json" }) do
		helpers.it("keeps its totals when a stored list is another value: " .. statement, function()
			local row = bare({ [column] = "5", source_rows = 1, hour = 9, slot = 3, count_total = 4, c = 4 })
			local manifest, complete, log = manifest_of({ [statement] = { row, row } })
			helpers.assert_eq({ complete, log }, { true, "" })
			local app = manifest[DAY].Editor
			helpers.assert_eq(app.burst_count_total + app.session_count_total + (app.hourly[9] or { c = 0 }).c
				+ (app.hourly_min5[3] or { c = 0 }).c, 8)
		end)
	end

	for statement, name in pairs({
		app_day = "agg_app_day", buckets = "agg_app_day_buckets", burst = "agg_app_day_burst",
		session = "agg_app_day_session", chars_class = "agg_app_day_chars_class", errors = "agg_app_day_errors",
		ergo = "agg_app_day_ergo", layouts = "agg_app_day_layouts", kc_hold = "agg_app_day_kc_hold",
		media_keys = "ngram_media_keys", media_hold = "agg_app_day_media_hold", titles = "agg_app_day_titles",
		hourly = "agg_app_day_hourly", hourly_min5 = "agg_app_day_hourly_min5",
		switches_to = "agg_app_day_switches_to", system_day = "agg_system_day",
	}) do
		helpers.it("is named in the log when it cannot be read: " .. name, function()
			local _, complete, log = manifest_of({}, "<manifest." .. statement .. ":")
			helpers.assert_eq(complete, false)
			helpers.assert_true(log:find("Query failed (" .. name .. "): ", 1, true) ~= nil, log)
			helpers.assert_nil(log:find("\n", 1, true), "one table, one line")
		end)
	end

	helpers.it("is read from the first day asked when no last day is", function()
		local _, _, _, world = manifest_of({}, nil, "2026-11-01")
		for _, sql in ipairs(world.sql) do
			helpers.assert_true(sql:find("date >= '2026-11-01'", 1, true) ~= nil, sql)
		end
	end)
end)

--- tests/unit/metrics/engine/storage/test_reader_projection_values.lua

--- ==============================================================================
--- MODULE: Dashboard Projection Values
--- DESCRIPTION:
--- Feeds the reader distinct numbers per column and states where each lands in
--- the dashboard answer, how rows of several devices add up, which days a
--- request covers and when the projection says it is incomplete.
--- ==============================================================================

local helpers = require("tests.helpers")

local DAY = "2026-11-04"

--- Loads the reader over scripted rows.
--- @param world table { rows = { key = rows }, refuse = key|nil, sql = {} }
--- @param body function Receives the reader.
local function with_reader(world, body)
	world.sql, world.closed = {}, 0
	helpers.with_fresh_modules({ "metrics.engine.reader.sqlite_reader", "metrics.engine.queries",
		"core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["metrics.engine.queries"] = { render = function(name, _, params)
			params = params or {}
			return "<" .. name .. ":" .. (params.table or "") .. ">" .. (params.where or "")
		end }
		body(helpers.load_with_stubs("metrics.engine.reader.sqlite_reader", { sqlite3 = {
			OPEN_READONLY = 1,
			open = function()
				if world.no_db then return nil, "locked" end
				return {
					exec = function() return 0 end,
					close = function() world.closed = world.closed + 1 end,
					nrows = function(_, sql)
						table.insert(world.sql, sql)
						if world.refuse and sql:find(world.refuse, 1, true) then error("refused " .. world.refuse) end
						local rows = {}
						for key, value in pairs(world.rows) do
							if sql:find(key, 1, true) then rows = value end
						end
						local index = 0
						return function() index = index + 1 return rows[index] end
					end,
				}
			end,
		} }))
	end)
end

local function row(fields)
	fields.date, fields.app = fields.date or DAY, fields.app or "Editor"
	return fields
end

local MANIFEST_ROWS = {
	["<manifest.app_day:>"] = { row({ chars = 1, pauses = 2, time_ms = 3, think_time_ms = 4, hs_chars = 5,
		llm_chars = 6, hs_triggers = 7, llm_triggers = 8, hs_suggested = 9, llm_suggested = 10,
		hs_input_chars = 11, llm_input_chars = 12, app_time_ms = 13, category = "Work" }) },
	["<manifest.buckets:>"] = {
		row({ bucket_ms = 100, time_sum = 1, credited = 2, hs_in_t = 3, hs_in_c = 4, llm_in_t = 5, llm_in_c = 6 }),
		row({ bucket_ms = 100, time_sum = 10, credited = 20, hs_in_t = 30, hs_in_c = 40, llm_in_t = 50, llm_in_c = 60 }),
	},
	["<manifest.burst:>"] = {
		row({ count_total = 1, max_cpm = 500, max_chars = 9, inter_count = 2, inter_sum = 3, inter_sumsq = 4,
			length_buckets_json = '{"5":2}', source_rows = 1 }),
		row({ count_total = 10, max_cpm = 400, max_chars = 90, inter_count = 20, inter_sum = 30, inter_sumsq = 40,
			length_buckets_json = '{"5":3,"7":1}', source_rows = 2 }),
	},
	["<manifest.session:>"] = {
		row({ count_total = 1, longest_ms = 900, longest_chars = 5, total_active_ms = 10, durations_json = "[1,2]" }),
		row({ count_total = 2, longest_ms = 800, longest_chars = 50, total_active_ms = 20, durations_json = "[3]" }),
	},
	["<manifest.chars_class:>"] = { row({ letter = 1, digit = 2, punct = 3, space = 4, other = 5,
		first_min = 60, last_min = 90 }) },
	["<manifest.errors:>"] = { row({ bs_total = 1, cascade_count = 2, cascade_max_len = 3, recovery_sum = 4,
		recovery_count = 5 }) },
	["<manifest.ergo:>"] = { row({ f_max = 1, h_max = 2, ar_count = 3, focus_sum = 4, focus_count = 5 }) },
	["<manifest.layouts:>"] = { row({ layout = "fr", count = 2 }), row({ layout = "fr", count = 3 }) },
	["<manifest.kc_hold:>"] = { row({ keycode = 12, s = 1, c = 2, mx = 3, t = 4, h = 5 }) },
	["<manifest.titles:>"] = { row({ title = "Notes", c = 2, ms = 30 }) },
	["<manifest.hourly:>"] = {
		row({ hour = 9, c = 1, e = 2, em = 3, es = 4, e_buckets_json = '{"a":1}', source_rows = 2 }),
		row({ hour = 9, c = 10, e = 20, em = 30, es = 40, e_buckets_json = '{"a":5}', source_rows = 1 }),
	},
	["<manifest.hourly_min5:>"] = {
		row({ slot = 3, c = 1, e = 2, es = 4, e_buckets_json = '{"a":1}', source_rows = 3 }),
		row({ slot = 3, c = 10, e = 20, es = 40, e_buckets_json = '{"a":5}', source_rows = 1 }),
	},
	["<manifest.switches_to:>"] = { row({ app_to = "Mail", count = 4 }) },
}

local APP_VALUES = {
	chars = 1, pauses = 2, time = 3, think_time = 4, hs_chars = 5, llm_chars = 6, hs_triggers = 7,
	llm_triggers = 8, hs_suggested = 9, llm_suggested = 10, hs_input_chars = 11, llm_input_chars = 12,
	app_time_ms = 13, category = "Work",
	burst_count_total = 11, burst_max_cpm = 500, burst_max_chars = 90, burst_inter_delay_count = 22,
	burst_inter_delay_sum = 33, burst_inter_delay_sumsq = 44, burst_length_buckets = { ["5"] = 8, ["7"] = 2 },
	session_count_total = 3, session_longest_ms = 900, session_longest_chars = 50, session_total_active_ms = 30,
	session_durations = { 1, 2, 3 },
	char_letter = 1, char_digit = 2, char_punct = 3, char_space = 4, char_other = 5,
	first_typed_min = 60, last_typed_min = 90,
	bs_total = 1, cascade_count_total = 2, cascade_max_len = 3, recovery_time_sum_ms = 4, recovery_time_count = 5,
	same_finger_streak_max = 1, same_hand_streak_max = 2, auto_repeat_count = 3,
	focus_to_first_key_sum_ms = 4, focus_to_first_key_count = 5,
	layouts_seen = { fr = 5 }, kc_hold = { ["12"] = { s = 1, n = 2, m = 3, tap = 4, hold = 5 } },
	win_titles = { Notes = { c = 2, ms = 30 } },
	hourly = { [9] = { c = 11, e = 22, em = 33, es = 44, e_buckets = { a = 7 } } },
	hourly_min5 = { [3] = { c = 11, e = 22, es = 44, e_buckets = { a = 8 } } },
	time_buckets = { ["100"] = 11 }, credited_buckets = { ["100"] = 22 },
	hs_input_time_buckets = { ["100"] = 33 }, hs_input_credited_buckets = { ["100"] = 44 },
	llm_input_time_buckets = { ["100"] = 55 }, llm_input_credited_buckets = { ["100"] = 66 },
	switches_to = { Mail = 4 }, media_keys = {}, media_hold = {},
}

helpers.describe("dashboard manifest values", function()
	helpers.it("places every column and adds the rows of every device", function()
		local world = { rows = MANIFEST_ROWS }
		with_reader(world, function(Reader)
			local manifest, complete = Reader.read_manifest("db")
			helpers.assert_eq(complete, true)
			helpers.assert_eq(manifest[DAY].Editor, APP_VALUES)
			helpers.assert_eq(world.closed, 1)
		end)
	end)

	helpers.it("filters on the requested days and quotes them", function()
		local world = { rows = {} }
		with_reader(world, function(Reader)
			Reader.read_manifest("db", "2026-11-01", "2026-11-03")
			helpers.assert_eq(world.sql[1], "<manifest.app_day:> WHERE date >= '2026-11-01' AND date <= '2026-11-03'")
			world.sql = {}
			Reader.read_manifest("db", "", "")
			helpers.assert_eq(world.sql[1], "<manifest.app_day:>")
		end)
	end)

	helpers.it("says incomplete when the database cannot be opened", function()
		with_reader({ rows = {}, no_db = true }, function(Reader)
			local manifest, complete = Reader.read_manifest("db")
			helpers.assert_eq({ manifest, complete }, { {}, false })
			local ngrams, whole = Reader.read_ngrams("db")
			helpers.assert_eq(whole, false)
			helpers.assert_eq(next(ngrams.c), nil)
			local _, studio = Reader.read_studio_ngrams("db")
			helpers.assert_eq(studio, false)
			local _, today = Reader.read_today_split("db", nil, nil, nil, nil, DAY)
			helpers.assert_eq(today, false)
			local print_, why = Reader.fingerprint("db", DAY)
			helpers.assert_eq({ print_, why }, { nil, "db.sqlite could not be opened" })
		end)
	end)

	helpers.it("splits a paced read into windows of thirty days inside the request", function()
		local world = { rows = { ["FROM agg_app_day)"] = { { lo = "2026-01-01", hi = "2026-03-10" } } } }
		with_reader(world, function(Reader)
			local function windows(from, to)
				world.sql = {}
				local _, complete = Reader.read_manifest("db", from, to, { pause = function() end })
				local found = {}
				for _, sql in ipairs(world.sql) do
					if sql:find("<manifest.app_day:>", 1, true) == 1 then found[#found + 1] = sql:sub(20) end
				end
				return found, complete
			end
			helpers.assert_eq((windows()), {
				" WHERE date >= '2026-01-01' AND date <= '2026-01-30'",
				" WHERE date >= '2026-01-31' AND date <= '2026-03-01'",
				" WHERE date >= '2026-03-02' AND date <= '2026-03-10'",
			})
			helpers.assert_eq((windows("2026-03-09", "2026-12-31")),
				{ " WHERE date >= '2026-03-09' AND date <= '2026-03-10'" })
			helpers.assert_eq((windows("2025-01-01", "2026-01-01")),
				{ " WHERE date >= '2026-01-01' AND date <= '2026-01-01'" })
			local none, complete = windows("2027-01-01")
			helpers.assert_eq({ none, complete }, { {}, true })
		end)
	end)

	helpers.it("refuses an unreadable or half-read history bound", function()
		for _, bounds in ipairs({ { lo = "2026-02-30", hi = "2026-03-10" }, { lo = "2026-01-01" } }) do
			with_reader({ rows = { ["FROM agg_app_day)"] = { bounds } } }, function(Reader)
				local manifest, complete = Reader.read_manifest("db", nil, nil, { pause = function() end })
				helpers.assert_eq({ manifest, complete }, { {}, false })
			end)
		end
	end)
end)

helpers.describe("calendar days", function()
	helpers.it("crosses month, year and leap boundaries", function()
		with_reader({ rows = {} }, function(Reader)
			for day, following in pairs({
				["2026-01-31"] = "2026-02-01", ["2026-02-28"] = "2026-03-01", ["2028-02-28"] = "2028-02-29",
				["2100-02-28"] = "2100-03-01", ["2000-02-28"] = "2000-02-29", ["2026-04-30"] = "2026-05-01",
				["2026-12-31"] = "2027-01-01", ["2026-06-15"] = "2026-06-16",
			}) do
				helpers.assert_eq(Reader.next_day(day), following, day)
			end
			for _, bad in ipairs({ "2026-13-01", "2026-04-31", "2026-04-00", "26-04-01", "9999-12-31" }) do
				helpers.assert_eq(pcall(Reader.next_day, bad), false, bad)
			end
		end)
	end)

	helpers.it("splits a request at today", function()
		with_reader({ rows = {} }, function(Reader)
			local function split(from, to, today) return Reader.split_bounds(from, to, today or DAY) end
			helpers.assert_eq(split(nil, nil), { includes_today = true, historical_end = "2026-11-03" })
			helpers.assert_eq(split("", ""), { includes_today = true, historical_end = "2026-11-03" })
			helpers.assert_eq(split(DAY, DAY), { includes_today = true, historical_end = "2026-11-03" })
			helpers.assert_eq(split("2026-11-05", nil).includes_today, false)
			helpers.assert_eq(split(nil, "2026-11-02"), { includes_today = false, historical_end = "2026-11-02" })
			helpers.assert_eq(split(nil, "2026-12-01").historical_end, "2026-11-03")
			helpers.assert_eq(split(nil, nil, "2026-01-01").historical_end, "2025-12-31")
			helpers.assert_eq(split(nil, nil, "2026-03-01").historical_end, "2026-02-28")
		end)
	end)
end)

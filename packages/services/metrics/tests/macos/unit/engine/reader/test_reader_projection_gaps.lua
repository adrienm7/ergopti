--- tests/unit/metrics/engine/reader/test_reader_projection_gaps.lua

--- ==============================================================================
--- MODULE: Dashboard Reads Over Sparse, Damaged And Refused Data
--- DESCRIPTION:
--- What the dashboard is answered when stored counters are absent, a stored blob
--- is damaged, a table refuses to be read or the database cannot be opened, and
--- how often a paced read gives the hand back.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_reader = require("tests.support.metrics.reader_fixture")

local DAY = "2026-11-04"

--- The rows of one manifest statement, nothing for the others.
local function manifest_rows(world, sql)
	return world.rows[sql:match("^<manifest%.([%w_]+):")] or {}
end

--- Reads the whole manifest over `rows`, one list per statement name.
local function manifest_of(rows)
	local answer, complete
	with_reader({ rows = rows }, manifest_rows, function(reader)
		answer, complete = reader.read_manifest("/db")
	end)
	return answer, complete
end

helpers.describe("a counter the store does not hold reads as zero", function()
	local bare = { date = DAY, app = "Editor" }

	helpers.it("in every per-app total", function()
		local manifest, complete = manifest_of({
			app_day = { bare }, session = { bare }, ergo = { bare },
		})
		local app = manifest[DAY].Editor
		helpers.assert_eq(complete, true)
		helpers.assert_eq({ app.app_time_ms, app.session_longest_ms, app.session_longest_chars,
			app.session_total_active_ms, app.focus_to_first_key_count, app.focus_to_first_key_sum_ms },
			{ 0, 0, 0, 0, 0, 0 })
	end)

	helpers.it("in pause buckets and hourly figures", function()
		local manifest = manifest_of({
			buckets = { { date = DAY, app = "Editor", bucket_ms = 500 } },
			hourly = { { date = DAY, app = "Editor", hour = "09", e_buckets_json = "blob", source_rows = 2 } },
			hourly_min5 = { { date = DAY, app = "Editor", slot = "09:05" } },
		})
		local app = manifest[DAY].Editor
		helpers.assert_eq(app.credited_buckets["500"], 0)
		helpers.assert_eq(app.hourly["09"].c, 0)
		helpers.assert_eq(app.hourly_min5["09:05"].c, 0)
	end)

	helpers.it("and an hourly error histogram adds up from nothing", function()
		local answer
		with_reader({ rows = {
			hourly = { { date = DAY, app = "Editor", hour = "09", c = 4, e_buckets_json = "x", source_rows = 2 } },
		} }, manifest_rows, function(reader)
			require("hs.json").decode = function() return { ["500"] = 3 } end
			answer = reader.read_manifest("/db")
		end)
		helpers.assert_eq(answer[DAY].Editor.hourly["09"].e_buckets["500"], 6)
	end)
end)

helpers.describe("a damaged or refused source", function()
	helpers.it("skips an unreadable burst histogram and keeps the manifest complete", function()
		local answer, complete
		with_reader({ rows = {
			burst = { { date = DAY, app = "Editor", count_total = 5, length_buckets_json = "{", source_rows = 1 } },
		} }, manifest_rows, function(reader)
			require("hs.json").decode = function() error("unexpected end of JSON") end
			answer, complete = reader.read_manifest("/db")
		end)
		helpers.assert_eq(complete, true)
		helpers.assert_eq(answer[DAY].Editor.burst_count_total, 5)
		helpers.assert_eq(next(answer[DAY].Editor.burst_length_buckets), nil)
	end)

	--- Runs a read and returns what the log was told.
	local function errors_of(world, rows_for, read)
		local logged = {}
		with_reader(world, rows_for, function(reader)
			package.loaded["core.logger.engine.logger"].error = function(_, message, ...)
				logged[#logged + 1] = string.format(message, ...)
			end
			read(reader)
		end)
		return table.concat(logged, "\n")
	end

	for _, case in ipairs({
		{ "agg_app_day_ergo", "<manifest.ergo:", function(reader) reader.read_manifest("/db") end },
		{ "agg_system_day", "<manifest.system_day:", function(reader) reader.read_manifest("/db") end },
		{ "events_system(physical_press, today)", "SELECT app, ",
			function(reader) reader.read_today_split("/db", nil, nil, nil, nil, DAY) end },
	}) do
		helpers.it("names " .. case[1] .. " in the log when that read is refused", function()
			local log = errors_of({ rows = {}, refuse = case[2] }, manifest_rows, case[3])
			helpers.assert_true(log:find("Query failed (" .. case[1] .. ")", 1, true) ~= nil, log)
		end)
	end

	helpers.it("names a stored day that is not text as an invalid date", function()
		local complete
		local log = errors_of({ rows = {} }, function(_, sql)
			return sql:find("SELECT DISTINCT date FROM ngram_chars", 1, true) and { { date = 20261104 } } or {}
		end, function(reader)
			local _
			_, complete = reader.read_ngrams("/db", nil, nil, nil, { pause = function() end })
		end)
		helpers.assert_eq(complete, false)
		helpers.assert_true(log:find("invalid n-gram date", 1, true) ~= nil, log)
	end)

	helpers.it("answers an incomplete hotstring count when the database cannot be opened", function()
		local usage
		with_reader({ rows = {}, no_db = true }, manifest_rows, function(reader)
			usage = reader.read_hotstring_usage("/db", {}, {
				decrypt = function(value) return value end, vault_state = function() return "open" end,
			}, { pause = function() end })
		end)
		helpers.assert_eq(usage.incomplete, true)
		helpers.assert_eq(#usage.rows, 0)
	end)
end)

helpers.describe("a paced read", function()
	--- Pauses of a paced read whose one day holds `count` rows of one table.
	local function bounded(count)
		local rows = {}
		for index = 1, count do rows[index] = { date = DAY, app = "a" .. index } end
		local pauses = 0
		with_reader({ rows = {} }, function(_, sql)
			if sql:find("SELECT (SELECT MIN(date)", 1, true) then return { { lo = DAY, hi = DAY } } end
			return sql:find("^<manifest%.app_day:") and rows or {}
		end, function(reader)
			reader.read_manifest("/db", nil, nil, { pause = function() pauses = pauses + 1 end })
		end)
		return pauses
	end

	helpers.it("gives the hand back once more per 256 rows, not at every row", function()
		helpers.assert_eq(bounded(600) - bounded(1), 2)
	end)

	helpers.it("still reads every day when the end date is left empty", function()
		local manifest
		with_reader({ rows = {} }, function(_, sql)
			if sql:find("SELECT (SELECT MIN(date)", 1, true) then return { { lo = DAY, hi = DAY } } end
			return sql:find("^<manifest%.app_day:") and { { date = DAY, app = "Editor", chars = 7 } } or {}
		end, function(reader)
			manifest = reader.read_manifest("/db", "", "", { pause = function() end })
		end)
		helpers.assert_eq(manifest[DAY] and manifest[DAY].Editor.chars, 7)
	end)
end)

helpers.describe("the calendar the reader walks", function()
	for _, case in ipairs({
		{ "2026-04-30", "2026-05-01" }, { "2026-06-30", "2026-07-01" }, { "2026-09-30", "2026-10-01" },
		{ "2026-11-30", "2026-12-01" }, { "2026-05-30", "2026-05-31" },
	}) do
		helpers.it("follows " .. case[1] .. " with " .. case[2], function()
			with_reader({ rows = {} }, manifest_rows, function(reader)
				helpers.assert_eq(reader.next_day(case[1]), case[2])
			end)
		end)
	end
end)

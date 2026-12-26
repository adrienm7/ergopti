--- tests/unit/metrics/engine/storage/test_reader_real_store_ranges.lua

--- ==============================================================================
--- MODULE: Reader Ranges and Completeness on a Real Store
--- DESCRIPTION:
--- What the dashboards are given for a range of days: which days are counted,
--- whether the answer is certified complete, and the zero every counter without
--- a row reads as.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_store = require("tests.support.metrics.sqlite_cli_fixture")

local PACER = { pause = function() end }

local function token(date, text, count)
	return string.format("INSERT INTO ngram_chars(device_id,date,app,token,c) VALUES('d','%s','Editor','%s',%d);",
		date, text, count)
end

local function day_after_today()
	return os.date("%Y-%m-%d", os.time() + 86400)
end

local function counts(dictionary)
	local out = {}
	for text, item in pairs(dictionary) do out[text] = item.c end
	return out
end

helpers.describe("reader n-grams: the days counted", function()
	local days = token("2026-01-01", "a", 1) .. token("2026-01-02", "b", 2) .. token("2026-01-03", "c", 3)
	for _, case in ipairs({
		{ name = "no bound", expected = { a = 1, b = 2, c = 3 } },
		{ name = "a first day", first = "2026-01-02", expected = { b = 2, c = 3 } },
		{ name = "a last day", last = "2026-01-02", expected = { a = 1, b = 2 } },
		{ name = "both days", first = "2026-01-02", last = "2026-01-02", expected = { b = 2 } },
	}) do
		helpers.it("counts the same days at once and day by day with " .. case.name, function()
			with_store(function(reader, world)
				world.write(days)
				for _, mode in ipairs({ "whole", "paced" }) do
					local out, complete = reader.read_ngrams(world.path, case.first, case.last, nil,
						mode == "paced" and PACER or nil)
					helpers.assert_eq({ counts(out.c), complete }, { case.expected, true }, mode)
				end
			end)
		end)
	end

	helpers.it("does not certify a store holding a day the calendar does not have", function()
		with_store(function(reader, world)
			world.write(token("2026-13-40", "a", 1))
			local _, complete = reader.read_ngrams(world.path, nil, nil, nil, PACER)
			helpers.assert_eq(complete, false)
		end)
	end)

	helpers.it("counts days still to come when only a later first day is asked", function()
		with_store(function(reader, world)
			local tomorrow = day_after_today()
			world.write(token(tomorrow, "a", 4))
			local out, complete = reader.read_range_split_today(world.path, tomorrow, nil)
			helpers.assert_eq({ counts(out.historical.c), complete }, { { a = 4 }, true })
		end)
	end)

	helpers.it("does not certify a range whose days to come could not all be read", function()
		with_store(function(reader, world)
			world.write(token("2999-99-99", "a", 1))
			local _, complete = reader.read_range_split_today(world.path, nil, "9999-12-31", nil, PACER)
			helpers.assert_eq(complete, false)
		end)
	end)

	helpers.it("gives the n-gram studio every stored character once", function()
		with_store(function(reader, world)
			world.write(token("2026-01-01", "a", 1) .. token("2026-01-02", "a", 2))
			local out, complete = reader.read_studio_ngrams(world.path)
			helpers.assert_eq({ out.c.a.c, out.c.a.t, out.c.a.e, out.c.a.hs, out.c.a.llm, out.c.a.o, complete },
				{ 3, 0, 0, 0, 0, 0, true })
		end)
	end)

	helpers.it("counts today's characters per application, from zero", function()
		with_store(function(reader, world)
			world.write(token("2026-01-01", "a", 3))
			local today = reader.read_today_split(world.path, nil, nil, nil, nil, "2026-01-01")
			local item = today.Editor.c.a
			helpers.assert_eq({ item.c, item.t, item.e, item.hs, item.llm, item.o }, { 3, 0, 0, 0, 0, 0 })
		end)
	end)

	helpers.it("names today's key table when it cannot be read", function()
		with_store(function(reader, world)
			world.write("DROP TABLE ngram_keycodes;")
			local _, complete = reader.read_today_split(world.path, nil, nil, nil, nil, "2026-01-01")
			helpers.assert_eq(complete, false)
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_true(world.errors[1]:find("ngram_keycodes(today)", 1, true) ~= nil, world.errors[1])
		end)
	end)
end)

helpers.describe("reader calendar", function()
	helpers.it("names a day it cannot read", function()
		with_store(function(reader)
			local ok, message = pcall(reader.next_day, "tomorrow")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("invalid date tomorrow", 1, true) ~= nil, message)
		end)
	end)

	helpers.it("reads the last day the calendar format can hold", function()
		with_store(function(reader, world)
			world.write("INSERT INTO agg_app_day(device_id,date,app,chars) VALUES('d','9999-12-31','Editor',5);")
			local manifest, complete = reader.read_manifest(world.path, nil, nil, PACER)
			helpers.assert_eq(complete, true)
			helpers.assert_eq(manifest["9999-12-31"].Editor.chars, 5)
		end)
	end)

	helpers.it("points a bad pacer at the caller that passed it", function()
		with_store(function(reader)
			local line
			local ok, message = pcall(function()
				line = debug.getinfo(1, "l").currentline + 1
				reader.merge_ngrams({}, {}, "soon")
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(message:find("ranges.lua:" .. line .. ":", 1, true) ~= nil, message)
		end)
	end)
end)

--- Every number of a manifest cell, by name.
local function numbers(cell)
	local out = {}
	for key, value in pairs(cell) do
		if type(value) == "number" then out[key] = value end
	end
	return out
end

helpers.describe("reader manifest: counters", function()
	helpers.it("reads zero for every counter an application day has no row for", function()
		with_store(function(reader, world)
			world.write("INSERT INTO agg_app_day_titles(device_id,date,app,title,c,ms) "
				.. "VALUES('d','2026-01-01','Editor','T',1,2);")
			local manifest = reader.read_manifest(world.path)
			local cell = numbers(manifest["2026-01-01"].Editor)
			helpers.assert_true(next(cell) ~= nil)
			for name, value in pairs(cell) do helpers.assert_eq(value, 0, name) end
		end)
	end)

	helpers.it("reports each pause bucket as stored", function()
		with_store(function(reader, world)
			world.write("INSERT INTO agg_app_day_buckets(device_id,date,app,bucket_ms,time_sum,credited,"
				.. "hs_input_time_sum,hs_input_credited,llm_input_time_sum,llm_input_credited) "
				.. "VALUES('d','2026-01-01','Editor',1000,11,12,13,14,15,16);")
			local cell = reader.read_manifest(world.path)["2026-01-01"].Editor
			local key = "1000"
			helpers.assert_eq({ cell.time_buckets[key], cell.credited_buckets[key], cell.hs_input_time_buckets[key],
				cell.hs_input_credited_buckets[key], cell.llm_input_time_buckets[key],
				cell.llm_input_credited_buckets[key] }, { 11, 12, 13, 14, 15, 16 })
		end)
	end)

	helpers.it("keeps zero session and burst records when the rows carry none", function()
		with_store(function(reader, world)
			world.write("INSERT INTO agg_app_day_session(device_id,date,app,count_total) "
				.. "VALUES('d','2026-01-01','Editor',1);"
				.. "INSERT INTO agg_app_day_burst(device_id,date,app,count_total) VALUES('d','2026-01-01','Editor',1);")
			local cell = reader.read_manifest(world.path)["2026-01-01"].Editor
			helpers.assert_eq({ cell.session_longest_ms, cell.session_longest_chars, cell.burst_max_cpm,
				cell.burst_max_chars }, { 0, 0, 0, 0 })
		end)
	end)

	for _, case in ipairs({ { table = "agg_app_day_hourly", column = "hour", field = "hourly" },
		{ table = "agg_app_day_hourly_min5", column = "slot", field = "hourly_min5" } }) do
		helpers.it("reads past a damaged error distribution in " .. case.table, function()
			with_store(function(reader, world)
				local insert = "INSERT INTO " .. case.table .. "(device_id,date,app," .. case.column
					.. ",c,e_buckets_json) VALUES('d','2026-01-01','Editor','%s',%d,'%s');"
				world.write(insert:format("09", 1, "7") .. insert:format("10", 2, '{"1000":1}'))
				local manifest, complete = reader.read_manifest(world.path)
				local hours = manifest["2026-01-01"].Editor[case.field]
				helpers.assert_eq({ complete, hours["09"].c, hours["10"].c, hours["10"].e_buckets["1000"] },
					{ true, 1, 2, 1 })
			end)
		end)
	end
end)

helpers.describe("reader fingerprint of past days", function()
	local day = "'d','2026-01-01','Editor'"
	for _, case in ipairs({
		{ table = "agg_app_day", row = day, keys = "device_id,date,app",
			columns = { "chars", "hs_chars", "llm_chars", "hs_triggers", "llm_triggers", "hs_suggested",
				"llm_suggested" } },
		{ table = "agg_app_day_burst", row = day, keys = "device_id,date,app",
			columns = { "count_total", "inter_delay_sum", "length_buckets_json" } },
		{ table = "agg_app_day_ergo", row = day, keys = "device_id,date,app",
			columns = { "auto_repeat_count", "same_finger_streak_max", "same_hand_streak_max" } },
		{ table = "agg_app_day_media_hold", row = day .. ",'media.next_track',1,1,1,1,0",
			keys = "device_id,date,app,media_id,sum_ms,count,max_ms,tap_count,hold_count",
			columns = { "count", "sum_ms", "max_ms", "tap_count", "hold_count" } },
	}) do
		helpers.it("changes with each counter of " .. case.table, function()
			with_store(function(reader, world)
				world.write("INSERT INTO " .. case.table .. "(" .. case.keys .. ") VALUES(" .. case.row .. ");")
				local previous = assert(reader.fingerprint(world.path, "2026-01-01"))
				for _, column in ipairs(case.columns) do
					local value = column:find("json") and [['{"1":1234}']] or "7"
					-- One counter at a time, past the table's cross-column rules.
					world.write("PRAGMA ignore_check_constraints=1; UPDATE " .. case.table .. " SET " .. column .. "=" .. value .. ";")
					local after = assert(reader.fingerprint(world.path, "2026-01-01"))
					helpers.assert_true(after ~= previous, column .. " changed unnoticed")
					previous = after
				end
			end)
		end)
	end
end)

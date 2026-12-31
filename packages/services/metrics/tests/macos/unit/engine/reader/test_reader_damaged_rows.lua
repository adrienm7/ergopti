--- tests/unit/metrics/engine/reader/test_reader_damaged_rows.lua

--- ==============================================================================
--- MODULE: Damaged Rows Of The Store Beside Sound Ones
--- DESCRIPTION:
--- A bucket without a number adds nothing, a day no calendar has must not hide the
--- days of another device, and one key counts once however its code was written.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_store = require("tests.support.metrics.sqlite_cli_fixture")

local PACER = { pause = function() end }

helpers.describe("a distribution that holds a value which is no number", function()
	for _, case in ipairs({
		{ "bursts", "agg_app_day_burst(device_id,date,app,count_total,length_buckets_json)", "'d','2026-01-02','Editor',1",
			function(entry) return entry.burst_length_buckets end },
		{ "hours", "agg_app_day_hourly(device_id,date,app,hour,e_buckets_json)", "'d','2026-01-02','Editor','12'",
			function(entry) return entry.hourly["12"].e_buckets end },
		{ "five minutes", "agg_app_day_hourly_min5(device_id,date,app,slot,e_buckets_json)",
			"'d','2026-01-02','Editor','12:05'", function(entry) return entry.hourly_min5["12:05"].e_buckets end },
	}) do
		helpers.it("adds nothing for it in the " .. case[1], function()
			with_store(function(reader, world)
				world.write("INSERT INTO " .. case[2] .. " VALUES (" .. case[3] .. ",'{\"20\":false,\"30\":2}');")
				local manifest, complete = reader.read_manifest(world.path)
				helpers.assert_eq({ complete, world.errors }, { true, {} })
				helpers.assert_eq(case[4](manifest["2026-01-02"].Editor), { ["20"] = 0, ["30"] = 2 })
			end)
		end)
	end
end)

helpers.describe("a day no calendar has", function()
	helpers.it("does not hide the days another device typed on", function()
		with_store(function(reader, world)
			world.write("INSERT INTO ngram_keycodes(device_id,date,app,keycode,c) VALUES ('a','damaged','Editor',4,1),"
				.. "('b','2026-01-02','Editor',5,3);")
			local ngrams, complete = reader.read_ngrams(world.path, nil, nil, nil, PACER)
			helpers.assert_eq({ complete, #world.errors }, { false, 1 })
			helpers.assert_eq(ngrams.kc["5"] and ngrams.kc["5"].c, 3)
		end)
	end)
end)

helpers.describe("a physical key whose code is written in two ways", function()
	helpers.it("counts every press of it", function()
		with_store(function(reader, world)
			world.write("INSERT INTO events_system(device_id,id,ts,date,action,metadata_json) VALUES "
				.. "('m',1,'t','2026-01-02','physical_press','{\"app\":\"Editor\",\"keycode\":4}'),"
				.. "('m',2,'t','2026-01-02','physical_press','{\"app\":\"Terminal\",\"keycode\":4.0}');")
			local ngrams, complete = reader.read_ngrams(world.path)
			helpers.assert_eq(complete, true)
			helpers.assert_eq(ngrams.kc_physical["4"] and ngrams.kc_physical["4"].c, 2)
		end)
	end)
end)

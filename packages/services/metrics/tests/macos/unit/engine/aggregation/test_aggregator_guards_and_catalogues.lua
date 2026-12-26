--- tests/unit/metrics/engine/aggregation/test_aggregator_guards_and_catalogues.lua

--- ==============================================================================
--- MODULE: Aggregator Guards and Catalogues
--- DESCRIPTION:
--- What the aggregator answers and logs when it is used before its start, when
--- the database refuses a statement, when a key or media catalogue cannot be
--- read, and at the burst length where a speed record starts to count.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_aggregator = require("tests.support.metrics.aggregator_fixture")

local DAY = "2026-11-04"

--- Runs a body while `io.open` answers `replace(path)` for one catalogue file.
--- A replacement of nil leaves the real open in charge.
local function with_catalogue(name, replace, body)
	local real = io.open
	io.open = function(path, ...)
		if tostring(path):sub(-#name) == name then
			local handled, result = replace(path)
			if handled then return result end
		end
		return real(path, ...)
	end
	local ok, err = xpcall(body, debug.traceback)
	io.open = real
	if not ok then error(err, 0) end
end

--- A file handle over fixed content.
local function handle(content, close_answer)
	return { read = function() return content end, close = function() return close_answer end }
end

--- The finger of every content key, as the aggregator loaded it.
local function fingers()
	local map
	with_aggregator({}, function(_, world) map = world.core.KC_TO_FINGER end)
	return map
end

helpers.describe("aggregator: the key catalogue", function()
	helpers.it("keeps the same finger for every key when the catalogue is missing", function()
		local shared = fingers()
		local fallback
		with_catalogue("keycodes/azerty.json", function() return true, nil end, function()
			fallback = fingers()
		end)
		helpers.assert_eq(fallback, shared)
		helpers.assert_eq(fallback[4], "l_idx")
	end)

	helpers.it("reads a catalogue saved with a byte order mark", function()
		local content = "\239\187\191{\"keys\":[{\"kc\":0,\"finger\":\"l_probe\"}]}"
		local Codec = require("core.fs.adapters.json_codec")
		local decode, map = Codec.decode, nil
		-- A native decoder that takes no byte order mark.
		Codec.decode = function(text)
			if text:sub(1, 3) == "\239\187\191" then return nil, "unexpected byte" end
			return decode(text)
		end
		with_catalogue("keycodes/azerty.json", function() return true, handle(content, true) end, function()
			map = fingers()
		end)
		Codec.decode = decode
		helpers.assert_eq(map, { [0] = "l_probe" })
	end)
end)

helpers.describe("aggregator: the media catalogue", function()
	helpers.it("says it is unavailable and reads it at the next event", function()
		with_aggregator({}, function(_, world)
			with_catalogue("metrics_media_keys.json", function() return true, nil end, function()
				local ok, problem = pcall(world.core.media_policy)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(problem):find("unavailable", 1, true) ~= nil)
			end)
			helpers.assert_type(world.core.media_policy(), "table")
		end)
	end)

	helpers.it("reports a catalogue it could not close, and holds it", function()
		with_aggregator({}, function(_, world)
			with_catalogue("metrics_media_keys.json", function() return true, handle("{}", nil) end, function()
				local ok, problem = pcall(world.core.media_policy)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(problem):find("cleanup remains pending", 1, true) ~= nil)
			end)
			helpers.assert_eq(pcall(world.core.media_policy), false, "the held file is not opened twice")
		end)
	end)
end)

helpers.describe("aggregator: burst speed record", function()
	helpers.it("counts a speed from ten characters on", function()
		for _, case in ipairs({ { chars = 9, record = 0 }, { chars = 10, record = 600 } }) do
			with_aggregator({}, function(_, world)
				world.core.ensure_batch()
				world.core.finalize_burst(DAY, "Editor",
					{ char_count = case.chars, sum_delays = case.chars * 100, sum_delays_sq = 0 })
				helpers.assert_eq(world.state.agg_batch.bursts[DAY .. "\1Editor"].max_cpm, case.record)
			end)
		end
	end)
end)

helpers.describe("aggregator: refused calls", function()
	helpers.it("names the event walker called before the start", function()
		with_aggregator({ uninitialised = true }, function(aggregator, world)
			aggregator.walk_system_event({ action = "wifi_change", timestamp = DAY .. " 10:00:00" })
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_true(world.logs[1].text:find("walk_system_event", 1, true) ~= nil)
		end)
	end)

	helpers.it("writes nothing when flushed before the start", function()
		with_aggregator({ uninitialised = true }, function(aggregator, world)
			world.core.ensure_batch()
			world.state.agg_batch.system_day[DAY] = { date = DAY }
			local statements = 0
			aggregator.flush({ exec = function() statements = statements + 1; return 0 end })
			helpers.assert_eq(statements, 0)
			helpers.assert_true(world.state.agg_batch.system_day[DAY] ~= nil)
		end)
	end)

	helpers.it("names the table of every statement the database refuses", function()
		with_aggregator({}, function(aggregator, world)
			world.core.ensure_batch()
			world.state.agg_batch.titles["t"] = { date = DAY, app = "Editor", title = "T", c = 1, ms = 1 }
			aggregator.flush({ exec = function() return 1 end, errmsg = function() return "disk full" end })
			local named = {}
			for _, line in ipairs(world.logs) do
				named[#named + 1] = line.text:match("on '([%w_]*)'")
			end
			-- The insert, then the pruning delete of the same application day.
			helpers.assert_eq(named, { "agg_app_day_titles", "agg_app_day_titles" })
		end)
	end)
end)

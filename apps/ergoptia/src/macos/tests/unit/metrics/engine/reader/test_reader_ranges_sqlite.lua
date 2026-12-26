--- tests/unit/metrics/engine/reader/test_reader_ranges_sqlite.lua

--- ==============================================================================
--- MODULE: Dashboard Range And Selection On A Real Store
--- DESCRIPTION:
--- Which stored keys a range and an application selection count, judged by SQLite
--- itself, and that the connection the dashboard reads with refuses any write.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_store = require("tests.support.metrics.sqlite_cli_fixture")

--- The day `offset` days from today, at noon so a clock change cannot shift it.
local function day(offset)
	local now = os.date("*t")
	return os.date("%Y-%m-%d", os.time({ year = now.year, month = now.month, day = now.day + offset, hour = 12 }))
end

local function typed(date, count)
	return "INSERT INTO ngram_chars(device_id,date,app,token,c) VALUES ('m','" .. date .. "','Editor','a',"
		.. count .. ");\n"
end

helpers.describe("a range reaching past today", function()
	for _, case in ipairs({
		{ "a start in the past counts the past once", -3, 3, 1 + 10 + 100 },
		{ "a start after tomorrow leaves tomorrow out", 2, 3, 100 },
	}) do
		helpers.it(case[1], function()
			with_store(function(reader, world)
				world.write(typed(day(-1), 1) .. typed(day(1), 10) .. typed(day(2), 100))
				local answer, complete = reader.read_range_split_today(world.path, day(case[2]), day(case[3]))
				helpers.assert_eq(complete, true)
				helpers.assert_eq(answer.historical.c.a.c, case[4])
			end)
		end)
	end
end)

helpers.describe("an empty application selection", function()
	helpers.it("counts the physical presses of every application", function()
		with_store(function(reader, world)
			world.write("INSERT INTO events_system(device_id,id,ts,date,action,metadata_json) VALUES "
				.. "('m',1,'t','" .. day(-1) .. "','physical_press','{\"app\":\"Editor\",\"keycode\":4}');")
			local ngrams, complete = reader.read_ngrams(world.path, nil, nil, {})
			helpers.assert_eq(complete, true)
			helpers.assert_eq(ngrams.kc_physical["4"] and ngrams.kc_physical["4"].c, 1)
		end)
	end)
end)

helpers.describe("the dashboard's connection", function()
	helpers.it("is refused by SQLite when it tries to write", function()
		if os.execute("command -v sqlite3 >/dev/null 2>&1") ~= true then return end
		local settings = {}
		helpers.with_fresh_modules({ "metrics.engine.reader.sqlite_reader", "core.logger.engine.logger" }, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			local reader = helpers.load_with_stubs("metrics.engine.reader.sqlite_reader", { sqlite3 = {
				OPEN_READONLY = 1,
				open = function()
					return {
						exec = function(_, sql) settings[#settings + 1] = sql; return 0 end,
						close = function() end,
						nrows = function() return function() end end,
					}
				end,
			} })
			reader.read_studio_ngrams("/db")
		end)
		-- Replay on SQLite what the reader asked of its handle, then try a write
		local script = os.tmpname()
		local handle = assert(io.open(script, "wb"))
		handle:write(table.concat(settings, "\n"), "\nCREATE TABLE written(x);\n")
		handle:close()
		local pipe = assert(io.popen("sqlite3 -bail ':memory:' < '" .. script .. "' 2>&1"))
		local output = pipe:read("a")
		pipe:close()
		os.remove(script)
		helpers.assert_true(output:find("readonly database", 1, true) ~= nil, output)
	end)
end)

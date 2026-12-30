--- tests/unit/metrics/engine/reader/test_reader_paced_reads.lua

--- ==============================================================================
--- MODULE: How A Read Of The Statistics Shares The Main Thread
--- DESCRIPTION:
--- The dashboard is read on the thread that also receives the keys. A paced read
--- gives the hand back after each statement and each run of rows, an unpaced one
--- needs nobody to give it to, and a cache that does not open is named in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_reader = require("tests.support.metrics.reader_fixture")

local DAY = "2026-11-04"
local ROWS_PER_PAUSE = 256

--- Answers one day of history whose application table holds world.count rows.
local function rows_for(world, sql)
	if sql:find("SELECT (SELECT MIN(date)", 1, true) then return { { lo = DAY, hi = DAY } } end
	if not sql:find("^<manifest") then return {} end
	world.statements = (world.statements or 0) + 1
	local rows = {}
	if sql:find("^<manifest%.app_day:") then
		for index = 1, world.count do rows[index] = { date = DAY, app = "a" .. index } end
	end
	return rows
end

helpers.describe("a read of the statistics", function()
	helpers.it("gives the hand back after every statement and every 256 rows", function()
		for count, more in pairs({ [0] = 0, [ROWS_PER_PAUSE - 2] = 0, [ROWS_PER_PAUSE - 1] = 1 }) do
			local world, pauses = { count = count }, 0
			with_reader(world, rows_for, function(reader)
				reader.read_manifest("/db", nil, nil, { pause = function() pauses = pauses + 1 end })
			end)
			helpers.assert_eq(pauses, world.statements + more, count .. " rows")
		end
	end)

	helpers.it("reads a long day at once when nobody waits", function()
		with_reader({ count = ROWS_PER_PAUSE * 2 }, rows_for, function(reader)
			local manifest, complete = reader.read_manifest("/db")
			local apps = 0
			for _ in pairs(manifest[DAY]) do apps = apps + 1 end
			helpers.assert_eq({ apps, complete }, { ROWS_PER_PAUSE * 2, true })
		end)
	end)

	helpers.it("names in the log the cache that does not open", function()
		with_reader({ no_db = true }, rows_for, function(reader)
			local lines = {}
			package.loaded["core.logger.engine.logger"].error = function(source, message, ...)
				lines[#lines + 1] = source .. " " .. string.format(message, ...)
			end
			reader.read_manifest("/tmp/db.sqlite")
			helpers.assert_eq(lines, { "keystats.sqlite_reader Cannot open SQLite at /tmp/db.sqlite: locked." })
		end)
	end)
end)

helpers.describe("a read without a choice of days or applications", function()
	helpers.it("leaves nothing out", function()
		local world = {}
		with_reader(world, function() return {} end, function(reader)
			reader.read_ngrams("/db", "", "")
			reader.read_hotstring_usage("/db", { start_date = "", end_date = "", apps = {} }, {
				decrypt = function(value) return value end, vault_state = function() return "open" end,
			}, { pause = function() end })
			local asked = table.concat(world.sql, "\n")
			helpers.assert_true(asked:find("<hotstring.fired:", 1, true) ~= nil, asked)
			for _, limit in ipairs({ "date >=", "date <=", "app IN" }) do
				helpers.assert_nil(asked:find(limit, 1, true), limit)
			end
		end)
	end)
end)

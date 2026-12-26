--- _shared/tests/lua/metrics/readers/media_sql_contract.lua

--- ==============================================================================
--- MODULE: Media Store SQL Contract
--- DESCRIPTION:
--- Runs the SQL the media store plans on a real SQLite: the upserts, the raw
--- events and the rebuild from them, which must refuse a whole partition on one
--- malformed row and never touch another device's rows.
--- ==============================================================================

local M = {}

local DEVICE = "dev"

-- Set by register().
local helpers, env, Store

local function read_shared(name)
	local path = require("core.fs.engine.paths").shared("metrics/data/db/" .. name)
	local handle = assert(io.open(path, "rb"), "cannot open " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Runs one script on the database, answering whether it all ran and the output.
local function run(db, script)
	local source, out = os.tmpname(), os.tmpname()
	local handle = assert(io.open(source, "wb"))
	handle:write(script)
	handle:close()
	local status = os.execute("sqlite3 -batch -bail \"" .. db .. "\" < \"" .. source .. "\" > \"" .. out .. "\" 2>&1")
	handle = assert(io.open(out, "rb"))
	local text = handle:read("*a")
	handle:close()
	os.remove(source)
	os.remove(out)
	return status == 0 or status == true, text
end

--- A store with the shipped schemas, gone once the body returns.
local function with_db(body)
	local db = os.tmpname()
	os.remove(db)
	local ok, output = run(db, read_shared("schema.sql") .. "\n" .. Store.schema_transaction(read_shared("media_schema.sql")))
	local passed, failure = pcall(function()
		helpers.assert_true(ok, output)
		body(db)
	end)
	for _, suffix in ipairs({ "", "-wal", "-shm" }) do os.remove(db .. suffix) end
	if not passed then error(failure, 0) end
end

local function select_all(db)
	local ok, output = run(db, "SELECT 'p',device_id,date,app,media_id,c FROM ngram_media_keys ORDER BY 2,3,4,5;\n"
		.. "SELECT 'h',device_id,date,app,media_id,sum_ms,count,max_ms,tap_count,hold_count FROM agg_app_day_media_hold ORDER BY 2,3,4,5;")
	helpers.assert_true(ok, output)
	return output
end

local function entry(action, changes)
	local out = { action = action, media_id = "media.play_pause", capture = "c", device = "1", app = "App",
		timestamp = "2026-01-02 03:04:05.000", hold_ms = 10 }
	for key, value in pairs(changes or {}) do out[key] = value end
	return out
end

--- Writes raw events of one partition.
local function record(db, device_id, entries, first_id)
	local Json = require("core.text.engine.json")
	local script = {}
	for index, event in ipairs(entries) do
		script[index] = Store.raw_sql(device_id, (first_id or 0) + index, event, Json.encode)
	end
	local ok, output = run(db, table.concat(script, "\n"))
	helpers.assert_true(ok, output)
end

--- Rebuilds the partition, as many times as asked over one connection.
local function rebuild(db, times)
	return run(db, ("BEGIN IMMEDIATE;\n" .. Store.rebuild_sql(DEVICE, 10) .. "\nCOMMIT;\n"):rep(times or 1))
end

local PRESS, RELEASE = "physical_media_press", "physical_media_release"

local function upsert_cases()
	helpers.it("(metrics-media) adds to a stored row, keeping the longest hold", function()
		with_db(function(db)
			local row = { date = "2026-01-02", app = "O\x27Neil", media_id = "media.play_pause", count = 2, sum_ms = 30,
				max_ms = 20, tap_count = 1, hold_count = 1 }
			local later = { date = row.date, app = row.app, media_id = row.media_id, count = 3, sum_ms = 9,
				max_ms = 5, tap_count = 3, hold_count = 0 }
			local ok, output = run(db, table.concat({ Store.press_sql(DEVICE, row), Store.press_sql(DEVICE, later),
				Store.hold_sql(DEVICE, row), Store.hold_sql(DEVICE, later) }, "\n"))
			helpers.assert_true(ok, output)
			helpers.assert_eq(select_all(db),
				"p|dev|2026-01-02|O\x27Neil|media.play_pause|5\nh|dev|2026-01-02|O\x27Neil|media.play_pause|39|5|20|4|1\n")
		end)
	end)
end

local function rebuild_cases()
	helpers.it("(metrics-media) rebuilds one partition from its raw events only", function()
		with_db(function(db)
			record(db, DEVICE, { entry(PRESS), entry(PRESS), entry(RELEASE), entry(RELEASE, { hold_ms = 11 }),
				entry(RELEASE, { hold_ms = 0, media_id = "media.next_track" }),
				entry(PRESS, { timestamp = "2026-01-03 00:00:00.000", app = "B" }) })
			record(db, "other", { entry(PRESS), entry(RELEASE) }, 100)
			local stale = { date = "1999-01-01", app = "Old", media_id = "media.play_pause", count = 1, sum_ms = 1,
				max_ms = 1, tap_count = 1, hold_count = 0 }
			local ok, output = run(db, table.concat({ Store.press_sql(DEVICE, stale), Store.hold_sql(DEVICE, stale),
				Store.press_sql("kept", stale), Store.hold_sql("kept", stale) }, "\n"))
			helpers.assert_true(ok, output)
			ok, output = rebuild(db, 2)
			helpers.assert_true(ok, output)
			helpers.assert_eq(select_all(db), "p|dev|2026-01-02|App|media.play_pause|2\n"
				.. "p|dev|2026-01-03|B|media.play_pause|1\n"
				.. "p|kept|1999-01-01|Old|media.play_pause|1\n"
				.. "h|dev|2026-01-02|App|media.next_track|0|1|0|1|0\n"
				.. "h|dev|2026-01-02|App|media.play_pause|21|2|11|1|1\n"
				.. "h|kept|1999-01-01|Old|media.play_pause|1|1|1|1|0\n")
		end)
	end)

	helpers.it("(metrics-media) refuses the whole rebuild on one malformed raw row", function()
		local good = "{\"capture\":\"c\",\"device\":\"1\",\"app\":\"App\",\"media_id\":\"media.play_pause\",\"hold_ms\":1}"
		local function metadata(from, to)
			local start, finish = good:find(from, 1, true)
			return good:sub(1, start - 1) .. to .. good:sub(finish + 1)
		end
		local rows = {
			{ "not json" }, { "[1]" }, { metadata("media.play_pause", "media.other") },
			{ metadata("\"App\"", "5") }, { metadata("\"App\"", "\"\"") }, { metadata("\"c\"", "5") },
			{ metadata("\"c\"", "\"\"") }, { metadata("\"1\"", "5") }, { metadata("\"1\"", "\"\"") },
			{ metadata("\"1\"", "\"0\"") }, { metadata("\"1\"", "\"1a\"") }, { metadata("\"1\"", "\"1\\u00002\"") },
			{ metadata("\"1\"", "\"18446744073709551616\"") }, { metadata("\"1\"", "\"100000000000000000000\"") },
			{ metadata("\"hold_ms\":1", "\"hold_ms\":1,\"keycode\":1") },
			{ metadata("\"hold_ms\":1", "\"hold_ms\":1,\"scancode\":1") },
			{ good, "x026-01-02 03:04:05" }, { good, "2026-01-02x03:04:05" }, { good, "2026-01-02 03:04:05", "2026-01-03" },
			{ metadata("\"hold_ms\":1", "\"hold_ms\":1.5") }, { metadata("\"hold_ms\":1", "\"hold_ms\":-1") },
			{ metadata("\"hold_ms\":1", "\"hold_ms\":9223372036855") }, { metadata(",\"hold_ms\":1", "") },
		}
		local function insert(db, id, action, json, ts, date)
			ts = ts or "2026-01-02 03:04:05"
			local ok, output = run(db, string.format(
				"INSERT INTO events_system (device_id,id,ts,date,action,metadata_json) VALUES (\x27dev\x27,%d,\x27%s\x27,\x27%s\x27,\x27%s\x27,\x27%s\x27);",
				id, ts, date or ts:sub(1, 10), action, json))
			helpers.assert_true(ok, output)
		end
		with_db(function(db)
			insert(db, 1, RELEASE, good)
			insert(db, 2, "metrics_other", "not json")
			insert(db, 3, PRESS, metadata(",\"hold_ms\":1", ""))
			insert(db, 4, PRESS, metadata("\"1\"", "\"18446744073709551615\""))
			insert(db, 5, RELEASE, metadata("\"hold_ms\":1", "\"hold_ms\":9223372036854"))
			local ok, output = rebuild(db)
			helpers.assert_true(ok, output)
			local built = select_all(db)
			for index, case in ipairs(rows) do
				insert(db, 100, RELEASE, case[1], case[2], case[3])
				ok, output = rebuild(db)
				helpers.assert_eq(ok, false, "row " .. index .. " " .. tostring(case[1]))
				helpers.assert_eq(select_all(db), built, "nothing changed by row " .. index)
				helpers.assert_true((run(db, "DELETE FROM events_system WHERE id=100;")))
			end
		end)
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite, on a host with sqlite3.
function M.register(test_helpers)
	helpers = test_helpers
	Store = require("metrics.engine.media.store")
	helpers.describe("media store SQL on SQLite (metrics-media)", function()
		upsert_cases()
		rebuild_cases()
	end)
end

return M

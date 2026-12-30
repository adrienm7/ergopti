--- tests/unit/metrics/engine/privacy/test_purge_damaged_row.lua

--- ==============================================================================
--- MODULE: Regression - A Damaged Purge Row Does Not Erase The History
--- DESCRIPTION:
--- The store compared the time a purge row carries as a text. One letter, left by
--- a disk or a sync, sorts after every date: the whole history went, on every
--- device that read the row. SQLite's own triggers replay the shared vectors.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local Store = require("tests.support.metrics.engine.storage.real_store")

local function shared(relative)
	local handle = assert(io.open(assert(Paths.shared(relative)), "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local CASES = Json.decode(shared("tests/corpus/keystats/purge_damaged_vectors.json")).cases
local PURGE_SCHEMA = shared("metrics/data/db/purge_schema.sql")

-- The purge rows' own number: far above those of the history rows
local PURGE_ID = 1000

--- @return string literal A decoded value as SQL; Json.null and nil are NULL.
local function literal(value)
	if type(value) == "number" then return tostring(value) end
	return type(value) == "string" and "'" .. value:gsub("'", "''") .. "'" or "NULL"
end

--- @param ts string
--- @param offset string "NULL" for a row in local time.
local function history_row(id, ts, offset)
	return string.format("INSERT INTO events_shortcut (device_id, id, ts, date, app, key, utc_offset_min) "
		.. "VALUES ('d', %d, '%s', '%s', 'a', 'k', %s);", id, ts, ts:sub(1, 10), offset)
end

local function purge_row(ts, metadata, offset, date)
	return string.format("INSERT INTO events_system (device_id, id, ts, date, action, metadata_json, utc_offset_min) "
		.. "VALUES ('d', %d, %s, %s, 'metrics_purge', %s, %s);", PURGE_ID, literal(ts), literal(date or "2026-12-26"),
		literal(metadata), literal(offset))
end

--- An instant of the same second, later than any the vectors tell.
local function just_after(ts) return ts:sub(1, 19) .. ".9" end

--- The rows on each side of a purge: 1 and 3 go, 2 and 4 stay.
local function around(instant)
	return { history_row(1, instant.utc, "60"), history_row(2, just_after(instant.utc), "60"),
		history_row(3, instant.localtime, "NULL"), history_row(4, just_after(instant.localtime), "NULL") }
end

local DAYS = "INSERT INTO agg_system_day (device_id, date) VALUES ('d', '2026-01-01'), ('d', '9999-01-01');"
local LEFT = "SELECT coalesce((SELECT group_concat(id) FROM (SELECT id FROM events_shortcut ORDER BY id)), '') || ' ' || "
	.. "coalesce((SELECT group_concat(date) FROM (SELECT date FROM agg_system_day ORDER BY date)), '');"

--- Runs statements on a new store that has the shared triggers.
--- @return string left "row,row day,day": what the store still holds.
local function left_by(statements)
	local dir = Store.temp_dir()
	local ok, output = pcall(Store.sql, dir .. "/metrics.sqlite", table.concat({ ".output /dev/null",
		shared("metrics/data/db/schema.sql"), shared("metrics/data/db/media_schema.sql"), PURGE_SCHEMA,
		"INSERT INTO devices (device_id, name, os, host_signature, created_at, updated_at) VALUES "
			.. "('d', 'd', 'darwin', 'h', '2026-01-01 00:00:00', '2026-01-01 00:00:00');",
		DAYS, table.concat(statements, "\n"), ".output stdout", LEFT }, "\n"))
	Store.remove(dir)
	assert(ok, output)
	return (output:gsub("%s+$", ""))
end

local function joined(first, ...)
	local all = {}
	for _, list in ipairs({ first, ... }) do
		for _, statement in ipairs(list) do all[#all + 1] = statement end
	end
	return all
end

helpers.describe("a purge row a disk or a sync damaged", function()
	helpers.it("has cases to replay", function()
		helpers.assert_true(#CASES >= 35, "the shared vectors were not read")
	end)

	for _, case in ipairs(CASES) do
		local told = type(case.instant) == "table" and case.instant.utc ~= nil
		-- A row that tells no time is tried on the rows of a sound one
		local instant = told and { utc = case.instant.utc, localtime = case.instant["local"] }
			or { utc = "2026-12-26 10:00:00.000", localtime = "2026-12-26 11:00:00.000" }
		local expected = told and "2,4 9999-01-01" or "1,2,3,4 2026-01-01,9999-01-01"
		local purge = { purge_row(case.ts, case.metadata_json, case.utc_offset_min) }

		helpers.it("erases what the shared vectors say when " .. case.name, function()
			helpers.assert_eq(left_by(joined(around(instant), purge)), expected)
		end)

		helpers.it("brings back only what it left when " .. case.name, function()
			helpers.assert_eq(left_by(joined(purge, around(instant))), expected, "a replay after the purge")
		end)
	end
end)

helpers.describe("a purge row whose day is damaged", function()
	local WHOLE = '{"utc":"2026-12-26 23:30:00.000"}'

	helpers.it("erases the counts up to the local day of its time", function()
		for _, date in ipairs({ "z", "", "2027-02-30", "2027-13-01", "now" }) do
			helpers.assert_eq(left_by({ "INSERT INTO agg_system_day (device_id, date) VALUES ('d', '2026-12-26'),"
				.. " ('d', '2026-12-27'), ('d', '2026-12-28');", purge_row("2026-12-26 23:30:00.000", WHOLE, 60, date) }),
				" 2026-12-28,9999-01-01", date)
		end
	end)

	helpers.it("erases the counts up to the day of its UTC instant when its own time is damaged too", function()
		helpers.assert_eq(left_by({ "INSERT INTO agg_system_day (device_id, date) VALUES ('d', '2026-12-26'), ('d', '2026-12-27');",
			purge_row("z", WHOLE, 60, "z") }), " 2026-12-27,9999-01-01")
	end)

	helpers.it("erases every count up to its day when that day exists", function()
		helpers.assert_eq(left_by({ "INSERT INTO agg_system_day (device_id, date) VALUES ('d', '2026-12-27');",
			purge_row("2026-12-26 23:30:00.000", WHOLE, 60, "2026-12-26") }), " 2026-12-27,9999-01-01")
	end)
end)

helpers.describe("the rows a purge is no reason to refuse", function()
	local LATER = '{"utc":"2026-12-26 12:00:00.000"}'

	helpers.it("are those older than another system row that carries a UTC time", function()
		local wake = purge_row("2026-12-26 12:00:00.000", LATER, 60):gsub("metrics_purge", "wake")
		helpers.assert_eq(left_by({ wake, history_row(1, "2026-12-26 10:00:00.000", "60"),
			history_row(2, "2026-12-26 10:00:00.000", "NULL") }), "1,2 2026-01-01,9999-01-01")
	end)

	helpers.it("are those later than the newest of two purges alone", function()
		local older = purge_row("2026-12-26 10:00:00.000", '{"utc":"2026-12-26 10:00:00.000"}', 60)
			:gsub(PURGE_ID, PURGE_ID + 1)
		helpers.assert_eq(left_by({ purge_row("2026-12-26 12:00:00.000", LATER, 60), older,
			history_row(1, "2026-12-26 11:00:00.000", "60"), history_row(2, "2026-12-26 12:00:00.001", "60"),
			history_row(3, "2026-12-26 12:00:00.000", "NULL"), history_row(4, "2026-12-26 13:00:00.001", "NULL") }),
			"2,4 9999-01-01")
	end)
end)

--- The triggers a store of before holds: they compare the text as it stands.
local function older_triggers()
	local out = { "CREATE TRIGGER metrics_purge_apply AFTER INSERT ON events_system WHEN NEW.action = 'metrics_purge' BEGIN "
		.. "DELETE FROM events_shortcut WHERE ts <= json_extract(NEW.metadata_json, '$.utc'); END;" }
	for _, name in ipairs(require("metrics.engine.utc_offset_column").TABLES) do
		out[#out + 1] = string.format("CREATE TRIGGER metrics_purge_guard_%s BEFORE INSERT ON %s WHEN NEW.ts <= "
			.. "(SELECT max(json_extract(metadata_json, '$.utc')) FROM events_system WHERE action = 'metrics_purge') "
			.. "BEGIN SELECT RAISE(IGNORE); END;", name:gsub("^events_", ""), name)
	end
	return table.concat(out, "\n")
end

helpers.describe("a store that has the older purge triggers", function()
	Store.it_each_mode("keeps its history when a damaged purge row arrives", function(mode)
		Store.with({ open = false, prepare = function(db)
			Store.sql(db, ".output /dev/null\n" .. Store.schema() .. "\n" .. older_triggers())
		end }, function(writer, db)
			helpers.assert_eq(writer.open_db(db, { persistent_child = mode == "child" }), true)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM sqlite_master WHERE type='trigger' AND "
				.. "(name='metrics_purge_apply' OR name GLOB 'metrics_purge_guard_*');"), "0", "the older ones are gone")
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM sqlite_master WHERE type='trigger';"), "16")
			Store.sql(db, table.concat({ history_row(1, "2026-12-26 09:00:00.000", "0"), purge_row("z", '{"utc":"z"}', 0),
				history_row(2, "2026-12-26 09:30:00.000", "0") }, "\n"))
			helpers.assert_eq(Store.value(db, "SELECT group_concat(id) FROM events_shortcut;"), "1,2")
		end)
	end)
end)

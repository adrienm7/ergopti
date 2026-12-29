--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_interrupted_first_start.lua

--- ==============================================================================
--- MODULE: A First Start That Stopped Half Way Through The Schema
--- DESCRIPTION:
--- The schema commits one statement at a time, so a daemon killed, a power cut
--- or a full disk during the very first start leaves a database holding only
--- some of its tables. The next start must finish the job: a store that opens
--- must take every row the driver writes, and one that does not open leaves the
--- user without statistics for good.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE

-- The table a first start was creating when it stopped.
local STOPPED_AT = { "meta", "devices", "events_typing", "agg_app_day" }

--- What sqlite3 leaves when the schema stops before this table.
local function interrupted(table_name)
	return function(db)
		local schema = Store.schema()
		local stop = assert(schema:find("CREATE TABLE IF NOT EXISTS " .. table_name .. " %("))
		Store.sql(db, ".output /dev/null\n" .. schema:sub(1, stop - 1))
	end
end

helpers.describe("metrics writer: the start after an interrupted first start", function()
	helpers.it("completes a schema that stopped before its version seed", function()
		local function unseeded(db)
			local schema = Store.schema()
			local stop = assert(schema:find("INSERT OR IGNORE INTO meta", 1, true))
			Store.sql(db, ".output /dev/null\n" .. schema:sub(1, stop - 1))
		end
		Store.with({ open = false, prepare = unseeded }, function(writer, db)
			helpers.assert_eq(writer.open_db(db), true, "open")
			helpers.assert_eq(writer.get_meta("schema_version"), "1", "the version is recorded")
		end)
	end)

	for _, table_name in ipairs(STOPPED_AT) do
		helpers.it("completes a schema that stopped before " .. table_name, function()
			Store.with({ open = false, prepare = interrupted(table_name) }, function(writer, db)
				helpers.assert_eq(writer.open_db(db), true, "the statistics are refused at every start")
				helpers.assert_eq(writer.register_device(DEVICE), true, "registration")
				helpers.assert_eq(writer.insert_typing_events(DEVICE, { { text = "a", app = "a" } }), true, "typed rows")
				helpers.assert_eq(writer.upsert_ngrams(DEVICE, "2026-10-15", "a", { a = 1 }), true, "n-grams")
				helpers.assert_eq(writer.upsert_system_day(DEVICE, { date = "2026-10-15" }), true, "the machine's day")
			end)
		end)
	end

	helpers.it("stays closed while the schema cannot be completed, and says why", function()
		-- A view in the place of a table takes no index: the schema stops there again.
		local function blocked(db)
			interrupted("events_typing")(db)
			Store.sql(db, "CREATE VIEW events_typing AS SELECT 1 AS date, 2 AS app, 3 AS device_id;")
		end
		Store.with({ open = false, prepare = blocked }, function(writer, db)
			local lines = Store.logged(function()
				helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
			end)
			helpers.assert_eq(writer.get_db_path(), nil, "a refused store is not kept open")
			helpers.assert_eq(Store.count(lines, "warn", "holds only part of its schema"), 1)
			helpers.assert_eq(Store.count(lines, "error", "Schema execution failed. [metrics.engine.journal.sqlite_writer]"), 1)
			helpers.assert_eq(Store.count(lines, "error", ""), 2, "nothing more is tried on it")
			Store.sql(db, "DROP VIEW events_typing;")
			helpers.assert_eq(writer.open_db(db), true, "the next open completes it")
		end)
	end)
end)

--- tests/unit/metrics/engine/storage/test_sqlite_writer_upgrades.lua

--- ==============================================================================
--- MODULE: Upgrading A Store An Older Release Wrote
--- DESCRIPTION:
--- A store whose device registry predates Linux, or whose raw tables predate the
--- UTC offset column, opened by the current writer: its rows survive, the
--- upgrade is all or nothing, and a registry somebody extended is left alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")
local Json = require("core.text.engine.json")

local DEVICE = Store.DEVICE

-- The registry as the releases before Linux created it: data on disk today.
local OLD_REGISTRY = "CREATE TABLE devices (\n device_id TEXT PRIMARY KEY, name TEXT NOT NULL,\n"
	.. " os TEXT NOT NULL CHECK(os IN ('darwin','windows')), os_version TEXT,\n"
	.. " host_signature TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,\n"
	.. " imported_data_sql_size INTEGER NOT NULL DEFAULT 0, imported_data_sql_sha256 TEXT\n)"

local OLD_ROW = "INSERT INTO devices VALUES ('mac-1','Ada''s Mac','darwin','14.1','sig','2025-01-01','2025-02-01',"
	.. "77,'cafe');"

--- A store of an older release: the current schema with the old registry.
local function old_store(extra)
	return function(db)
		Store.sql(db, ".output /dev/null\n" .. Store.schema())
		Store.sql(db, "DROP TABLE devices;\n" .. OLD_REGISTRY .. ";\n" .. OLD_ROW .. "\n" .. (extra or ""))
	end
end

-- The registry as the first release of the schema wrote it, comments included.
local FIRST_REGISTRY = "CREATE TABLE IF NOT EXISTS devices (\n"
	.. "\tdevice_id                  TEXT PRIMARY KEY,\n"
	.. "\tname                       TEXT NOT NULL,\n"
	.. "\tos                         TEXT NOT NULL CHECK (os IN ('darwin','windows')),\n"
	.. "\tos_version                 TEXT,\n"
	.. "\thost_signature             TEXT NOT NULL,\n"
	.. "\tcreated_at                 TEXT NOT NULL,\n"
	.. "\tupdated_at                 TEXT NOT NULL,\n"
	.. "\t-- Watermark of the data.sql file under by_device/<device_id>/ that the\n"
	.. "\t-- LOCAL db.sqlite has already ingested. Tracked per device because the\n"
	.. "\t-- local sqlite cumulates events from every device's data.sql.\n"
	.. "\timported_data_sql_size     INTEGER NOT NULL DEFAULT 0,\n"
	.. "\timported_data_sql_sha256   TEXT\n"
	.. ");"

local function snapshot(db)
	return Store.sql(db, "SELECT type, name, sql FROM sqlite_master ORDER BY type, name; SELECT * FROM devices;")
end

local function unopened(prepare, body)
	Store.with({ open = false, prepare = prepare }, body)
end

helpers.describe("metrics writer: a registry older than Linux", function()
	Store.it_each_mode("is rebuilt with every device and accepts this one", function(mode)
		unopened(old_store(), function(writer, db)
			helpers.assert_eq(writer.open_db(db, { persistent_child = mode == "child" }), true)
			helpers.assert_eq(writer.register_device(DEVICE, "desk", "linux", "6", "s"), true)
			helpers.assert_eq(Store.value(db, "SELECT * FROM devices WHERE device_id='mac-1';"),
				"mac-1|Ada's Mac|darwin|14.1|sig|2025-01-01|2025-02-01|77|cafe")
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM devices;"), "2")
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM sqlite_master WHERE name='devices_pre_linux';"), "0")
			-- The purge triggers read the registry: they must point at the new one.
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM sqlite_master WHERE type='trigger' "
				.. "AND sql LIKE '%devices_pre_linux%';"), "0")
			helpers.assert_eq(writer.insert_shortcut_events(DEVICE, { { ts = "2026-10-15 10:00:00.000",
				date = "2026-10-15", app = "a", key = "k" } }), true)
		end)
	end)

	helpers.it("is rebuilt from the very first shipped registry", function()
		local function prepare(db)
			Store.sql(db, ".output /dev/null\n" .. Store.schema())
			Store.sql(db, "DROP TABLE devices;\n" .. FIRST_REGISTRY .. "\n" .. OLD_ROW)
		end
		unopened(prepare, function(writer, db)
			helpers.assert_eq(writer.open_db(db), true)
			helpers.assert_eq(writer.register_device(DEVICE), true)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM devices;"), "2")
		end)
	end)

	helpers.it("is rebuilt even after the purge triggers were installed on it", function()
		local purge = assert(io.open(helpers.driver_root() .. "/../_shared/metrics/data/db/purge_schema.sql", "rb"))
		local triggers = purge:read("*a")
		purge:close()
		unopened(old_store(triggers), function(writer, db)
			helpers.assert_eq(writer.open_db(db), true)
			helpers.assert_eq(writer.register_device(DEVICE), true)
			helpers.assert_true(tonumber(Store.value(db,
				"SELECT count(*) FROM sqlite_master WHERE type='trigger' AND name LIKE 'metrics_purge%';")) > 1,
				"the triggers the rebuild dropped are back")
		end)
	end)

end)

helpers.describe("metrics writer: an older registry somebody else touched", function()
	local EXTENSIONS = {
		{ "an index", "CREATE INDEX mine ON devices(name);" },
		{ "a trigger", "CREATE TRIGGER mine AFTER INSERT ON meta BEGIN SELECT 1; END;" },
		{ "a view", "CREATE VIEW mine AS SELECT name FROM devices;" },
		{ "a foreign key to it", "CREATE TABLE mine(id TEXT REFERENCES devices(device_id));" },
	}
	for _, case in ipairs(EXTENSIONS) do
		helpers.it("is left untouched when somebody added " .. case[1], function()
			unopened(old_store(case[2]), function(writer, db)
				local before = snapshot(db)
				local answers
				local lines = Store.logged(function() answers = { writer.open_db(db) } end)
				helpers.assert_eq(answers, { false, "store_refused" })
				helpers.assert_eq(Store.count(lines, "error", "dependent or unreadable schema"), 1)
				helpers.assert_eq(Store.count(lines, "error", "Unable to upgrade device registry"), 1)
				helpers.assert_nil(writer.get_db_path())
				helpers.assert_eq(snapshot(db), before)
			end)
		end)
	end

	helpers.it("is left untouched when its columns are not the shipped ones", function()
		local function prepare(db)
			Store.sql(db, ".output /dev/null\n" .. Store.schema())
			Store.sql(db, "DROP TABLE devices; " .. (OLD_REGISTRY:gsub("\n%)$", ", mine TEXT\n)")) .. ";")
		end
		unopened(prepare, function(writer, db)
			local before = snapshot(db)
			helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
			helpers.assert_eq(snapshot(db), before)
		end)
	end)

	Store.it_each_mode("stays as it was while another process is writing the store", function(mode)
		unopened(old_store(), function(writer, db, dir)
			local before = snapshot(db)
			local marker = dir .. "/reserved"
			local holder = assert(io.popen("sqlite3 '" .. db .. "' >/dev/null", "w"))
			assert(holder:write("BEGIN IMMEDIATE;\n.system touch '" .. marker .. "'\n") and holder:flush())
			local uv = require("luv")
			for _ = 1, 500 do
				if uv.fs_stat(marker) then break end
				uv.sleep(10)
			end
			local answers = { writer.open_db(db, { persistent_child = mode == "child" }) }
			holder:close()
			helpers.assert_eq(answers, { false, "store_refused" })
			helpers.assert_nil(writer.get_db_path())
			helpers.assert_eq(snapshot(db), before)
			helpers.assert_eq(writer.open_db(db), true, "the next start upgrades it")
		end)
	end)
end)

--- A store written before the UTC offset column, its old triggers included.
local function store_without_offset(db)
	local schema = Store.schema():gsub("\n%s*utc_offset_min%s[^\n]*", "")
	Store.sql(db, ".output /dev/null\n" .. schema)
	Store.sql(db, "INSERT INTO events_shortcut(device_id,id,ts,date,app,key) VALUES"
		.. " ('old',1,'2026-01-01 09:00:00','2026-01-01','a','k');"
		.. "CREATE TRIGGER metrics_purge_apply AFTER INSERT ON events_system BEGIN SELECT 'stale'; END;")
end

local function offset_tables(db)
	return Store.value(db, "SELECT count(*) FROM sqlite_master m JOIN pragma_table_info(m.name) p "
		.. "WHERE m.type='table' AND m.name LIKE 'events_%' AND p.name='utc_offset_min';")
end

helpers.describe("metrics writer: raw tables without the UTC offset", function()
	Store.it_each_mode("gain the column, keep their rows and take the current purge triggers", function(mode)
		unopened(store_without_offset, function(writer, db)
			helpers.assert_eq(offset_tables(db), "0", "the fixture must be an older store")
			local lines = Store.logged(function()
				helpers.assert_eq(writer.open_db(db, { persistent_child = mode == "child" }), true)
			end)
			helpers.assert_eq(Store.count(lines, "info", "gained the UTC offset column on 15 raw table(s)"), 1)
			helpers.assert_eq(offset_tables(db), "15")
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_shortcut WHERE utc_offset_min IS NULL;"), "1")
			helpers.assert_eq(Store.value(db,
				"SELECT count(*) FROM sqlite_master WHERE name='metrics_purge_apply' AND sql LIKE '%stale%';"), "0")
			-- A purge now erases the old row, and a replay of it is not taken back.
			helpers.assert_eq(writer.insert_system_events("new", { { ts = "2026-02-01 00:00:00",
				date = "2026-02-01", action = "metrics_purge", metadata = { utc = "2026-02-01 00:00:00" } } }), true)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_shortcut;"), "0")
		end)
	end)

	helpers.it("gain nothing while another process is writing the store", function()
		-- Every other object already exists, so the column is the only write due.
		local function prepare(db)
			store_without_offset(db)
			for _, name in ipairs({ "media_schema.sql", "purge_schema.sql" }) do
				local file = assert(io.open(helpers.driver_root() .. "/../_shared/metrics/data/db/" .. name, "rb"))
				Store.sql(db, file:read("*a"))
				file:close()
			end
		end
		unopened(prepare, function(writer, db, dir)
			local marker = dir .. "/reserved"
			local holder = assert(io.popen("sqlite3 '" .. db .. "' >/dev/null", "w"))
			assert(holder:write("BEGIN IMMEDIATE;\n.system touch '" .. marker .. "'\n") and holder:flush())
			local uv = require("luv")
			for _ = 1, 500 do
				if uv.fs_stat(marker) then break end
				uv.sleep(10)
			end
			local answers
			local lines = Store.logged(function() answers = { writer.open_db(db) } end)
			holder:close()
			helpers.assert_eq(answers, { false, "store_refused" })
			helpers.assert_eq(Store.count(lines, "error", "The UTC offset column could not be added"), 1)
			helpers.assert_eq(offset_tables(db), "0")
			helpers.assert_eq(writer.open_db(db), true)
			helpers.assert_eq(offset_tables(db), "15")
		end)
	end)
end)

helpers.describe("metrics writer: the purge tombstone on a current store", function()
	Store.it_each_mode("erases every earlier typed row and count of this device", function(mode)
		Store.with({ mode = mode }, function(writer, db)
			local before = { ts = "2026-10-14 08:00:00.000", date = "2026-10-14", app = "a", text = "typed" }
			local after = { ts = "2026-10-16 08:00:00.000", date = "2026-10-16", app = "a", text = "later" }
			helpers.assert_eq(writer.insert_typing_events(DEVICE, { before, after }), true)
			helpers.assert_eq(writer.upsert_ngrams(DEVICE, "2026-10-14", "a", { t = 1 }), true)
			helpers.assert_eq(writer.upsert_ngrams(DEVICE, "2026-10-16", "a", { l = 1 }), true)
			helpers.assert_eq(writer.insert_system_events(DEVICE, { { ts = "2026-10-15 12:00:00.000",
				date = "2026-10-15", action = "metrics_purge", metadata = { utc = "2026-10-15 12:00:00.000" } } }), true)
			helpers.assert_eq(Store.value(db, "SELECT group_concat(text) FROM events_typing;"), "later")
			helpers.assert_eq(Store.value(db, "SELECT group_concat(token) FROM ngram_chars;"), "l")
			helpers.assert_eq(Json.decode(Store.value(db,
				"SELECT metadata_json FROM events_system WHERE action='metrics_purge';")),
				{ utc = "2026-10-15 12:00:00.000" })
		end)
	end)
end)

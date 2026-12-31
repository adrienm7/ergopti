--- tests/unit/metrics/engine/journal/test_sqlite_writer_cache_file.lua

--- ==============================================================================
--- MODULE: Writer Cache File Tests
--- DESCRIPTION:
--- What opening leaves in the typing history file, whether it is new, empty or
--- written by an earlier version, and what a later open finds there.
---
--- FEATURES & RATIONALE:
--- 1. A real SQLite (the command line tool) judges every statement; a host
---    without the tool skips these cases.
--- ==============================================================================

local helpers = require("tests.helpers")
local Disk = require("tests.support.metrics.writer_disk_fixture")
local Writer = require("tests.support.metrics.writer_fixture")

local lines = Writer.lines

local ACCOUNTING = { "prompt_tokens", "completion_tokens", "total_tokens", "est_cost_usd" }

--- A cache as an earlier version left it: the current schema, then `changes`.
local function earlier(changes)
	return function(path) Disk.sql(path, Disk.schema() .. "\n" .. (changes or "")) end
end

local function has_column(path, table_name, column)
	return #Disk.rows(path, "SELECT 1 AS x FROM pragma_table_info('" .. table_name .. "') WHERE name='"
		.. column .. "'") == 1
end

local function has_object(path, name)
	return #Disk.rows(path, "SELECT 1 AS x FROM sqlite_master WHERE name='" .. name .. "'") == 1
end

local function contains(list, needle)
	for _, line in ipairs(list) do
		if line:find(needle, 1, true) then return true end
	end
	return false
end

helpers.describe("a new or empty history file", function()
	for _, case in ipairs({ { name = "no file" },
		{ name = "an empty file", before = function(path) assert(io.open(path, "wb")):close() end } }) do
		helpers.it("builds the whole history store over " .. case.name, function()
			Disk.run({ before = case.before }, function(writer, world)
				helpers.assert_eq(writer.open_db(), true)
				helpers.assert_eq(lines(world, "error"), {})
				helpers.assert_true(has_object(world.path, "events_typing"))
				helpers.assert_true(has_object(world.path, "metrics_purge_timed_apply"), "erasures apply")
				helpers.assert_eq(writer.get_next_event_id(), 1)
			end)
		end)
	end

	helpers.it("announces the bootstrap once, not on the next open", function()
		Disk.run({}, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_true(contains(lines(world, "start"), world.path), "the start names the file")
			helpers.assert_true(contains(lines(world, "success"), "Schema applied"))
			helpers.assert_eq(writer.close_db(), true)
			world.logs = {}
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(world.logs, {}, "a current cache opens without a word")
		end)
	end)

	helpers.it("registers a device whose system version is unknown with none", function()
		Disk.run({ device = { device_id = Writer.DEVICE, name = "n", os = "darwin", host_signature = "s",
			created_at = "c" } }, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			local device = Disk.rows(world.path, "SELECT os_version, name FROM devices")[1]
			helpers.assert_eq({ device.os_version, device.name }, { "", "n" })
		end)
	end)
end)

helpers.describe("a history file of an earlier version", function()
	helpers.it("gains the recording offset on every table that lacks it, for good", function()
		Disk.run({ before = earlier("ALTER TABLE events_typing DROP COLUMN utc_offset_min;"
			.. "ALTER TABLE events_shortcut DROP COLUMN utc_offset_min;") }, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(writer.close_db(), true)
			helpers.assert_true(has_column(world.path, "events_typing", "utc_offset_min"))
			helpers.assert_true(has_column(world.path, "events_shortcut", "utc_offset_min"))
			helpers.assert_true(contains(lines(world, "info"), "on 2 raw table(s)"))
		end)
	end)

	helpers.it("gains the assistant cost columns and then stores them", function()
		local drop = {}
		for _, column in ipairs(ACCOUNTING) do
			drop[#drop + 1] = "ALTER TABLE events_llm DROP COLUMN " .. column .. ";"
		end
		Disk.run({ before = earlier(table.concat(drop)) }, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			for _, column in ipairs(ACCOUNTING) do
				helpers.assert_true(has_column(world.path, "events_llm", column), column)
			end
		end)
	end)

	helpers.it("gains the late index and says so", function()
		Disk.run({ before = earlier("DROP INDEX idx_events_typing_device_ts_id;") }, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_true(has_object(world.path, "idx_events_typing_device_ts_id"))
			helpers.assert_true(contains(lines(world, "info"), "idx_events_typing_device_ts_id"))
		end)
	end)

	helpers.it("stops being in write-ahead mode, so the cache stays one file", function()
		Disk.run({ before = earlier("PRAGMA journal_mode = WAL;") }, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(Disk.sql(world.path, "PRAGMA journal_mode;"), "delete")
		end)
	end)

	helpers.it("gets back every counter it is missing, at its starting value", function()
		local expected = { next_event_id = "1", today_log_offset = "0", today_log_date = "", ngram_ctx_json = "{}",
			local_data_sql_outbox = "", aggregate_cache_revision = "0", rev = "0", last_applied_data_sql_off = "0" }
		Disk.run({ before = earlier("DELETE FROM meta WHERE key <> 'schema_version';") }, function(writer)
			helpers.assert_eq(writer.open_db(), true)
			for key, value in pairs(expected) do helpers.assert_eq(writer.get_meta(key), value, key) end
		end)
	end)

	helpers.it("is refused, not renumbered, when its event counter reads 'nil'", function()
		Disk.run({ before = earlier("INSERT OR REPLACE INTO meta VALUES ('next_event_id','nil');") }, function(writer)
			helpers.assert_eq(writer.open_db(), false)
			helpers.assert_nil(writer.get_db())
		end)
	end)
end)

helpers.describe("stored metadata rewritten in a history file", function()
	local ROWS = "INSERT INTO events_system (device_id,id,ts,date,action,metadata_json) VALUES "
		.. "('d',1,'t','2026-03-04','wake','old'),('d',2,'t','2026-03-04','wake',NULL),"
		.. "('d',3,'t','2026-03-04','sleep','old');"

	helpers.it("changes the filled rows of the named action only", function()
		Disk.run({ before = earlier(ROWS) }, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(writer.replace_event_metadata("wake", function() return "new" end, {}), 1)
			local stored = {}
			for _, row in ipairs(Disk.rows(world.path,
				"SELECT IFNULL(metadata_json,'-') AS m FROM events_system ORDER BY id")) do
				stored[#stored + 1] = row.m
			end
			helpers.assert_eq(stored, { "new", "-", "old" })
		end)
	end)
end)

helpers.describe("the mark of a sealed ledger in a history file", function()
	helpers.it("is emptied when a row goes in clear", function()
		Disk.run({}, function(writer)
			local key = require("metrics.engine.privacy.vault_data").migration.ledger_meta
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(writer.set_meta(key, "vault-1"), true)
			writer.build_inserts({ type = "typing", timestamp = "2026-03-04 10:00:00", text = "t" })
			helpers.assert_eq(writer.get_meta(key), "")
		end)
	end)
end)

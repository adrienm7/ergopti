--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_refusal_edges.lua

--- ==============================================================================
--- MODULE: What The Metrics Writer Refuses Without Leaving A Trace
--- DESCRIPTION:
--- Refusals that must stop before anything is done: a store that can no longer
--- be written, a packaged file read half way, a backup folder nobody could
--- check. Each leaves the store, the folder and the ids as they were.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE
local DAY = "2026-10-15"
local TS = DAY .. " 10:00:00.000"

--- Runs the body with `owner[name]` replaced by what `make` returns for it.
local function replaced(owner, name, make, body)
	local original = owner[name]
	owner[name] = make(original)
	local ok, reason = xpcall(body, debug.traceback)
	owner[name] = original
	if not ok then error(reason, 0) end
end

local function media_press(extra)
	local event = { action = "physical_media_press", media_id = "media.play_pause", timestamp = TS,
		capture = "linux_evdev", device = "1", app = "kate" }
	for key, value in pairs(extra or {}) do event[key] = value end
	return event
end

local function next_id(db)
	return Store.value(db, "SELECT value FROM meta WHERE key='linux_next_event_id';")
end

helpers.describe("metrics writer: a store it may no longer touch", function()
	--- What every entry that needs an open store answers.
	local function answers(writer)
		return {
			revision = tostring(writer.get_revision()),
			registered = writer.register_device(DEVICE, "late"),
			media_ready = writer.media_available(),
			media = writer.insert_media_events(DEVICE, { media_press() }, 200),
			media_again = writer.rebuild_media(DEVICE, 200),
			categories = writer.drop_legacy_category_scores(),
			script = writer.exec_sql("INSERT INTO meta VALUES('late','1');"),
			rows = tostring(writer.query_rows("SELECT 1;")),
		}
	end
	local NOTHING = { revision = "nil", registered = false, media_ready = false, media = false, media_again = false,
		categories = false, script = false, rows = "nil" }

	helpers.it("answers nothing and writes nothing while its private file is unsettled, then works again", function()
		local name, state = "core.fs.engine.private_sqlite_file", { settled = true }
		replaced(package.loaded, name, function()
			return { admit = function() return true end, is_settled = function() return state.settled end }
		end, function()
			Store.with({}, function(writer, db)
				state.settled = false
				helpers.assert_eq(answers(writer), NOTHING)
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM devices;"), "0")
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key='late';"), "0")
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_system;"), "0")
				state.settled = true
				helpers.assert_eq(writer.media_available(), true)
				helpers.assert_eq(writer.register_device(DEVICE, "late"), true)
			end)
		end)
	end)

	helpers.it("answers nothing once closed", function()
		Store.with({}, function(writer)
			writer.close_db()
			local lines = Store.logged(function() helpers.assert_eq(answers(writer), NOTHING) end)
			helpers.assert_eq(Store.count(lines, "error", ""), 0, "a closed store is no fault to report")
		end)
	end)

	if rawget(_G, "jit") then
		helpers.it("migrates nothing once a media batch left it in doubt", function()
			Store.with({ mode = "child" }, function(writer)
				local child = require("metrics.engine.journal.sqlite_child")
				replaced(child, "run", function(run)
					return function(program, path, script, deadline)
						if script:find("INSERT INTO events_system", 1, true) then return { status = "lost", detail = "deadline" } end
						return run(program, path, script, deadline)
					end
				end, function()
					helpers.assert_eq(writer.insert_media_events(DEVICE, { media_press() }, 200), false)
				end)
				helpers.assert_eq(writer.ensure_token_encoding(), false)
				helpers.assert_eq(writer.ensure_awake_definition(DEVICE, DAY), false)
				helpers.assert_eq(writer.close_db(), false, "the lost batch is not forgotten by a close")
			end)
		end)
	end
end)

helpers.describe("metrics writer: a packaged file read half way", function()
	for _, case in ipairs({ { "the schema", "data/db/schema.sql", "Cannot read schema.sql at" },
		{ "the media schema", "media_schema.sql", "Cannot read packaged semantic media resource" } }) do
		helpers.it("refuses the open rather than run half of " .. case[1], function()
			Store.with({ open = false }, function(writer, db)
				local lines = Store.logged(function()
					replaced(require("core.fs.adapters.file_system"), "read_with_status", function(read)
						return function(path)
							local text, status = read(path)
							if path:find(case[2], 1, true) then return text:sub(1, #text / 2), "io_error" end
							return text, status
						end
					end, function() helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" }) end)
				end)
				helpers.assert_eq(Store.count(lines, "error", case[3]), 1)
				if case[1] == "the schema" then
					helpers.assert_eq(Store.count(lines, "error", "io_error"), 1, "the reason is named")
				end
				helpers.assert_eq(writer.open_db(db), true)
			end)
		end)
	end

	helpers.it("refuses the open when a packaged file has no path", function()
		Store.with({ open = false }, function(writer, db)
			local lines = Store.logged(function()
				replaced(require("core.fs.engine.paths"), "shared", function(shared)
					return function(relative)
						if relative:find("media_schema.sql", 1, true) then return nil end
						return shared(relative)
					end
				end, function() helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" }) end)
			end)
			helpers.assert_eq(Store.count(lines, "error", "Cannot read"), 0, "a missing tree is not a read that failed")
			helpers.assert_eq(writer.get_db_path(), nil)
			helpers.assert_eq(writer.open_db(db), true)
		end)
	end)

	helpers.it("adds no column to an older store whose registry it then cannot upgrade", function()
		local function columns(db)
			return Store.value(db, "SELECT count(*) FROM pragma_table_info('events_shortcut') WHERE name='utc_offset_min';")
		end
		local function prepare(db)
			Store.sql(db, ".output /dev/null\n" .. Store.schema())
			Store.sql(db, "ALTER TABLE events_shortcut DROP COLUMN utc_offset_min; DROP TABLE devices; CREATE TABLE devices (\n"
				.. " device_id TEXT PRIMARY KEY, name TEXT NOT NULL,\n"
				.. " os TEXT NOT NULL CHECK(os IN ('darwin','windows')), os_version TEXT,\n"
				.. " host_signature TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,\n"
				.. " imported_data_sql_size INTEGER NOT NULL DEFAULT 0, imported_data_sql_sha256 TEXT\n);")
		end
		Store.with({ open = false, prepare = prepare }, function(writer, db)
			replaced(require("core.fs.engine.paths"), "shared", function(shared)
				return function(relative)
					if relative:find("purge_schema.sql", 1, true) then return "/nonexistent/purge.sql" end
					return shared(relative)
				end
			end, function() helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" }) end)
			helpers.assert_eq(columns(db), "0")
			helpers.assert_eq(writer.open_db(db), true)
			helpers.assert_eq(columns(db), "1")
		end)
	end)
end)

helpers.describe("metrics writer: a backup folder it could not check", function()
	for _, case in ipairs({
		{ "nothing can look at a file", { fs_lstat = false } },
		{ "the user cannot be known", { getuid = false } },
		{ "asking for the user raises", { getuid = function() error("refused") end } },
		{ "the user has no number", { getuid = function() return nil end } },
	}) do
		helpers.it("is not made when " .. case[1], function()
			Store.with({}, function(writer, db, dir)
				Store.sql(db, "INSERT INTO ngram_chars(device_id,date,app,token,c) VALUES('" .. DEVICE .. "','" .. DAY
					.. "','a','[COMMA]',1);")
				replaced(package.loaded, "luv", function(real)
					return setmetatable({}, { __index = function(_, name)
						if case[2][name] ~= nil then return case[2][name] end
						return real[name]
					end })
				end, function() helpers.assert_eq(writer.ensure_token_encoding(), false) end)
				local left = {}
				local scan = assert(require("luv").fs_scandir(dir))
				for name, kind in function() return require("luv").fs_scandir_next(scan) end do
					if kind == "directory" then left[#left + 1] = name end
				end
				helpers.assert_eq(left, {})
				helpers.assert_eq(Store.value(db, "SELECT token FROM ngram_chars;"), "[COMMA]")
			end)
		end)
	end
end)

helpers.describe("metrics writer: a call with nothing to start", function()
	helpers.it("makes no folder that is there, with no process", function()
		Store.with({ open = false }, function(writer, db)
			local commands = {}
			replaced(os, "execute", function(execute)
				return function(command)
					commands[#commands + 1] = command
					return execute(command)
				end
			end, function() helpers.assert_eq(writer.open_db(db), true) end)
			helpers.assert_eq(commands, {})
		end)
	end)

	helpers.it("writes no empty key code map", function()
		Store.with({}, function(writer)
			local started = 0
			replaced(io, "popen", function(popen)
				return function(...)
					started = started + 1
					return popen(...)
				end
			end, function() helpers.assert_eq(writer.upsert_scancodes(DEVICE, DAY, "a", {}), true) end)
			helpers.assert_eq(started, 0)
		end)
	end)

	helpers.it("takes one id for one event", function()
		Store.with({}, function(writer, db)
			for expected = 2, 3 do
				helpers.assert_eq(writer.insert_media_events(DEVICE, { media_press() }, 200), true)
				helpers.assert_eq(next_id(db), tostring(expected))
			end
		end)
	end)

	helpers.it("takes no id for a media event it could not store", function()
		Store.with({}, function(writer, db)
			helpers.assert_eq(writer.insert_media_events(DEVICE, { media_press() }, 200), true)
			local before = next_id(db)
			helpers.assert_eq(writer.insert_media_events(DEVICE, { media_press({ capture = function() end }) }, 200), false)
			helpers.assert_eq(next_id(db), before)
		end)
	end)
end)

helpers.describe("metrics writer: an open that raises", function()
	for _, port in ipairs({
		{ "metrics.engine.journal.open_probe", "read", "the probe" },
		{ "core.fs.adapters.file_system", "read_with_status", "the packaged media data" },
	}) do
		helpers.it("leaves no store half open when " .. port[3] .. " raises, and opens at the next try", function()
			Store.with({ open = false }, function(writer, db)
				local called
				replaced(require(port[1]), port[2], function()
					return function() error("no process left") end
				end, function() called = pcall(writer.open_db, db) end)
				helpers.assert_eq(called, false, "the failure is still told")
				helpers.assert_eq(writer.is_available(), false)
				helpers.assert_eq(writer.get_db_path(), nil)
				helpers.assert_eq(writer.media_available(), false)
				helpers.assert_eq(writer.open_db(db), true)
				helpers.assert_eq(writer.media_available(), true)
			end)
		end)
	end
end)

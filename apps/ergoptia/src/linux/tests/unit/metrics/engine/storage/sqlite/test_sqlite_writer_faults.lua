--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_faults.lua

--- ==============================================================================
--- MODULE: Faults Around A Metrics Write
--- DESCRIPTION:
--- A packaged file that cannot be read, a sqlite3 process that cannot be
--- started or heard to the end, what the log says about each, and what reaches
--- the typed columns when a vault seals them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE
local TAG = "metrics.engine.journal.sqlite_writer"
local DAY = "2026-10-15"
local TS = DAY .. " 10:00:00.000"
local SHARED = helpers.driver_root() .. "/../_shared"

local function shortcut()
	return { { ts = TS, date = DAY, app = "a", key = "k" } }
end

--- Runs the body with `owner[name]` replaced.
local function replaced(owner, name, value, body)
	local original = owner[name]
	owner[name] = value(original)
	local ok, reason = xpcall(body, debug.traceback)
	owner[name] = original
	if not ok then error(reason, 0) end
end

--- A packaged resource that resolves to `path` (nil: not found).
local function with_resource(suffix, path, body)
	local Paths = require("core.fs.engine.paths")
	replaced(Paths, "shared", function(real)
		return function(relative)
			if relative:find(suffix, 1, true) then return path end
			return real(relative)
		end
	end, body)
end

--- A pipe for the command holding `needle` that fails in one way.
local function with_pipe_fault(needle, fault, body)
	replaced(io, "popen", function(popen)
		return function(command, mode)
			if not command:find(needle, 1, true) then return popen(command, mode) end
			if fault == "no pipe" then return nil end
			local pipe = popen(command, mode)
			return {
				read = function(_, format)
					if fault == "read raises" then error("read refused") end
					if fault == "read answers nothing" then return nil end
					local output = pipe:read(format)
					if fault == "no receipt" then return "" end
					return output
				end,
				close = function()
					pipe:close()
					if fault == "close raises" then error("close refused") end
					if fault == "close fails" then return nil, "close refused" end
					return true
				end,
			}
		end
	end, body)
end

local function descriptors()
	local uv, count = require("luv"), 0
	local scan = assert(uv.fs_scandir("/proc/self/fd"))
	while uv.fs_scandir_next(scan) do count = count + 1 end
	return count
end

helpers.describe("metrics writer: a packaged file that cannot be read", function()
	local CASES = {
		{ "schema.sql is nowhere", "data/db/schema.sql", nil, "schema.sql is unreachable" },
		{ "schema.sql is unreadable", "data/db/schema.sql", "/nonexistent/schema.sql", "Cannot read schema.sql at" },
		{ "the media schema is nowhere", "media_schema.sql", nil },
		{ "the media schema is unreadable", "media_schema.sql", "/nonexistent/media.sql", "Cannot read packaged" },
		{ "the purge schema is unreadable", "purge_schema.sql", "/nonexistent/purge.sql", "Cannot read packaged" },
		{ "the media catalogue is unreadable", "metrics_media_keys.json", "/nonexistent/keys.json",
			"Cannot read packaged" },
		{ "the media catalogue is nowhere", "metrics_media_keys.json", nil },
		{ "the media catalogue is no catalogue", "metrics_media_keys.json", SHARED .. "/metrics/data/db/schema.sql",
			"schema or catalogue admission refused" },
	}
	for _, case in ipairs(CASES) do
		helpers.it("refuses the open when " .. case[1] .. ", then opens once it is back", function()
			Store.with({ open = false }, function(writer, db)
				local answers
				local lines = Store.logged(function()
					with_resource(case[2], case[3], function() answers = { writer.open_db(db) } end)
				end)
				helpers.assert_eq(answers, { false, "store_refused" })
				helpers.assert_nil(writer.get_db_path())
				helpers.assert_eq(writer.media_available(), false)
				if case[4] then helpers.assert_eq(Store.count(lines, "error", case[4]), 1) end
				if case[4] ~= "schema or catalogue admission refused" then
					helpers.assert_eq(Store.count(lines, "error", "catalogue admission refused"), 0,
						"an unreadable file is not reported as an invalid one")
				end
				helpers.assert_eq(writer.open_db(db), true)
				helpers.assert_eq(writer.media_available(), true)
			end)
		end)
	end

	helpers.it("keeps an older device registry when the purge schema names no trigger", function()
		local function prepare(db)
			Store.sql(db, ".output /dev/null\n" .. Store.schema())
			Store.sql(db, "DROP TABLE devices; CREATE TABLE devices (\n device_id TEXT PRIMARY KEY, name TEXT NOT NULL,\n"
				.. " os TEXT NOT NULL CHECK(os IN ('darwin','windows')), os_version TEXT,\n"
				.. " host_signature TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL,\n"
				.. " imported_data_sql_size INTEGER NOT NULL DEFAULT 0, imported_data_sql_sha256 TEXT\n);")
		end
		Store.with({ open = false, prepare = prepare }, function(writer, db)
			local before = Store.sql(db, "SELECT sql FROM sqlite_master WHERE name='devices';")
			local lines = Store.logged(function()
				with_resource("purge_schema.sql", SHARED .. "/metrics/data/db/media_schema.sql", function()
					helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
				end)
				with_resource("purge_schema.sql", "/nonexistent/purge.sql", function()
					helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
				end)
			end)
			helpers.assert_eq(Store.count(lines, "error", "declares no trigger"), 1)
			helpers.assert_eq(Store.sql(db, "SELECT sql FROM sqlite_master WHERE name='devices';"), before)
		end)
	end)
end)

local function with_writer(body)
	Store.with({ mode = "process" }, body)
end

helpers.describe("metrics writer: a sqlite3 process that fails", function()
	helpers.it("answers false when no process can be started", function()
		with_writer(function(writer, db)
			local lines = Store.logged(function()
				with_pipe_fault("sqlite3", "no pipe", function()
					helpers.assert_eq(writer.set_meta("probe", "1"), false)
					helpers.assert_nil(writer.query_rows("SELECT 1;"))
					helpers.assert_nil(writer.get_revision())
				end)
			end)
			helpers.assert_eq(Store.count(lines, "error", "Cannot spawn the sqlite3 CLI"), 1)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key='probe';"), "0")
		end)
	end)

	helpers.it("refuses a script holding a raw NUL, which the shell would cut short", function()
		with_writer(function(writer, db)
			local lines = Store.logged(function()
				helpers.assert_eq(writer.exec_sql("INSERT INTO meta VALUES('cut','1');\0"), false)
				helpers.assert_nil(writer.query_rows("SELECT 1;\0"))
			end)
			helpers.assert_eq(Store.count(lines, "error", "Cannot compose the sqlite3 command"), 1)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key='cut';"), "0")
		end)
	end)

	for _, fault in ipairs({ "read raises", "read answers nothing", "close raises", "close fails" }) do
		helpers.it("answers no query when the reader's " .. fault, function()
			with_writer(function(writer)
				assert(writer.set_meta("probe", "1"))
				local lines = Store.logged(function()
					with_pipe_fault("SELECT", fault, function()
						helpers.assert_nil(writer.query_rows("SELECT value FROM meta WHERE key='probe';"))
					end)
				end)
				helpers.assert_eq(Store.count(lines, "warn", "could not be completely read and closed"), 1)
			end)
		end)
	end

end)

helpers.describe("metrics writer: what it takes and says for an outcome", function()
	helpers.it("takes the script's exit receipt, not the pipe's close, as an ordinary write's outcome", function()
		with_writer(function(writer, db)
			with_pipe_fault("'probe'", "close fails", function()
				helpers.assert_eq(writer.set_meta("probe", "1"), true)
			end)
			local lines = Store.logged(function()
				with_pipe_fault("'probe'", "no receipt", function()
					helpers.assert_eq(writer.set_meta("probe", "2"), false)
				end)
			end)
			helpers.assert_eq(Store.count(lines, "error", "SQLite write refused"), 1)
			helpers.assert_true(Store.value(db, "SELECT value FROM meta WHERE key='probe';") ~= "")
		end)
	end)

	helpers.it("leaves no pipe open behind its statements", function()
		with_writer(function(writer)
			collectgarbage("collect")
			collectgarbage("stop")
			local before = descriptors()
			for index = 1, 10 do
				assert(writer.set_meta("probe", index))
				assert(writer.get_meta("probe"))
			end
			local after = descriptors()
			collectgarbage("restart")
			helpers.assert_eq(after, before)
		end)
	end)

	Store.it_each_mode("logs no error and no warning for statements that succeed", function(mode)
		Store.with({ mode = mode }, function(writer)
			local lines = Store.logged(function()
				assert(writer.register_device(DEVICE))
				assert(writer.insert_shortcut_events(DEVICE, shortcut()))
				helpers.assert_nil(writer.get_meta("absent"))
				helpers.assert_eq({ writer.read_open_walk(DEVICE) }, { nil, true })
				assert(writer.ensure_token_encoding())
				assert(writer.ensure_awake_definition(DEVICE, DAY))
			end)
			helpers.assert_eq(Store.count(lines, "error", ""), 0)
			helpers.assert_eq(Store.count(lines, "warn", ""), 0)
			helpers.assert_eq(Store.count(lines, "debug", "Device registered"), 1)
			helpers.assert_eq(Store.count(lines, "info", "keep-awake awake_ms definition (from " .. DAY), 1)
		end)
	end)

	helpers.it("says when a store opens, closes, and was already upgraded", function()
		Store.with({ open = false }, function(writer, db)
			local lines = Store.logged(function()
				assert(writer.open_db(db))
				writer.close_db()
				assert(writer.open_db(db))
			end)
			helpers.assert_eq(Store.count(lines, "success", "Schema bootstrapped"), 1)
			helpers.assert_eq(Store.count(lines, "debug", "SQLite database open: " .. db), 2)
			helpers.assert_eq(Store.count(lines, "debug", "SQLite database closed"), 1)
			helpers.assert_eq(Store.count(lines, "info", "gained the UTC offset column"), 0)
			helpers.assert_eq(Store.count(lines, "error", ""), 0)
			local tagged = 0
			for _, line in ipairs(lines) do
				if line:find("[" .. TAG .. "]", 1, true) then tagged = tagged + 1 end
			end
			helpers.assert_true(tagged >= 4, "the writer's lines carry its module name")
		end)
	end)

	helpers.it("says once that the sqlite3 program is missing, however often it is asked", function()
		Store.with({ open = false }, function(writer, db)
			local lines = Store.logged(function()
				helpers.with_available_programs({}, function()
					writer.open_db(db)
					writer.open_db(db)
				end)
			end)
			helpers.assert_eq(Store.count(lines, "error", "SQLite persistence disabled"), 1)
		end)
	end)
end)

--- A cipher that seals: each value is replaced by what identifies its sealing.
local function with_sealing(body)
	local Cipher = require("metrics.engine.privacy.text_cipher")
	local function seal(device, id, value) return "sealed:" .. device .. ":" .. tostring(id) .. ":" .. #value end
	replaced(Cipher, "is_sealing", function() return function() return true end end, function()
		replaced(Cipher, "encrypt", function() return seal end, body)
	end)
end

helpers.describe("metrics writer: what a vault seals", function()
	helpers.it("stores no typed text of any family in clear", function()
		Store.with({ mode = "process" }, function(writer, db)
			with_sealing(function()
				assert(writer.insert_typing_events(DEVICE, { { ts = TS, date = DAY, app = "a", text = "secret",
					events_json = "[1]" } }))
				assert(writer.insert_hotstring_events(DEVICE, { { ts = TS, date = DAY, app = "a", trigger = "secret",
					replacement = "secret" } }))
				assert(writer.insert_llm_events(DEVICE, { { ts = TS, date = DAY, app = "a", kind = "accepted",
					context = "secret", prediction = "secret", deleted_text = "secret" } }))
			end)
			local typed = Store.value(db, "SELECT text || ' ' || events_json FROM events_typing;")
			local text_id, json_id = typed:match("^sealed:" .. DEVICE:gsub("%-", "%%-") .. ":(%w+):6 sealed:" .. DEVICE:gsub("%-", "%%-") .. ":(%w+):3$")
			helpers.assert_true(text_id ~= nil and text_id ~= json_id, "two columns of one row share an IV: " .. typed)
			local hotstring = Store.value(db, "SELECT trigger || ' ' || replacement FROM events_hotstring;")
			local llm = Store.value(db, "SELECT context || ' ' || prediction || ' ' || deleted_text FROM events_llm;")
			for _, stored in ipairs({ hotstring, llm }) do
				helpers.assert_true(stored:find("secret", 1, true) == nil and stored:find("sealed:", 1, true) == 1, stored)
			end
		end)
	end)

	helpers.it("stores a hotstring field that is not text as empty", function()
		Store.with({ mode = "process" }, function(writer, db)
			assert(writer.insert_hotstring_events(DEVICE, { { ts = TS, date = DAY, app = 7, trigger = 12,
				replacement = false, h_type = {} } }))
			helpers.assert_eq(Store.value(db, "SELECT app || '|' || trigger || '|' || replacement || '|' || h_type"
				.. " FROM events_hotstring;"), "|||")
		end)
	end)
end)

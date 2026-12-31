--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_odd_answers.lua

--- ==============================================================================
--- MODULE: The Metrics Writer Given Odd Answers
--- DESCRIPTION:
--- What the writer does when an open stops half way, when SQLite or a file
--- answers something unusual, and when a caller hands it an unusual value.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")
local DEVICE, DAY = Store.DEVICE, "2026-10-15"
local TS = DAY .. " 10:00:00.000"

--- Runs the body with `owner[name]` replaced by what `make` returns for it.
local function replaced(owner, name, make, body)
	local original = owner[name]
	owner[name] = make(original)
	local ok, reason = xpcall(body, debug.traceback)
	owner[name] = original
	if not ok then error(reason, 0) end
end

local function press()
	return { action = "physical_media_press", media_id = "media.play_pause", timestamp = TS,
		capture = "linux_evdev", device = "1", app = "kate" }
end

-- Only the question an open asks about the device registry holds this text.
local PROBE = "name='devices'"

--- An open whose process port raises once the path of the store is kept.
local function open_that_raises(writer, db)
	replaced(io, "popen", function(popen) return function(command, mode)
		if command:find(PROBE, 1, true) then error("popen refused") end
		return popen(command, mode)
	end end, function() helpers.assert_eq((pcall(writer.open_db, db)), false) end)
end

helpers.describe("metrics writer: a store whose open stopped half way", function()
	helpers.it("refuses the open when the store cannot be read after its schema was completed", function()
		local function prepare(db)
			Store.sql(db, ".output /dev/null\n" .. Store.schema())
			Store.sql(db, "DELETE FROM meta WHERE key='schema_version';")
		end
		Store.with({ open = false, prepare = prepare }, function(writer, db)
			local probes = 0
			replaced(io, "popen", function(popen) return function(command, mode)
				if command:find(PROBE, 1, true) then
					probes = probes + 1
					if probes == 2 then return nil end
				end
				return popen(command, mode)
			end end, function() helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" }) end)
			helpers.assert_eq(probes, 2)
		end)
	end)

	helpers.it("has no media ready after a refused media schema and an open that raised", function()
		Store.with({}, function(writer, db)
			replaced(require("core.fs.adapters.file_system"), "read_with_status", function(read) return function(path)
				if path:find("media_schema.sql", 1, true) then return nil, "io_error" end
				return read(path)
			end end, function() helpers.assert_eq((writer.open_db(db)), false) end)
			open_that_raises(writer, db)
			helpers.assert_eq(writer.media_available(), false)
		end)
	end)

	helpers.it("has no media ready after a close and an open that raised", function()
		Store.with({}, function(writer, db)
			writer.close_db()
			open_that_raises(writer, db)
			helpers.assert_eq(writer.media_available(), false)
		end)
	end)

	helpers.it("judges no media batch once a refused reopen closed it", function()
		Store.with({}, function(writer, db)
			replaced(io, "popen", function() return function() return nil end end,
				function() helpers.assert_eq((writer.open_db(db)), false) end)
			helpers.assert_eq(writer.is_available(), false)
			local lines = Store.logged(function() helpers.assert_eq(writer.insert_media_events(DEVICE, {}, 200), false) end)
			helpers.assert_eq(Store.count(lines, "error", ""), 0)
		end)
	end)

	helpers.it("judges no media batch without its media policy", function()
		Store.with({}, function(writer, db)
			writer.close_db()
			open_that_raises(writer, db)
			local lines = Store.logged(function()
				helpers.assert_eq(writer.insert_media_events(DEVICE, { press() }, 200), false)
			end)
			helpers.assert_eq(Store.count(lines, "error", ""), 0)
		end)
	end)

	helpers.it("rebuilds no media without its media policy", function()
		Store.with({}, function(writer, db)
			writer.close_db()
			open_that_raises(writer, db)
			helpers.assert_eq(writer.rebuild_media(DEVICE, 200), false)
		end)
	end)
end)

helpers.describe("metrics writer: an unusual answer from SQLite or a file", function()
	helpers.it("takes a registry that names Linux at its first letter", function()
		Store.with({}, function(writer, db)
			writer.close_db()
			replaced(io, "popen", function(popen) return function(command, mode)
				if command:find(PROBE, 1, true) then
					return { read = function() return "linux\n\nERGOPTI_SQL_EXIT_STATUS=0\n" end, close = function() return true end }
				end
				return popen(command, mode)
			end end, function() helpers.assert_eq(writer.open_db(db), true) end)
		end)
	end)

	helpers.it("takes any backup that is not empty", function()
		Store.with({}, function(writer, db)
			Store.sql(db, "DELETE FROM meta WHERE key='ngram_token_encoding';"
				.. "INSERT INTO ngram_chars(device_id,date,app,token,c) VALUES('d','" .. DAY .. "','a','[',1);")
			replaced(io, "popen", function(popen) return function(command, mode)
				local snapshot = command:match("VACUUM INTO '([^']+)'")
				local pipe = popen(command, mode)
				if not snapshot then return pipe end
				return { read = function(_, f) return pipe:read(f) end, close = function()
					local closed = pipe:close()
					local file = assert(io.open(snapshot, "wb"))
					file:write("x")
					file:close()
					return closed
				end }
			end end, function() helpers.assert_eq(writer.ensure_token_encoding(), true) end)
		end)
	end)

	helpers.it("names the failed close, not what the seek said beside its answer", function()
		Store.with({ open = false }, function(writer, db)
			local lines
			replaced(require("core.fs.engine.regular_file_reader"), "open", function(open) return function(path)
				if path ~= db then return open(path) end
				return { seek = function() return 5, "seek note" end, close = function() return false, "close refused" end }
			end end, function() lines = Store.logged(function() helpers.assert_eq((writer.open_db(db)), false) end) end)
			helpers.assert_eq(Store.count(lines, "error", "seek note"), 0)
			helpers.assert_eq(Store.count(lines, "error", "Cannot inspect and close"), 1)
		end)
	end)

	helpers.it("writes no row under an id below zero", function()
		Store.with({}, function(writer, db)
			Store.sql(db, "CREATE TRIGGER lost AFTER UPDATE ON meta WHEN new.key='linux_next_event_id' BEGIN "
				.. "UPDATE meta SET value='-5' WHERE key='linux_next_event_id'; END;")
			helpers.assert_eq(writer.insert_typing_events(DEVICE, { { ts = TS, date = DAY, app = "a", text = "x" } }), false)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_typing;"), "0")
		end)
	end)
end)

helpers.describe("metrics writer: an unusual value from its caller", function()
	Store.it_each_mode("runs a script that starts with a shell command", function(mode)
		Store.with({ mode = mode }, function(writer, db)
			helpers.assert_eq(writer.exec_sql(".timeout 500\nINSERT INTO meta(key,value) VALUES('dot','1');"), true)
			helpers.assert_eq(Store.value(db, "SELECT value FROM meta WHERE key='dot';"), "1")
		end)
	end)

	helpers.it("writes a day given without its device under none", function()
		Store.with({}, function(writer, db)
			helpers.assert_eq(writer.upsert_system_day(nil, { date = DAY }), true)
			helpers.assert_eq(Store.value(db, "SELECT '<' || device_id || '>' FROM agg_system_day;"), "<>")
		end)
	end)

	helpers.it("starts no program to make the folder of a bare file name", function()
		Store.with({ open = false }, function(writer)
			local name, calls = "odd-" .. tostring({}):gsub("%W", "") .. ".sqlite", 0
			local opened
			replaced(os, "execute", function(execute) return function(...) calls = calls + 1; return execute(...) end end,
				function() opened = writer.open_db(name) end)
			writer.close_db()
			os.remove(name)
			helpers.assert_eq({ opened, calls }, { true, 0 })
		end)
	end)

	for given, payload in pairs({ nothing = false, ["no rows"] = {}, ["no aggregates"] = { raw = {} } }) do
		helpers.it("raises for a flush given " .. given .. ", even when it could not be sent", function()
			Store.with({}, function(writer)
				replaced(require("core.fs.engine.sqlite_batch_process"), "is_available",
					function() return function() return false end end,
					function() helpers.assert_eq((pcall(writer.start_flush, DEVICE, payload or nil)), false) end)
			end)
		end)
	end
end)

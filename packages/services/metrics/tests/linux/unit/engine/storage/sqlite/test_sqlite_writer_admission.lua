--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_admission.lua

--- ==============================================================================
--- MODULE: What A Store Must Prove Before It Is Written
--- DESCRIPTION:
--- The file checks an open makes before writing, the private-file cleanup it
--- still owes, the state a failed or closed open leaves for the next one, and
--- the processes it must not leave behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE
local SHARED = helpers.driver_root() .. "/../common"

local function replaced(owner, name, value, body)
	local original = owner[name]
	owner[name] = value(original)
	local ok, reason = xpcall(body, debug.traceback)
	owner[name] = original
	if not ok then error(reason, 0) end
end

local function with_resource(suffix, path, body)
	replaced(require("core.fs.engine.paths"), "shared", function(real)
		return function(relative)
			if relative:find(suffix, 1, true) then return path end
			return real(relative)
		end
	end, body)
end

--- The file probe answering for `db` through a stream of the test's own.
local function with_probe(db, answer, body)
	replaced(require("core.fs.engine.regular_file_reader"), "open", function(real)
		return function(path)
			if path == db then return answer() end
			return real(path)
		end
	end, body)
end

local function stream(seek, close)
	return function() return { seek = seek, close = close or function() return true end } end
end

local function unopened(body)
	Store.with({ open = false }, body)
end

local function child()
	return require("metrics.engine.journal.sqlite_child")
end

local function lock(db)
	local holder = Store.hold_lock(db, "EXCLUSIVE")
	return function() holder:close() end
end

--- Proves the next store is bootstrapped from nothing and takes rows.
local function assert_new_store_works(writer, path)
	helpers.assert_eq(writer.open_db(path), true, "a new store after a failed one")
	helpers.assert_eq(writer.register_device(DEVICE), true)
end

helpers.describe("metrics writer: looking at the file before writing it", function()
	local UNPROVEN = {
		{ "the position is not a number", stream(function() return "far" end), "refused to seek" },
		{ "the position is negative", stream(function() return -1 end) },
		{ "seeking raises", stream(function() error("seek exploded") end), "seek exploded" },
		{ "seeking is refused", stream(function() return nil, "seek refused" end), "seek refused" },
		{ "closing raises", stream(function() return 0 end, function() error("close exploded") end), "close exploded" },
		{ "closing is refused", stream(function() return 0 end, function() return nil, "close refused" end),
			"close refused" },
		{ "the file cannot be opened", function() return nil, "permission denied", 13 end, "permission denied" },
	}
	for _, case in ipairs(UNPROVEN) do
		helpers.it("refuses the store when " .. case[1] .. ", naming the reason", function()
			unopened(function(writer, db)
				local answers
				local lines = Store.logged(function()
					with_probe(db, case[2], function() answers = { writer.open_db(db) } end)
				end)
				helpers.assert_eq(answers, { false, "store_refused" })
				helpers.assert_nil(writer.get_db_path())
				helpers.assert_eq(Store.count(lines, "error", "inspect"), 1)
				if case[3] and case[1] ~= "the position is not a number" then
					helpers.assert_eq(Store.count(lines, "error", case[3]), 1)
				end
				helpers.assert_eq(require("luv").fs_stat(db).size, 0, "an unproven file is left alone")
				helpers.assert_eq(writer.open_db(db), true)
			end)
		end)
	end

	helpers.it("bootstraps a file that vanished between its admission and the look", function()
		unopened(function(writer, db)
			local answers
			with_probe(db, function() return nil, "gone", require("core.fs.engine.regular_file_reader").ENOENT end,
				function() answers = { writer.open_db(db) } end)
			helpers.assert_eq(answers, { true })
			helpers.assert_eq(writer.register_device(DEVICE), true)
		end)
	end)

	helpers.it("refuses a schema that SQLite cannot run", function()
		unopened(function(writer, db)
			local answers
			local lines = Store.logged(function()
				with_resource("data/db/schema.sql", SHARED .. "/metrics/data/db/metrics_no_sql.txt", function()
					answers = { writer.open_db(db) }
				end)
				with_resource("data/db/schema.sql", SHARED .. "/layouts/data/keycodes/metrics_media_keys.json", function()
					answers = { writer.open_db(db) }
				end)
			end)
			helpers.assert_eq(answers, { false, "store_refused" })
			helpers.assert_nil(writer.get_db_path())
			helpers.assert_eq(Store.count(lines, "error", "Schema execution failed"), 1)
			helpers.assert_eq(Store.count(lines, "error", "Schema bootstrap failed"), 1)
			assert_new_store_works(writer, db)
		end)
	end)

	helpers.it("does not read the schema again for the store it already admitted", function()
		Store.with({}, function(writer, db)
			with_resource("data/db/schema.sql", nil, function()
				helpers.assert_eq(writer.open_db(db), true)
			end)
			helpers.assert_eq(writer.is_available(), true)
		end)
	end)
end)

helpers.describe("metrics writer: a store left half made", function()
	helpers.it("refuses a store left half made when its schema cannot be completed, then completes it", function()
		unopened(function(writer, db)
			Store.sql(db, "CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);")
			local answers
			local lines = Store.logged(function()
				with_resource("data/db/schema.sql", SHARED .. "/layouts/data/keycodes/metrics_media_keys.json", function()
					answers = { writer.open_db(db) }
				end)
			end)
			helpers.assert_eq(answers, { false, "store_refused" })
			helpers.assert_nil(writer.get_db_path())
			helpers.assert_eq(Store.count(lines, "warn", "holds only part of its schema"), 1)
			assert_new_store_works(writer, db)
		end)
	end)
end)

helpers.describe("metrics writer: what a failed or closed open leaves behind", function()
	helpers.it("bootstraps the next store after a reopen that found the store locked", function()
		unopened(function(writer, db, dir)
			assert(writer.open_db(db))
			local release = lock(db)
			helpers.assert_eq(writer.open_db(db), false)
			release()
			assert_new_store_works(writer, dir .. "/next.sqlite")
		end)
	end)

	local REOPEN = {
		{ "the registry became unknown", "DROP TABLE devices; CREATE TABLE devices(device_id TEXT);" },
		{ "a raw table lost its column under another writer", "DROP TABLE events_shortcut;"
			.. "CREATE TABLE events_shortcut(device_id TEXT, id INTEGER, ts TEXT, date TEXT, app TEXT, key TEXT);", true },
		{ "a media table is missing under another writer", "DROP TABLE ngram_media_keys;", true },
	}
	for _, case in ipairs(REOPEN) do
		helpers.it("bootstraps the next store after a reopen refused because " .. case[1], function()
			unopened(function(writer, db, dir)
				assert(writer.open_db(db))
				Store.sql(db, case[2])
				local holder
				if case[3] then
					holder = Store.hold_lock(db, "IMMEDIATE")
				end
				helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
				if holder then holder:close() end
				helpers.assert_eq(writer.is_available(), false)
				assert_new_store_works(writer, dir .. "/next.sqlite")
			end)
		end)
	end

end)

helpers.describe("metrics writer: what a close and a refused open release", function()
	helpers.it("bootstraps the next store after a close", function()
		unopened(function(writer, db, dir)
			assert(writer.open_db(db))
			writer.close_db()
			assert_new_store_works(writer, dir .. "/next.sqlite")
		end)
	end)

	if rawget(_G, "jit") then
		helpers.it("ends the child of an open refused after the child answered", function()
			unopened(function(writer, db)
				Store.sql(db, "CREATE TABLE theirs(x);")
				local lines = Store.logged(function()
					helpers.assert_eq(writer.open_db(db, { persistent_child = true }), false)
				end)
				helpers.assert_nil(child().pid(), "a refused store is held open")
				helpers.assert_eq(Store.count(lines, "debug", "child ended"), 1)
			end)
		end)

		helpers.it("keeps the child of the open store when another path is refused", function()
			Store.with({ mode = "child" }, function(writer, _, dir)
				local pid = child().pid()
				helpers.assert_eq(writer.open_db(dir .. "/other.sqlite"), false)
				helpers.assert_eq(child().pid(), pid)
			end)
		end)

		helpers.it("falls back to one process per statement without FFI, and says so", function()
			unopened(function(writer, db)
				replaced(child(), "available", function() return function() return false end end, function()
					local lines = Store.logged(function()
						helpers.assert_eq(writer.open_db(db, { persistent_child = true }), true)
					end)
					helpers.assert_eq(Store.count(lines, "info", "one sqlite3 process per statement"), 1)
					helpers.assert_nil(child().pid())
					helpers.assert_eq(writer.set_meta("probe", "1"), true)
				end)
			end)
		end)

		helpers.it("says nothing about FFI when the child was not asked for or can run", function()
			unopened(function(writer, db)
				local lines = Store.logged(function()
					assert(writer.open_db(db))
					writer.close_db()
					assert(writer.open_db(db, { persistent_child = true }))
				end)
				helpers.assert_eq(Store.count(lines, "info", "one sqlite3 process per statement"), 0)
			end)
		end)
	end
end)

--- The private-file owner refusing admission and still owing a cleanup.
local function with_private_debt(body)
	local name = "core.fs.engine.private_sqlite_file"
	local previous = package.loaded[name]
	local state = { settled = true }
	package.loaded[name] = {
		admit = function()
			state.settled = false
			return false, "mode_refused"
		end,
		is_settled = function() return state.settled end,
	}
	local ok, reason = xpcall(function() body(state) end, debug.traceback)
	package.loaded[name] = previous
	if not ok then error(reason, 0) end
end

helpers.describe("metrics writer: a private file it could not secure", function()
	helpers.it("refuses the store, and every later open and close until the cleanup settles", function()
		unopened(function(writer, db)
			with_private_debt(function(state)
				local answers
				local lines = Store.logged(function() answers = { writer.open_db(db) } end)
				helpers.assert_eq(answers, { false, "store_refused" })
				helpers.assert_eq(Store.count(lines, "error", "permissions admission refused: mode_refused"), 1)
				helpers.assert_nil(writer.get_db_path())
				helpers.assert_eq(writer.has_private_file_debt(), true)
				helpers.assert_eq(writer.is_available(), false)
				lines = Store.logged(function()
					helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
					helpers.assert_eq(writer.close_db(), false)
				end)
				helpers.assert_eq(Store.count(lines, "error", "cleanup remains unresolved"), 2)
				state.settled = true
				helpers.assert_eq(writer.has_private_file_debt(), false)
			end)
		end)
	end)
end)

helpers.describe("metrics writer: the flush worker", function()
	local Process = require("core.fs.engine.sqlite_batch_process")
	if not Process.is_available() then return end

	local function flush(writer)
		local operation = assert(writer.start_flush(DEVICE, { raw = { typing = {}, hotstrings = {}, shortcuts = {},
			switches = {} }, upserts = {} }))
		local uv = require("luv")
		while not operation:is_settled() do
			uv.run("nowait")
			operation:pump()
			uv.sleep(1)
		end
	end

	--- Releases until the end is observed, within the store's own operation timeout.
	local function release(writer)
		local uv = require("luv")
		local deadline = uv.hrtime() + Timings.ms("keystats", "sqlite_operation_timeout_ms") * 1000000
		local ended = writer.release_flush_transport()
		while ended == false and uv.hrtime() < deadline do
			uv.run("nowait")
			uv.sleep(1)
			ended = writer.release_flush_transport()
		end
		return ended
	end

	helpers.it("is ended on demand, and the end is only claimed once observed", function()
		Store.with({}, function(writer)
			flush(writer)
			helpers.assert_eq(writer.release_flush_transport(), false, "the worker still holds the store")
			helpers.assert_eq(release(writer), true)
			flush(writer)
			release(writer)
		end)
	end)

	helpers.it("is asked to end when the store is closed", function()
		Store.with({}, function(writer)
			flush(writer)
			local asked = 0
			replaced(Process, "close", function(real)
				return function(...)
					asked = asked + 1
					return real(...)
				end
			end, function() writer.close_db() end)
			helpers.assert_eq(asked, 1)
			release(writer)
		end)
	end)
end)

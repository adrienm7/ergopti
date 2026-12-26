--- tests/unit/metrics/engine/storage/test_sqlite_writer_open.lua

--- ==============================================================================
--- MODULE: Opening And Closing The Metrics Store
--- DESCRIPTION:
--- What an open accepts and refuses, what it leaves on disk when it refuses, and
--- what a closed writer still answers, over real database files.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE

local function bytes(path)
	local file = assert(io.open(path, "rb"))
	local content = file:read("*a")
	file:close()
	return content
end

local function write(path, content)
	local file = assert(io.open(path, "wb"))
	assert(file:write(content) and file:close())
end

local function mode_of(path)
	return require("luv").fs_stat(path).mode % 512
end

--- A writer that opens nothing by itself.
local function unopened(body)
	Store.with({ open = false }, body)
end

local function assert_closed(writer)
	helpers.assert_nil(writer.get_db_path())
	helpers.assert_eq(writer.is_available(), false)
	helpers.assert_eq(writer.media_available(), false)
end

helpers.describe("metrics writer: what an open accepts", function()
	Store.it_each_mode("creates the missing folder and a store only its owner reads", function(mode)
		unopened(function(writer, _, dir)
			local path = dir .. "/it's a folder/metrics.sqlite"
			helpers.assert_eq(writer.open_db(path, { persistent_child = mode == "child" }), true)
			helpers.assert_eq(writer.get_db_path(), path)
			helpers.assert_eq(writer.is_available(), true)
			helpers.assert_eq(writer.media_available(), true)
			helpers.assert_eq(mode_of(path), 384)
			helpers.assert_eq(Store.value(path, "SELECT value FROM meta WHERE key='schema_version';"), "1")
			local child = require("metrics.engine.journal.sqlite_child")
			helpers.assert_eq(child.pid() ~= nil, mode == "child", "a child runs only when the owner asks for it")
			writer.close_db()
			helpers.assert_nil(child.pid())
			assert_closed(writer)
		end)
	end)

	helpers.it("bootstraps an empty file and keeps the rows of a store it reopens", function()
		unopened(function(writer, db)
			write(db, "")
			local lines = Store.logged(function() helpers.assert_eq(writer.open_db(db), true) end)
			helpers.assert_eq(Store.count(lines, "start", "Bootstrapping schema"), 1)
			helpers.assert_eq(writer.set_meta("kept", "yes"), true)
			writer.close_db()
			lines = Store.logged(function() helpers.assert_eq(writer.open_db(db), true) end)
			helpers.assert_eq(Store.count(lines, "start", "Bootstrapping schema"), 0)
			helpers.assert_eq(writer.get_meta("kept"), "yes")
			-- A second open of the same store is the same store.
			helpers.assert_eq(writer.open_db(db), true)
			helpers.assert_eq(writer.get_meta("kept"), "yes")
		end)
	end)

	helpers.it("opens a store named relative to the working folder, dashes and all", function()
		unopened(function(writer)
			local name = "-metrics " .. tostring({}):gsub("%W", "") .. ".sqlite"
			local opened, failure = writer.open_db(name)
			local made = io.open(name, "rb")
			local exists = made ~= nil
			if made then made:close() end
			writer.close_db()
			os.remove(name)
			helpers.assert_eq({ opened, failure, exists }, { true, nil, true })
		end)
	end)
end)

helpers.describe("metrics writer: what an open refuses", function()
	helpers.it("refuses what is not a path, and options that are not a table", function()
		unopened(function(writer, db)
			local lines = Store.logged(function()
				for _, path in ipairs({ "", 4, false }) do
					helpers.assert_eq({ writer.open_db(path) }, { false, "store_refused" })
				end
				helpers.assert_eq({ writer.open_db(nil) }, { false, "store_refused" })
				helpers.assert_eq({ writer.open_db(db, "persistent") }, { false, "store_refused" })
			end)
			helpers.assert_eq(Store.count(lines, "error", "db_path must be a non-empty string"), 4)
			helpers.assert_eq(Store.count(lines, "error", "opts must be a table"), 1)
			assert_closed(writer)
			helpers.assert_nil(io.open(db, "rb"), "a refused open creates no file")
		end)
	end)

	helpers.it("refuses to point an open store elsewhere and keeps writing the first one", function()
		Store.with({}, function(writer, db, dir)
			local other = dir .. "/other.sqlite"
			local lines = Store.logged(function()
				helpers.assert_eq({ writer.open_db(other) }, { false, "store_refused" })
			end)
			helpers.assert_eq(Store.count(lines, "error", "Cannot switch SQLite stores"), 1)
			helpers.assert_eq(writer.get_db_path(), db)
			helpers.assert_eq(writer.set_meta("still", "first"), true)
			helpers.assert_eq(Store.value(db, "SELECT value FROM meta WHERE key='still';"), "first")
			helpers.assert_nil(io.open(other, "rb"))
		end)
	end)

	helpers.it("says so when the sqlite3 program is missing", function()
		unopened(function(writer, db)
			local answers
			local lines = Store.logged(function()
				helpers.with_available_programs({}, function() answers = { writer.open_db(db) } end)
			end)
			helpers.assert_eq(answers, { false, "sqlite_unavailable" })
			helpers.assert_eq(Store.count(lines, "error", "SQLite persistence disabled"), 1)
			helpers.assert_eq(writer.is_available(), false)
			helpers.assert_eq(writer.set_meta("a", "b"), false)
			helpers.assert_nil(io.open(db, "rb"))
		end)
	end)

end)

helpers.describe("metrics writer: a store that is not one it can open", function()
	local DAMAGED = {
		{ "a file that is not a database", string.rep("plain text, never a database\n", 200) },
		{ "a single stray byte", "x" },
		{ "a database cut off in its header", "SQLite format 3\0" .. string.rep("\255", 90) },
	}
	for _, case in ipairs(DAMAGED) do
		Store.it_each_mode("refuses " .. case[1] .. " and leaves its bytes alone", function(mode)
			unopened(function(writer, db)
				write(db, case[2])
				local answers
				local lines = Store.logged(function()
					answers = { writer.open_db(db, { persistent_child = mode == "child" }) }
				end)
				helpers.assert_eq(answers, { false, "store_refused" })
				assert_closed(writer)
				helpers.assert_nil(require("metrics.engine.journal.sqlite_child").pid(), "a refused open keeps no child")
				helpers.assert_eq(bytes(db), case[2])
				helpers.assert_true(Store.count(lines, "error", "") > 0, "the refusal is not logged")
				-- The same writer still opens a sound store afterwards.
				os.remove(db)
				helpers.assert_eq(writer.open_db(db), true)
			end)
		end)
	end

	helpers.it("refuses a folder given as the store", function()
		unopened(function(writer, _, dir)
			helpers.assert_eq({ writer.open_db(dir) }, { false, "store_refused" })
			assert_closed(writer)
		end)
	end)

	helpers.it("refuses another program's database and leaves it as it was", function()
		unopened(function(writer, db)
			Store.sql(db, "CREATE TABLE theirs(x); INSERT INTO theirs VALUES ('kept');")
			local answers
			local lines = Store.logged(function() answers = { writer.open_db(db) } end)
			helpers.assert_eq(answers, { false, "store_refused" })
			helpers.assert_eq(Store.count(lines, "error", "unrecognized legacy device registry schema"), 1)
			helpers.assert_eq(Store.sql(db, "SELECT name FROM sqlite_master; SELECT x FROM theirs;"), "theirs\nkept\n")
		end)
	end)

	Store.it_each_mode("refuses a store another process holds, then opens it once freed", function(mode)
		unopened(function(writer, db, dir)
			assert(writer.open_db(db))
			writer.close_db()
			local marker = dir .. "/locked"
			local holder = assert(io.popen("sqlite3 '" .. db .. "' >/dev/null", "w"))
			assert(holder:write("BEGIN EXCLUSIVE;\n.system touch '" .. marker .. "'\n") and holder:flush())
			local uv = require("luv")
			for _ = 1, 500 do
				if uv.fs_stat(marker) then break end
				uv.sleep(10)
			end
			local options = { persistent_child = mode == "child" }
			local answers
			local lines = Store.logged(function() answers = { writer.open_db(db, options) } end)
			holder:close()
			helpers.assert_eq(answers, { false, "store_refused" })
			assert_closed(writer)
			helpers.assert_true(Store.count(lines, "error", "Cannot inspect the device registry") == 1)
			helpers.assert_eq(writer.open_db(db, options), true)
		end)
	end)
end)

helpers.describe("metrics writer: a closed store", function()
	helpers.it("answers nothing and writes nothing", function()
		Store.with({}, function(writer, db)
			writer.close_db()
			assert_closed(writer)
			helpers.assert_eq(writer.has_private_file_debt(), false)
			helpers.assert_eq(writer.set_meta("late", "1"), false)
			helpers.assert_eq(writer.exec_sql("INSERT INTO meta VALUES('late','1');"), false)
			helpers.assert_eq(writer.ensure_token_encoding(), false)
			helpers.assert_eq(writer.insert_media_events(DEVICE, {}, 200), false)
			helpers.assert_eq(writer.rebuild_media(DEVICE, 200), false)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key='late';"), "0")
		end)
	end)
end)

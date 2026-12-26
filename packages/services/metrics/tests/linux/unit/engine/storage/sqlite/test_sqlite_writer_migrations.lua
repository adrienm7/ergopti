--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_migrations.lua

--- ==============================================================================
--- MODULE: One-Time Rewrites Of The Metrics Store
--- DESCRIPTION:
--- The two rewrites of counts that exist nowhere else: the n-gram key encoding
--- and the awake_ms definition. Over a real database: the backup taken first
--- and what it holds, a rewrite applied once, and every refusal leaving the
--- store exactly as it was.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE
local DAY = "2026-10-15"
local BACKUP = ".pre-ngram-encoding-2.bak."

local function with_writer(body)
	Store.with({ mode = Store.MODES[#Store.MODES] }, body)
end

--- Version 1 keys, one of which each family must rewrite and one it must not.
local function seed(writer)
	assert(writer.upsert_ngrams(DEVICE, DAY, "a", { ["["] = 3, x = 1, ["[BS]"] = 2 }))
	assert(writer.upsert_ngrams(DEVICE, DAY, "a", { ["x["] = 5 }, "ngram_bigrams"))
	assert(writer.upsert_ngrams(DEVICE, DAY, "a", { ["[x"] = 1 }, "ngram_words"))
end

local function tokens(db, table_name)
	return Store.sql(db, "SELECT token, c FROM " .. table_name .. " ORDER BY token;")
end

local function version(db)
	return Store.value(db, "SELECT value FROM meta WHERE key='ngram_token_encoding';")
end

--- The backup folders left beside a store.
local function backups(dir)
	local uv, found = require("luv"), {}
	local scan = assert(uv.fs_scandir(dir))
	while true do
		local name = uv.fs_scandir_next(scan)
		if not name then break end
		if name:find(BACKUP, 1, true) then found[#found + 1] = dir .. "/" .. name end
	end
	return found
end

helpers.describe("metrics writer: the n-gram key encoding", function()
	Store.it_each_mode("rewrites the old keys once, after a private backup of them", function(mode)
		Store.with({ mode = mode }, function(writer, db, dir)
			seed(writer)
			local before = tokens(db, "ngram_chars")
			local lines = Store.logged(function() helpers.assert_eq(writer.ensure_token_encoding(), true) end)
			helpers.assert_eq(tokens(db, "ngram_chars"), "[BS]|2\n[[|3\nx|1\n")
			helpers.assert_eq(tokens(db, "ngram_bigrams"), "x[[|5\n")
			helpers.assert_eq(tokens(db, "ngram_words"), "[x|1\n", "words are not glued tokens")
			helpers.assert_eq(version(db), "2")
			helpers.assert_eq(Store.count(lines, "info", "token encoding 2 (2 statement(s))"), 1)
			local made = backups(dir)
			helpers.assert_eq(#made, 1)
			local snapshot = made[1] .. "/snapshot.sqlite"
			helpers.assert_eq(tokens(snapshot, "ngram_chars"), before, "the backup holds the keys as they were")
			helpers.assert_eq(require("luv").fs_stat(made[1]).mode % 512, 448)
			helpers.assert_eq(require("luv").fs_stat(snapshot).mode % 512, 384)
			-- A second start rewrites nothing, or "[[" would be escaped again.
			helpers.assert_eq(writer.ensure_token_encoding(), true)
			helpers.assert_eq(tokens(db, "ngram_chars"), "[BS]|2\n[[|3\nx|1\n")
			helpers.assert_eq(#backups(dir), 1)
		end)
	end)

	helpers.it("backs up a store whose folder name holds a quote", function()
		Store.with({ open = false }, function(writer, _, dir)
			local path = dir .. "/it's here/metrics.sqlite"
			assert(writer.open_db(path))
			seed(writer)
			helpers.assert_eq(writer.ensure_token_encoding(), true)
			helpers.assert_eq(#backups(dir .. "/it's here"), 1)
		end)
	end)

	helpers.it("records the version on a store with nothing to rewrite, without a backup", function()
		Store.with({ mode = "process" }, function(writer, db, dir)
			assert(writer.upsert_ngrams(DEVICE, DAY, "a", { x = 1 }))
			helpers.assert_eq(writer.ensure_token_encoding(), true)
			helpers.assert_eq(version(db), "2")
			helpers.assert_eq(#backups(dir), 0)
		end)
	end)

	helpers.it("rewrites a store that records version 1", function()
		with_writer(function(writer, db)
			seed(writer)
			assert(writer.set_meta("ngram_token_encoding", "1"))
			helpers.assert_eq(writer.ensure_token_encoding(), true)
			helpers.assert_eq(version(db), "2")
			helpers.assert_eq(tokens(db, "ngram_bigrams"), "x[[|5\n")
		end)
	end)

	for _, unknown in ipairs({ "3", "", "12" }) do
		helpers.it("refuses a store recording the unknown version '" .. unknown .. "'", function()
			with_writer(function(writer, db, dir)
				seed(writer)
				assert(writer.set_meta("ngram_token_encoding", unknown))
				local before = tokens(db, "ngram_chars")
				local lines = Store.logged(function() helpers.assert_eq(writer.ensure_token_encoding(), false) end)
				helpers.assert_eq(Store.count(lines, "error", "migration version is unsupported"), 1)
				helpers.assert_eq(tokens(db, "ngram_chars"), before)
				helpers.assert_eq(version(db), unknown)
				helpers.assert_eq(#backups(dir), 0)
			end)
		end)
	end

end)

helpers.describe("metrics writer: a key rewrite that cannot be completed", function()
	helpers.it("changes nothing when two old keys would become one", function()
		with_writer(function(writer, db)
			seed(writer)
			assert(writer.upsert_ngrams(DEVICE, DAY, "a", { ["[["] = 9 }))
			local before = { tokens(db, "ngram_chars"), tokens(db, "ngram_bigrams") }
			local lines = Store.logged(function() helpers.assert_eq(writer.ensure_token_encoding(), false) end)
			helpers.assert_eq(Store.count(lines, "error", "key migration was refused"), 1)
			helpers.assert_eq({ tokens(db, "ngram_chars"), tokens(db, "ngram_bigrams") }, before)
			helpers.assert_eq(version(db), "")
		end)
	end)

	helpers.it("changes nothing when a family cannot be read", function()
		with_writer(function(writer, db)
			seed(writer)
			Store.sql(db, "DROP TABLE ngram_heptagrams;")
			local before = tokens(db, "ngram_chars")
			local lines = Store.logged(function() helpers.assert_eq(writer.ensure_token_encoding(), false) end)
			helpers.assert_eq(Store.count(lines, "error", "Cannot read the n-gram keys of ngram_heptagrams"), 1)
			helpers.assert_eq(tokens(db, "ngram_chars"), before)
			helpers.assert_eq(version(db), "")
		end)
	end)

	helpers.it("changes nothing when no backup folder can be made", function()
		with_writer(function(writer, db, dir)
			seed(writer)
			local before = tokens(db, "ngram_chars")
			assert(os.execute("chmod 500 '" .. dir .. "'"))
			local lines = Store.logged(function() helpers.assert_eq(writer.ensure_token_encoding(), false) end)
			assert(os.execute("chmod 700 '" .. dir .. "'"))
			helpers.assert_eq(Store.count(lines, "error", "Cannot reserve a private metrics migration backup"), 1)
			helpers.assert_eq(tokens(db, "ngram_chars"), before)
			helpers.assert_eq(version(db), "")
		end)
	end)
end)

--- Runs the body with a luv whose named calls answer through `over`.
local function with_uv(over, body)
	local real = require("luv")
	local proxy = setmetatable({}, { __index = real })
	for name, make in pairs(over) do proxy[name] = make(real[name]) end
	package.loaded.luv = proxy
	local ok, reason = xpcall(body, debug.traceback)
	package.loaded.luv = real
	if not ok then error(reason, 0) end
end

--- lstat answering with one field of the folder or of the snapshot changed.
local function lstat_reporting(target, field, value, from_call)
	local seen = 0
	return { fs_lstat = function(real)
		return function(path)
			local stat = real(path)
			if stat and (target == "file") == (path:find("snapshot.sqlite", 1, true) ~= nil) then
				seen = seen + 1
				if seen >= (from_call or 1) then
					stat[field] = type(value) == "function" and value(stat[field]) or value
				end
			end
			return stat
		end
	end }
end

helpers.describe("metrics writer: the backup the key rewrite trusts", function()
	local function private(mode) return function(old) return old - old % 512 + mode end end
	local function other(old) return old + 1 end
	local REFUSED = {
		{ "the folder is not a folder", lstat_reporting("dir", "type", "link") },
		{ "the folder belongs to somebody else", lstat_reporting("dir", "uid", other) },
		{ "the folder is open to others", lstat_reporting("dir", "mode", private(493)) },
		{ "the folder has no device", lstat_reporting("dir", "dev", -1) },
		{ "the folder's inode is not a number", lstat_reporting("dir", "ino", "7") },
		{ "the folder's inode is beyond exact integers", lstat_reporting("dir", "ino", 2 ^ 53) },
		{ "the folder is replaced before the rewrite", lstat_reporting("dir", "ino", other, 2) },
		{ "the folder moves to another device before the rewrite", lstat_reporting("dir", "dev", other, 2) },
		{ "the folder changes owner before the rewrite", lstat_reporting("dir", "uid", other, 2) },
		{ "the folder is opened to others before the rewrite", lstat_reporting("dir", "mode", private(493), 2) },
		{ "the folder turns into a link before the rewrite", lstat_reporting("dir", "type", "link", 2) },
		{ "the snapshot is not a file", lstat_reporting("file", "type", "link") },
		{ "the snapshot belongs to somebody else", lstat_reporting("file", "uid", other) },
		{ "the snapshot is readable by others", lstat_reporting("file", "mode", private(420)) },
		{ "the snapshot has a second name", lstat_reporting("file", "nlink", 2) },
		{ "the snapshot is empty", lstat_reporting("file", "size", 0) },
		{ "no folder can be made", { fs_mkdtemp = function() return function() return nil end end } },
		{ "the folder made is not the one asked for", { fs_mkdtemp = function(real)
			return function(template) return real(template:gsub("metrics%.sqlite", "elsewhere.sqlite")) end
		end } },
		{ "the user id cannot be read", { getuid = function() return function() error("refused") end end } },
		{ "the user id is not a number", { getuid = function() return function() return "me" end end } },
		{ "there is no way to make a folder", { fs_mkdtemp = function() return false end } },
		{ "there is no way to look at a file", { fs_lstat = function() return false end } },
		{ "there is no way to know the user", { getuid = function() return false end } },
		{ "making the folder raises", { fs_mkdtemp = function() return function() error("refused") end end } },
		{ "the folder cannot be looked at", { fs_lstat = function() return function() error("refused") end end } },
		{ "the folder is gone", { fs_lstat = function() return function() return nil end end } },
		{ "the folder's name is too long", { fs_mkdtemp = function(real)
			return function(template) return real(template .. "X") end
		end } },
		{ "the folder's name starts with a separator", { fs_mkdtemp = function()
			return function(template)
				local dir = template:sub(1, -7) .. "/abcde"
				assert(os.execute("mkdir -m 700 -p '" .. dir .. "'"))
				return dir
			end
		end } },
		{ "the folder has no mode", lstat_reporting("dir", "mode", "rwx") },
		{ "the folder's device is fractional", lstat_reporting("dir", "dev", 1.5) },
		{ "the folder's device is beyond exact integers", lstat_reporting("dir", "dev", 2 ^ 53) },
		{ "the folder's device is not a number", lstat_reporting("dir", "dev", "1") },
		{ "the folder's inode is negative", lstat_reporting("dir", "ino", -1) },
		{ "the folder's inode is fractional", lstat_reporting("dir", "ino", 1.5) },
		{ "the snapshot has no mode", lstat_reporting("file", "mode", "rw") },
		{ "the snapshot has no size", lstat_reporting("file", "size", "big") },
	}
	for _, case in ipairs(REFUSED) do
		helpers.it("changes nothing when " .. case[1], function()
			with_writer(function(writer, db)
				seed(writer)
				local before = tokens(db, "ngram_chars")
				local answer
				with_uv(case[2], function() answer = writer.ensure_token_encoding() end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(tokens(db, "ngram_chars"), before)
				helpers.assert_eq(version(db), "")
			end)
		end)
	end

	-- Zero is a valid device or inode number on some filesystems, and so is an odd one.
	for _, case in ipairs({ { "dev", 0 }, { "ino", 0 }, { "dev", 7 }, { "ino", 7 } }) do
		helpers.it("accepts a folder whose " .. case[1] .. " number is " .. case[2], function()
			with_writer(function(writer)
				seed(writer)
				local answer
				with_uv(lstat_reporting("dir", case[1], case[2]), function() answer = writer.ensure_token_encoding() end)
				helpers.assert_eq(answer, true)
			end)
		end)
	end
end)

helpers.describe("metrics writer: the awake_ms definition", function()
	local function seeded(writer)
		for _, device in ipairs({ DEVICE, "it's another", "mac" }) do
			assert(writer.upsert_system_day(device, { date = DAY, awake_ms = 5000, locked_ms = 7 }))
		end
	end
	local function awake(db)
		return Store.sql(db, "SELECT device_id, awake_ms, locked_ms FROM agg_system_day ORDER BY device_id;")
	end

	Store.it_each_mode("clears this device's sampled uptime once and records from when", function(mode)
		Store.with({ mode = mode }, function(writer, db)
			seeded(writer)
			helpers.assert_eq(writer.ensure_awake_definition("it's another", "2026-10-16"), true)
			helpers.assert_eq(awake(db), "it's another|0|7\n" .. DEVICE .. "|5000|7\nmac|5000|7\n")
			local definition = writer.AWAKE_DEFINITION
			-- Stored for good: another spelling would read as an unknown definition.
			helpers.assert_eq({ definition.key, definition.value, definition.since_key },
				{ "linux_awake_ms_definition", "keep_awake_sessions", "linux_awake_ms_since" })
			helpers.assert_eq(writer.get_meta(definition.key), definition.value)
			helpers.assert_eq(writer.get_meta(definition.since_key), "2026-10-16")
			assert(writer.upsert_system_day("it's another", { date = DAY, awake_ms = 90 }))
			helpers.assert_eq(writer.ensure_awake_definition("it's another", "2026-12-01"), true)
			helpers.assert_eq(writer.get_meta(definition.since_key), "2026-10-16")
			helpers.assert_eq(Store.value(db, "SELECT awake_ms FROM agg_system_day WHERE device_id='it''s another';"), "90")
		end)
	end)

	helpers.it("refuses a definition it does not know and keeps the durations", function()
		with_writer(function(writer, db)
			seeded(writer)
			assert(writer.set_meta(writer.AWAKE_DEFINITION.key, "uptime_v3"))
			local before = awake(db)
			local lines = Store.logged(function()
				helpers.assert_eq(writer.ensure_awake_definition(DEVICE, DAY), false)
			end)
			helpers.assert_eq(Store.count(lines, "error", "unknown awake_ms definition"), 1)
			helpers.assert_eq(awake(db), before)
		end)
	end)

	helpers.it("changes nothing when SQLite refuses the rewrite", function()
		with_writer(function(writer, db)
			seeded(writer)
			Store.sql(db, "CREATE TRIGGER refuse BEFORE INSERT ON meta WHEN NEW.key='"
				.. writer.AWAKE_DEFINITION.since_key .. "' BEGIN SELECT RAISE(ABORT,'constraint failed'); END;")
			local before = awake(db)
			local lines = Store.logged(function()
				helpers.assert_eq(writer.ensure_awake_definition(DEVICE, DAY), false)
			end)
			helpers.assert_eq(Store.count(lines, "error", "awake_ms migration was refused"), 1)
			helpers.assert_eq(awake(db), before)
			helpers.assert_nil(writer.get_meta(writer.AWAKE_DEFINITION.key))
		end)
	end)

	helpers.it("demands the device and the local date", function()
		with_writer(function(writer)
			for _, arguments in ipairs({ { "", DAY }, { 4, DAY }, { nil, DAY }, { DEVICE }, { DEVICE, 20261015 },
				{ DEVICE, "2026-10-5" }, { DEVICE, DAY .. "x" }, { DEVICE, "x" .. DAY } }) do
				local raised = helpers.assert_throws(function()
					writer.ensure_awake_definition(arguments[1], arguments[2])
				end)
				helpers.assert_contains(tostring(raised), "the awake_ms migration needs")
			end
			helpers.assert_nil(writer.get_meta(writer.AWAKE_DEFINITION.key))
		end)
	end)
end)

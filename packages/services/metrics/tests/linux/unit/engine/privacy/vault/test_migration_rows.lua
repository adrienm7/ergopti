--- tests/unit/metrics/engine/privacy/vault/test_migration_rows.lua

--- ==============================================================================
--- MODULE: Stored-Text Migration Row Access Tests (Linux)
--- DESCRIPTION:
--- Seals rows of a real SQLite store through the real native AES and reads the
--- file back with another sqlite3: every row is sealed or left as it was, the
--- counts and the resume point are the stored ones, and a store that cannot be
--- read or written stops the pass.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local Real = require("tests.support.metrics.engine.storage.real_store")
local open_vault = require("tests.support.metrics.mutation.memory_vault")
local Store = require("tests.support.metrics.ledger_store")

local DEVICE = Real.DEVICE
local CURSOR = require("metrics.engine.privacy.text_migration_runner").CURSOR_META_KEY

--- Stores clear typing rows, one of them with a formatted copy.
local function insert(writer, count, device)
	for index = 1, count do
		assert(writer.exec_sql(string.format("INSERT INTO events_typing(device_id, id, ts, date, app, text, events_json, rich_text, "
			.. "is_fullscreen, in_meeting, mouse_clicks, mouse_scrolls, mouse_distance_px) "
			.. "VALUES ('%s', %d, '2026-12-22 10:00:00.000', '2026-12-22', 'editor', 'secret %d', '[%d]', 'rich %d', 0, 0, 0, 0, 0);",
			device or DEVICE, index, index, index, index)))
	end
end

--- A migration over a real store and an open vault.
local function world(body)
	Real.with(nil, function(writer, db)
		local cipher = helpers.fresh_module("metrics.engine.privacy.text_cipher")
		cipher.attach_vault(open_vault())
		Isolated.with("metrics.engine.privacy.text_migration", {
			["metrics.engine.journal.sqlite_writer"] = writer,
			["metrics.engine.privacy.text_cipher"] = cipher,
		}, function(Migration, lines) body(Migration, writer, db, cipher, lines) end)
	end)
end

local function finish(Migration)
	for _ = 1, 40 do
		if not Migration.pump() then return end
	end
	error("the pass never ended")
end

local function values(db, column)
	return Real.sql(db, "SELECT " .. column .. " FROM events_typing ORDER BY device_id, id;")
end

helpers.describe("stored-text migration over the real store", function()
	if not Store.available then return end

	helpers.it("seals even a single row, empties its formatted copy and leaves no clear byte", function()
		world(function(Migration, writer, db, cipher)
			insert(writer, 1)
			helpers.assert_eq(Migration.start(DEVICE), true)
			helpers.assert_eq(Migration.get_progress().total, 1)
			finish(Migration)
			helpers.assert_eq(Migration.get_progress().converted, 1)
			helpers.assert_eq(Migration.get_progress().completed, true)
			local text = Real.value(db, "SELECT text FROM events_typing;")
			helpers.assert_true(text:find("secret", 1, true) == nil, text)
			helpers.assert_eq(cipher.decrypt(text), "secret 1")
			helpers.assert_eq(Real.value(db, "SELECT coalesce(rich_text, 'empty') FROM events_typing;"), "empty")
			helpers.assert_true(writer.get_meta(CURSOR):find("finished", 1, true) ~= nil)
		end)
	end)

	helpers.it("counts and converts this device's rows only, and resumes from the stored point", function()
		world(function(Migration, writer, db)
			insert(writer, 3)
			insert(writer, 1, "linux-other")
			assert(Migration.start(DEVICE))
			helpers.assert_eq(Migration.get_progress().total, 3)
			finish(Migration)
			helpers.assert_eq(Migration.get_progress().converted, 3)
			helpers.assert_true(values(db, "text"):find("secret 1", 1, true) ~= nil, "the other device's row is its own")
			assert(Migration.start(DEVICE))
			finish(Migration)
			helpers.assert_eq(Migration.get_progress().scanned, 0, "a finished pass reads nothing again")
		end)
	end)

	helpers.it("writes nothing for rows already sealed and still goes past them", function()
		world(function(Migration, writer, db)
			insert(writer, 2)
			assert(Migration.start(DEVICE))
			finish(Migration)
			local sealed = values(db, "text")
			assert(writer.set_meta(CURSOR, ""))
			assert(writer.exec_sql("DELETE FROM meta WHERE key='" .. CURSOR .. "';"))
			assert(Migration.start(DEVICE))
			finish(Migration)
			helpers.assert_eq(Migration.get_progress().scanned, 2)
			helpers.assert_eq(Migration.get_progress().completed, true)
			helpers.assert_eq(values(db, "text"), sealed)
		end)
	end)

	helpers.it("rewrites a whole batch or none of it", function()
		world(function(Migration, writer, db)
			insert(writer, 2)
			Real.sql(db, "CREATE TRIGGER refuse BEFORE UPDATE OF text ON events_typing WHEN old.id = 2 "
				.. "BEGIN SELECT RAISE(ABORT, 'no room'); END;")
			assert(Migration.start(DEVICE))
			finish(Migration)
			helpers.assert_eq(Migration.get_progress().completed, false)
			helpers.assert_eq(Migration.get_progress().converted, 0)
			helpers.assert_eq(values(db, "text"), "secret 1\nsecret 2\n")
		end)
	end)

	helpers.it("has nothing to do without an open store", function()
		world(function(Migration, writer, _, _, lines)
			writer.close_db()
			helpers.assert_eq(Migration.start(DEVICE), false)
			helpers.assert_eq(Isolated.count(lines, "warn", "No database open"), 1)
		end)
	end)
end)

helpers.describe("stored-text migration over a store that fails", function()
	--- A store answering scripted rows to the batch query.
	local function scripted(answers, body)
		local writer = {
			is_available = function() return true end,
			query_rows = function(sql)
				if sql:find("COUNT", 1, true) then return answers.count end
				-- Only the typing table holds a line; the others are empty
				if answers.batch and not sql:find("FROM events_typing ", 1, true) then return {} end
				return answers.batch
			end,
			exec_sql = function(sql)
				if answers.no_room then return not sql:find("BEGIN", 1, true) end
				return answers.exec ~= false
			end,
			get_meta = function() return nil end,
			set_meta = function() return true end,
		}
		Isolated.with("metrics.engine.privacy.text_migration", {
			["metrics.engine.journal.sqlite_writer"] = writer,
			["metrics.engine.privacy.text_cipher"] = { vault_state = function() return "unlocked" end,
				encrypt = function() return "not an envelope" end, decrypt = function(v) return v end,
				legacy_available = function() return false end },
		}, function(Migration, lines) body(Migration, lines) end)
	end

	for _, case in ipairs({ { "a refused count", nil }, { "an empty count", {} } }) do
		helpers.it("counts no row for " .. case[1], function()
			scripted({ count = case[2], batch = {} }, function(Migration)
				assert(Migration.start(DEVICE))
				helpers.assert_eq(Migration.get_progress().total, 0)
			end)
		end)
	end

	for label, batch in pairs({ ["a refused read"] = false, ["an unreadable line"] = { "not a row" } }) do
		helpers.it("stops at " .. label .. " instead of calling the table done", function()
			scripted({ count = { "1" }, batch = batch or nil }, function(Migration, lines)
				assert(Migration.start(DEVICE))
				helpers.assert_eq(Migration.pump(), false)
				helpers.assert_eq(Migration.get_progress().completed, false)
				helpers.assert_eq(Isolated.count(lines, "error", "the batch could not be read"), 1)
				helpers.assert_eq(Isolated.count(lines, "error", "[metrics.engine.privacy.text_migration]"), 1)
			end)
		end)
	end

	helpers.it("goes past rows that need no change on a disk that takes no more rewrites", function()
		scripted({ count = { "1" }, batch = { "1||" }, no_room = true }, function(Migration)
			assert(Migration.start(DEVICE))
			finish(Migration)
			helpers.assert_eq(Migration.get_progress().completed, true)
		end)
	end)

	helpers.it("stops when the formatted copy cannot be cleared", function()
		scripted({ count = { "1" }, batch = {}, exec = false }, function(Migration)
			helpers.assert_eq(Migration.start(DEVICE), false)
		end)
	end)
end)

helpers.describe("stored-text migration without its cipher", function()
	helpers.it("is refused at load, with the reason", function()
		local ok, reason = pcall(Isolated.with, "metrics.engine.privacy.text_migration",
			{ ["metrics.engine.privacy.text_cipher"] = "no cipher" }, function() end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(reason:find("the runner needs a logger, a log tag, a cipher and a backend", 1, true) ~= nil, reason)
	end)
end)

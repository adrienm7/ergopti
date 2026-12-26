--- tests/unit/metrics/engine/journal/test_sqlite_writer_maintenance.lua

--- ==============================================================================
--- MODULE: Writer Maintenance Operation Tests
--- DESCRIPTION:
--- What the writer answers, and what it leaves in the database, when the vault
--- migration reads, rewrites and records rows, including refused statements.
---
--- FEATURES & RATIONALE:
--- 1. A scripted database records every statement and refuses the chosen one, so
---    a transaction left open or committed by mistake shows.
--- ==============================================================================

local helpers = require("tests.helpers")

local DEVICE = "00000000-0000-4000-8000-000000000001"

--- A database that records statements and refuses those containing `refuse`.
local function fake_db()
	local db = { sql = {}, rows = {}, closed = 0 }
	function db:exec(sql)
		self.sql[#self.sql + 1] = sql
		if self.refuse and sql:find(self.refuse, 1, true) then return 1 end
		return 0
	end
	function db:nrows(sql)
		local found = {}
		for needle, rows in pairs(self.rows) do
			if sql:find(needle, 1, true) then found = rows end
		end
		local index = 0
		return function() index = index + 1; return found[index] end
	end
	function db:errmsg() return "refused" end
	function db:close() self.closed = self.closed + 1; return 0 end
	return db
end

local function joined(db) return table.concat(db.sql, "\n") end

--- Runs body with an opened writer over the scripted database.
local function with_open_writer(body)
	helpers.with_stub_scope({ "metrics.engine.journal.sqlite_writer", "metrics.engine.privacy.text_cipher",
		"core.logger.engine.logger" }, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		local cipher = { vault = false }
		function cipher.is_enabled() return cipher.vault end
		function cipher.is_sealing() return cipher.vault end
		function cipher.encrypt(_, _, text) return text end
		package.loaded["metrics.engine.privacy.text_cipher"] = cipher
		local db, other, paths = fake_db(), fake_db(), {}
		local writer = helpers.load_with_stubs("metrics.engine.journal.sqlite_writer", {
			fs = { attributes = function(path) if path ~= "/virtual/absent" then return { mode = "file" } end end },
			sqlite3 = { OK = 0, open = function(path)
				paths[#paths + 1] = path
				if #paths == 1 then return db end
				return other
			end },
		})
		writer.init({ paths = { sqlite_path = "/virtual/db.sqlite" },
			device_obj = { device_id = DEVICE, name = "n", os = "darwin", host_signature = "s", created_at = "c" },
			device_id = DEVICE })
		helpers.assert_eq(writer.open_db(), true)
		db.sql = {}
		body(writer, db, other, cipher, paths)
	end)
end





-- ========================================
-- ========================================
-- ======= 1/ Before The Database =========
-- ========================================
-- ========================================

helpers.describe("writer maintenance without a database", function()
	helpers.it("answers that nothing was done", function()
		helpers.with_stub_scope({ "metrics.engine.journal.sqlite_writer" }, function()
			local writer = helpers.load_with_stubs("metrics.engine.journal.sqlite_writer")
			helpers.assert_eq(writer.count_sealed_rows(DEVICE, "events_typing"), 0)
			helpers.assert_nil(writer.fetch_sealed_batch(DEVICE, 0, 10, "events_typing"))
			helpers.assert_eq(writer.apply_sealed_updates(DEVICE, {}, "events_typing"), false)
			helpers.assert_eq(writer.clear_rich_text(DEVICE), false)
			helpers.assert_nil(writer.get_meta("k"))
			helpers.assert_eq(writer.set_meta("k", "v"), false)
			helpers.assert_eq(writer.persist_next_event_id(), false)
			helpers.assert_eq(writer.acquire_backup_source(nil), false)
			helpers.assert_eq(writer.quarantine_db(nil), false)
			helpers.assert_eq(writer.release_backup_source(nil), false)
			helpers.assert_eq(writer.close_db(), true)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Meta And Counter ========
-- ====================================
-- ====================================

helpers.describe("writer meta and event counter", function()
	helpers.it("persists the counter and reports a refusal", function()
		with_open_writer(function(writer, db)
			writer.set_next_event_id(91)
			helpers.assert_eq(writer.persist_next_event_id(), true)
			helpers.assert_eq(db.sql[1], "UPDATE meta SET value='91' WHERE key='next_event_id';")
			db.refuse = "next_event_id"
			helpers.assert_eq(writer.persist_next_event_id(), false)
		end)
	end)

	helpers.it("reads and writes one key, refusing an unnamed one", function()
		with_open_writer(function(writer, db)
			db.rows["'cursor'"] = { { value = "12" } }
			helpers.assert_eq(writer.get_meta("cursor"), "12")
			helpers.assert_nil(writer.get_meta("other"))
			for _, key in ipairs({ "", 4 }) do
				helpers.assert_nil(writer.get_meta(key))
				helpers.assert_eq(writer.set_meta(key, "v"), false)
			end
			helpers.assert_eq(#db.sql, 0)
			helpers.assert_eq(writer.set_meta("cursor", 13), true)
			helpers.assert_true(db.sql[1]:find("'13'", 1, true) ~= nil, db.sql[1])
			db.refuse = "cursor"
			helpers.assert_eq(writer.set_meta("cursor", "14"), false)
		end)
	end)

	helpers.it("closes once and can then be reopened", function()
		with_open_writer(function(writer, db)
			helpers.assert_eq(writer.acquire_backup_source(db), true)
			helpers.assert_eq(writer.acquire_backup_source(db), false, "one lease at a time")
			helpers.assert_eq(writer.close_db(), false, "a leased database stays open")
			helpers.assert_eq(db.closed, 0)
			helpers.assert_eq(writer.release_backup_source({}), false)
			helpers.assert_eq(writer.release_backup_source(db), true)
			helpers.assert_eq(db.closed, 0, "releasing a healthy lease does not close")
			helpers.assert_eq(writer.close_db(), true)
			helpers.assert_eq(db.closed, 1)
			helpers.assert_nil(writer.get_db())
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Row Migration =========
-- ==================================
-- ==================================

local UPDATES = { { id = 3, assignments = { { name = "text", value = "v" } } } }

helpers.describe("writer row migration", function()
	helpers.it("counts and reads the rows, turning empty columns into empty text", function()
		with_open_writer(function(writer, db)
			db.rows["COUNT(*)"] = { { row_count = 5 } }
			db.rows["ORDER BY id"] = { { id = "3", text = "t" }, { id = "4", events_json = "e" } }
			helpers.assert_eq(writer.count_sealed_rows(DEVICE, "events_typing"), 5)
			helpers.assert_eq(writer.fetch_sealed_batch(DEVICE, 0, 10, "events_typing"), {
				{ id = 3, values = { text = "t", events_json = "" } },
				{ id = 4, values = { text = "", events_json = "e" } },
			})
		end)
	end)

	helpers.it("refuses a whole batch holding an id that cannot be held exactly", function()
		with_open_writer(function(writer, db)
			db.rows["ORDER BY id"] = { { id = "3" }, { id = "nope" }, { id = "5" } }
			helpers.assert_nil(writer.fetch_sealed_batch(DEVICE, 0, 10, "events_typing"))
		end)
	end)

	helpers.it("rewrites a batch inside one committed transaction", function()
		with_open_writer(function(writer, db)
			helpers.assert_eq(writer.apply_sealed_updates(DEVICE, UPDATES, "events_typing"), true)
			helpers.assert_eq({ db.sql[1], db.sql[2], db.sql[4], #db.sql },
				{ "PRAGMA secure_delete = ON;", "BEGIN TRANSACTION;", "COMMIT;", 4 })
			helpers.assert_true(db.sql[3]:find("text = 'v'", 1, true) ~= nil, db.sql[3])
		end)
	end)

	helpers.it("runs nothing for an empty batch or a column it must not touch", function()
		with_open_writer(function(writer, db)
			helpers.assert_eq(writer.apply_sealed_updates(DEVICE, {}, "events_typing"), true)
			helpers.assert_eq(writer.apply_sealed_updates(DEVICE, nil, "events_typing"), true)
			helpers.assert_eq(writer.apply_sealed_updates(DEVICE,
				{ { id = 3, assignments = { { name = "app", value = "v" } } } }, "events_typing"), false)
			helpers.assert_eq(#db.sql, 0)
		end)
	end)

	helpers.it("answers false and rolls back when a step is refused", function()
		for _, step in ipairs({ { "BEGIN", false }, { "UPDATE events_typing", true }, { "COMMIT", true } }) do
			with_open_writer(function(writer, db)
				db.refuse = step[1]
				helpers.assert_eq(writer.apply_sealed_updates(DEVICE, UPDATES, "events_typing"), false, step[1])
				helpers.assert_eq(db.sql[#db.sql] == "ROLLBACK;", step[2], step[1])
				helpers.assert_eq(joined(db):find("COMMIT", 1, true) ~= nil, step[1] == "COMMIT", step[1])
			end)
		end
	end)

	helpers.it("still rewrites when the cache cannot overwrite replaced text", function()
		with_open_writer(function(writer, db)
			db.refuse = "secure_delete"
			helpers.assert_eq(writer.apply_sealed_updates(DEVICE, UPDATES, "events_typing"), true)
		end)
	end)

	helpers.it("empties the formatted text and reports a refusal", function()
		with_open_writer(function(writer, db)
			helpers.assert_eq(writer.clear_rich_text(DEVICE), true)
			helpers.assert_true(db.sql[1]:find("SET rich_text = NULL", 1, true) ~= nil, db.sql[1])
			db.refuse = "rich_text"
			helpers.assert_eq(writer.clear_rich_text(DEVICE), false)
		end)
	end)
end)





-- =============================================
-- =============================================
-- ======= 4/ Stored Event Field Changes =======
-- =============================================
-- =============================================

--- Upper-cases "a", leaves "keep", refuses "bad".
local function convert(text)
	if text == "bad" then return nil, "unreadable" end
	if text == "keep" then return nil end
	return text:upper()
end

local function event_rows(db, ...)
	local rows = {}
	for position, text in ipairs({ ... }) do rows[position] = { position = position, metadata_json = text } end
	db.rows["FROM events_system"] = rows
end

helpers.describe("writer event field changes", function()
	helpers.it("rewrites only the rows that change and writes the record with them", function()
		with_open_writer(function(writer, db)
			event_rows(db, "keep", "it's")
			local target = { record = { key = "done", value = "1" } }
			helpers.assert_eq(writer.replace_event_metadata("wifi_change", convert, target), 1)
			helpers.assert_eq(db.sql[2], "BEGIN IMMEDIATE;")
			helpers.assert_eq(db.sql[3], "UPDATE events_system SET metadata_json='IT''S' WHERE rowid=2;")
			helpers.assert_true(db.sql[4]:find("'done'", 1, true) ~= nil, db.sql[4])
			helpers.assert_eq({ db.sql[5], #db.sql, db.closed }, { "COMMIT;", 5, 0 })
		end)
	end)

	helpers.it("changes nothing when one row is refused or a statement fails", function()
		for _, refuse in ipairs({ false, "secure_delete", "UPDATE", "'done'", "COMMIT" }) do
			with_open_writer(function(writer, db)
				event_rows(db, "a", refuse and "b" or "bad")
				db.refuse = refuse or nil
				local target = { record = { key = "done", value = "1" } }
				helpers.assert_nil(writer.replace_event_metadata("wifi_change", convert, target))
				helpers.assert_eq(db.sql[#db.sql] == "ROLLBACK;", refuse ~= "secure_delete", tostring(refuse))
			end)
		end
	end)

	helpers.it("works on another database file and closes it", function()
		with_open_writer(function(writer, db, other, _, paths)
			event_rows(other, "a")
			helpers.assert_eq(writer.replace_event_metadata("wake", convert, { path = "/virtual/copy" }), 1)
			helpers.assert_eq({ paths[2], other.closed, #db.sql }, { "/virtual/copy", 1, 0 })
			helpers.assert_eq(writer.replace_event_metadata("wake", convert, { path = "/virtual/absent" }), 0)
			helpers.assert_eq(#paths, 2, "an absent file is not created")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 5/ Sealed Mark =========
-- ================================
-- ================================

helpers.describe("writer mark of a sealed ledger", function()
	local function typing()
		return { type = "typing", timestamp = "2026-03-04 10:00:00", text = "t" }
	end

	helpers.it("takes the mark away before a row goes in clear", function()
		with_open_writer(function(writer, db)
			db.rows["ledger_vault_id"] = { { value = "vault-1" } }
			helpers.assert_eq(#writer.build_inserts(typing()), 1)
			helpers.assert_eq(#db.sql, 1)
			helpers.assert_true(db.sql[1]:find("ledger_vault_id", 1, true) ~= nil, db.sql[1])
		end)
	end)

	helpers.it("keeps the mark under an open vault and writes nothing when there is none", function()
		with_open_writer(function(writer, db, _, cipher)
			writer.build_inserts(typing())
			db.rows["ledger_vault_id"] = { { value = "" } }
			writer.build_inserts(typing())
			db.rows["ledger_vault_id"], cipher.vault = { { value = "vault-1" } }, true
			writer.build_inserts(typing())
			helpers.assert_eq(#db.sql, 0)
		end)
	end)

	helpers.it("refuses the clear row when the mark cannot be removed", function()
		with_open_writer(function(writer, db)
			db.rows["ledger_vault_id"] = { { value = "vault-1" } }
			db.refuse = "ledger_vault_id"
			for _, entry in ipairs({ typing(), { type = "hotstring", timestamp = "2026-03-04 10:00:00" } }) do
				helpers.assert_eq(pcall(writer.build_inserts, entry), false, entry.type)
			end
		end)
	end)
end)

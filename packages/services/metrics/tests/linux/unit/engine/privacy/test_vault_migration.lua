--- tests/unit/metrics/engine/privacy/test_vault_migration.lua

--- ==============================================================================
--- MODULE: Metrics Vault Migration Tests (Linux)
--- DESCRIPTION:
--- Runs the keystats over a real SQLite store, the real native AES and the real
--- ledger exporter in a temporary folder. Rows stored in clear before a vault
--- existed are sealed in the store and in data.sql, no byte of them stays in
--- either file, and a daemon stopped between the two finishes at its next start.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_folder = require("tests.support.metrics.vault_folder")

local SECRET = "phrase tapée avant le coffre"
local function read(path)
	local handle = assert(io.open(path, "rb"), path)
	local text = handle:read("*a")
	handle:close()
	return text
end

local function insert(writer, device, count)
	local events = {}
	for index = 1, count do
		events[index] = { text = SECRET .. " " .. index, events_json = '[["' .. SECRET .. '"]]', app = "editor" }
	end
	assert(writer.insert_typing_events(device, events), "the clear rows are stored")
end

--- Stores one row of every other family that holds text.
local function insert_history(writer, device)
	assert(writer.insert_hotstring_events(device, { { app = "editor", kind = "fired", trigger = SECRET, replacement = SECRET,
		h_type = "static", net_saved_chars = 3 } }))
	assert(writer.insert_llm_events(device, { { app = "editor", kind = "accepted", context = SECRET, prediction = SECRET,
		predictions = { SECRET }, deleted_text = SECRET, deletes = 2 } }))
	assert(writer.exec_sql("INSERT INTO events_roi(device_id, id, ts, date, kind, app, meta_json) VALUES ('" .. device
		.. "', 900, '2026-12-22 10:00:00.000', '2026-12-22', 'new_trigger_candidate', 'editor', '{\"word\":\"" .. SECRET .. "\"}');"))
end

local function settle(keystats)
	for _ = 1, 40 do
		keystats.pump_migration()
		keystats.pump_ledger()
		-- The ledger's flushes answer from the event loop
		require("luv").run("once")
	end
end

--- Turns statistics on, without the user's configuration file.
local function enabled(keystats)
	require("metrics.engine.transfer.host").attach({ vault_opened = keystats.vault_opened,
		is_vault_sealed = keystats.is_vault_sealed, is_enabled = function() return true end })
end

--- Counts the notifications shown from now on.
local function count_reminders()
	local shown = { count = 0 }
	require("platform.system.notifier").send = function() shown.count = shown.count + 1 return true end
	return shown
end

helpers.describe("metrics vault migration (Linux)", function()
	helpers.it("(vault-migration) seals the stored rows and the ledger, and leaves no clear byte behind", function()
		with_folder(function(start, folder, create)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			insert(writer, device, 5)
			insert_history(writer, device)
			settle(keystats)
			local ledger = folder .. "/metrics/by_device/" .. device .. "/data.sql"
			helpers.assert_true(read(ledger):find(SECRET, 1, true) ~= nil, "the ledger held them in clear")
			helpers.assert_eq(keystats.is_vault_sealed(), false, "no vault")
			create(vault)
			helpers.assert_true(keystats.migrate_stored_text())
			helpers.assert_eq(keystats.is_vault_sealed(), false, "the stored rows still wait")
			settle(keystats)
			helpers.assert_eq(keystats.is_vault_sealed(), true, "a transfer or a copy may leave now (vault-sealed-answer)")
			helpers.assert_nil(read(ledger):find(SECRET, 1, true), "the ledger is regenerated from sealed rows")
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true),
				"the store keeps no replaced text in its free space")
			local rows = writer.query_rows("SELECT text FROM events_typing ORDER BY id;")
			helpers.assert_eq(#rows, 5, "no row is lost")
			for index, row in ipairs(rows) do
				helpers.assert_eq(require("metrics.engine.privacy.text_cipher").decrypt(row), SECRET .. " " .. index)
			end
			local decrypt = require("metrics.engine.privacy.text_cipher").decrypt
			helpers.assert_eq(decrypt(writer.query_rows("SELECT trigger FROM events_hotstring;")[1]), SECRET)
			helpers.assert_eq(decrypt(writer.query_rows("SELECT context FROM events_llm;")[1]), SECRET)
			helpers.assert_eq(decrypt(writer.query_rows("SELECT meta_json FROM events_roi;")[1]), '{"word":"' .. SECRET .. '"}')
			helpers.assert_eq(writer.query_rows("SELECT h.net_saved_chars, l.deletes FROM events_hotstring AS h, events_llm AS l;")[1], "3|2",
				"the numbers stay in clear")
			-- What is written from now on is sealed as it comes
			assert(writer.insert_hotstring_events(device, { { app = "editor", kind = "fired", trigger = SECRET, replacement = "x" } }))
			assert(writer.insert_llm_events(device, { { app = "editor", kind = "suggested", prediction = SECRET } }))
			settle(keystats)
			helpers.assert_nil(read(ledger):find(SECRET, 1, true))
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true))
		end)
	end)

	helpers.it("(vault-migration) finishes the ledger after a stop between the rows and the file", function()
		with_folder(function(start, folder, create)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			insert(writer, device, 3)
			settle(keystats)
			local ledger = folder .. "/metrics/by_device/" .. device .. "/data.sql"
			create(vault)
			assert(keystats.migrate_stored_text())
			for _ = 1, 20 do keystats.pump_migration() end
			helpers.assert_true(read(ledger):find(SECRET, 1, true) ~= nil, "the daemon stops before the regeneration")
			settle((start()))
			helpers.assert_nil(read(ledger):find(SECRET, 1, true))
			-- Settled for this vault: a later start rewrites nothing
			local before = require("luv").fs_stat(ledger).ino
			settle((start()))
			helpers.assert_eq(require("luv").fs_stat(ledger).ino, before)
		end)
	end)
end)

helpers.describe("metrics vault migration across starts (Linux)", function()
	helpers.it("(vault-migration) starts at the next start when the daemon stopped right after the vault opened", function()
		with_folder(function(start, folder, create)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			insert(writer, device, 2)
			create(vault)
			settle((start()))
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true))
		end)
	end)

	helpers.it("(vault-migration) stops at a batch with a row it cannot rewrite, and takes it up at the next start", function()
		with_folder(function(start, folder, create)
			local keystats, writer, vault = start()
			insert(writer, keystats.ledger_status().device_id, 2)
			create(vault)
			local Plan = require("metrics.engine.privacy.text_migration_core")
			local update_statements = Plan.update_statements
			Plan.update_statements = function() return nil, 1 end
			local ran, failure = pcall(function()
				assert(keystats.migrate_stored_text())
				keystats.pump_migration()
			end)
			Plan.update_statements = update_statements
			helpers.assert_true(ran, tostring(failure))
			helpers.assert_eq(writer.query_rows("SELECT text FROM events_typing ORDER BY id;"),
				{ SECRET .. " 1", SECRET .. " 2" }, "no row is changed")
			settle((start()))
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true))
		end)
	end)

	helpers.it("(vault-migration) goes on in the table where the daemon stopped", function()
		with_folder(function(start, folder, create)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			insert(writer, device, 2)
			insert_history(writer, device)
			create(vault)
			assert(keystats.migrate_stored_text())
			keystats.pump_migration()
			keystats.pump_migration()
			local cursor = writer.get_meta(require("metrics.engine.privacy.text_migration_runner").CURSOR_META_KEY)
			helpers.assert_true(cursor:find("^vault:events_%l+:%d+$") ~= nil, cursor)
			settle((start()))
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true))
		end)
	end)
end)

helpers.describe("always-on metrics vault (Linux)", function()
	helpers.it("(vault-always) creates the vault for whoever has statistics on, seals what was stored and reminds once", function()
		with_folder(function(start, folder)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			insert(writer, device, 3)
			local reminders = count_reminders()
			settle(keystats)
			helpers.assert_eq(vault.keyring().state(), "absent", "statistics are off: no vault")
			enabled(keystats)
			settle(keystats)
			helpers.assert_eq(vault.keyring().state(), "unlocked")
			helpers.assert_eq(keystats.is_vault_sealed(), true)
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true))
			helpers.assert_nil(read(folder .. "/metrics/by_device/" .. device .. "/data.sql"):find(SECRET, 1, true))
			helpers.assert_eq(#writer.query_rows("SELECT id FROM events_typing;"), 3)
			helpers.assert_eq(reminders.count, 1, "the code is still to be noted")
			local Host = require("metrics.engine.transfer.host")
			helpers.assert_eq(require("tests.lua.metrics.open_vault").notices(Host), { "code" })
			helpers.assert_true(Host.service().keeper.note())
			helpers.assert_eq(require("tests.lua.metrics.open_vault").notices(Host), {})
		end)
	end)

	helpers.it("(vault-always) records in clear without a key store, and seals everything once it answers", function()
		with_folder(function(start, folder, _, store)
			store().lock = "locked"
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			enabled(keystats)
			insert(writer, device, 2)
			settle(keystats)
			helpers.assert_eq(vault.keyring().state(), "absent")
			helpers.assert_eq(#writer.query_rows("SELECT id FROM events_typing;"), 2, "nothing is lost")
			local rows = require("tests.lua.metrics.open_vault").notices(require("metrics.engine.transfer.host"))
			helpers.assert_eq(rows, { "clear" }, "the menu says so")
			store().lock = "unlocked"
			keystats = start()
			enabled(keystats)
			settle(keystats)
			helpers.assert_eq(keystats.is_vault_sealed(), true)
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true))
		end)
	end)

	helpers.it("(vault-always) seals again what was stored in clear while the key store was locked", function()
		with_folder(function(start, folder, create, store)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			create(vault)
			keystats.vault_opened()
			insert(writer, device, 2)
			settle(keystats)
			helpers.assert_eq(keystats.is_vault_sealed(), true)
			store().lock = "locked"
			keystats, writer = start()
			enabled(keystats)
			insert(writer, device, 2)
			require("metrics.engine.privacy.vault_pass").recording_in_clear()
			settle(keystats)
			local ledger = folder .. "/metrics/by_device/" .. device .. "/data.sql"
			helpers.assert_true(read(ledger):find(SECRET, 1, true) ~= nil)
			store().lock = "unlocked"
			settle((start()))
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true))
			helpers.assert_nil(read(ledger):find(SECRET, 1, true), "the ledger is written again too")
		end)
	end)
end)

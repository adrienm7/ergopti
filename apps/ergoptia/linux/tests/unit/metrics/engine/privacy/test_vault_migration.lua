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
local Shell = require("core.process.adapters.shell_runner")

local SECRET = "phrase tapée avant le coffre"
local MODULES = {
	"metrics.engine.keystats", "metrics.engine.journal.device_ledger", "metrics.engine.journal.sqlite_writer", "metrics.engine.privacy.vault", "metrics.engine.privacy.vault_pass",
	"metrics.engine.privacy.text_cipher", "metrics.engine.privacy.text_migration", "metrics.engine.privacy.roi_policy",
}

local function read(path)
	local handle = assert(io.open(path, "rb"), path)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- A scripted Secret Service shared by every start of one test.
local function fake_store()
	local items = {}
	return {
		store = function(id, token) items["ref:" .. id] = token return "ref:" .. id end,
		lookup_many = function(references)
			local tokens = {}
			for _, reference in ipairs(references) do tokens[reference] = items[reference] end
			return tokens, {}
		end,
	}
end

--- Runs `body` with a function that starts a fresh daemon over one folder.
local function with_folder(body)
	local folder = os.tmpname()
	os.remove(folder)
	assert(Shell.run("mkdir -p -- " .. Shell.quote(folder .. "/state")))
	local store = fake_store()
	local restore = helpers.keep_loaded(MODULES)
	local function start()
		for _, name in ipairs(MODULES) do package.loaded[name] = nil end
		require("metrics.engine.privacy.vault")._set_store_for_test(store, folder .. "/state")
		local keystats = require("metrics.engine.keystats")
		keystats.init({ sqlite_path = folder .. "/metrics.sqlite", log_dir = folder .. "/logs", metrics_dir = folder .. "/metrics" })
		helpers.assert_eq(keystats.ledger_status().available, true, tostring(keystats.ledger_status().refusal))
		return keystats, require("metrics.engine.journal.sqlite_writer"), require("metrics.engine.privacy.vault")
	end
	local ok, failure = pcall(body, start, folder)
	restore()
	Shell.run("rm -rf -- " .. Shell.quote(folder))
	if not ok then error(failure, 0) end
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
	end
end

helpers.describe("metrics vault migration (Linux)", function()
	helpers.it("(vault-migration) seals the stored rows and the ledger, and leaves no clear byte behind", function()
		with_folder(function(start, folder)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			insert(writer, device, 5)
			insert_history(writer, device)
			settle(keystats)
			local ledger = folder .. "/metrics/by_device/" .. device .. "/data.sql"
			helpers.assert_true(read(ledger):find(SECRET, 1, true) ~= nil, "the ledger held them in clear")
			helpers.assert_eq(keystats.is_vault_sealed(), false, "no vault")
			assert(vault.keyring().create())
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
		with_folder(function(start, folder)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			insert(writer, device, 3)
			settle(keystats)
			local ledger = folder .. "/metrics/by_device/" .. device .. "/data.sql"
			assert(vault.keyring().create())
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
		with_folder(function(start, folder)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			insert(writer, device, 2)
			assert(vault.keyring().create())
			settle((start()))
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true))
		end)
	end)

	helpers.it("(vault-migration) goes on in the table where the daemon stopped", function()
		with_folder(function(start, folder)
			local keystats, writer, vault = start()
			local device = keystats.ledger_status().device_id
			insert(writer, device, 2)
			insert_history(writer, device)
			assert(vault.keyring().create())
			assert(keystats.migrate_stored_text())
			keystats.pump_migration()
			keystats.pump_migration()
			local cursor = writer.get_meta(require("metrics.engine.privacy.text_migration_runner").CURSOR_META_KEY)
			helpers.assert_true(cursor:find("^vault:events_%l+:%d+$") ~= nil, cursor)
			settle((start()))
			helpers.assert_nil(read(folder .. "/metrics.sqlite"):find(SECRET, 1, true))
		end)
	end)

	helpers.it("(vault-migration) collects word candidates again once a vault seals them", function()
		with_folder(function(start)
			local _, _, vault = start()
			local Policy = require("metrics.engine.privacy.roi_policy")
			helpers.assert_eq(Policy.text_enabled(true), false, "the version 1 option does not seal them")
			assert(vault.keyring().create())
			helpers.assert_eq(Policy.text_enabled(true), true)
			helpers.assert_eq(Policy.text_enabled(false), true)
		end)
	end)

	helpers.it("keeps encryption on while a vault exists, whatever the toggle asks", function()
		with_folder(function(start)
			local keystats, _, vault = start()
			assert(vault.keyring().create())
			helpers.assert_true(keystats.set_encrypt_enabled(false), "the posture in force is reported")
			helpers.assert_eq(keystats.get_privacy_state().encrypt, true)
			helpers.assert_eq(keystats.get_privacy_state().vault, "unlocked")
			helpers.assert_true(require("metrics.engine.privacy.text_cipher").is_enabled())
		end)
	end)
end)

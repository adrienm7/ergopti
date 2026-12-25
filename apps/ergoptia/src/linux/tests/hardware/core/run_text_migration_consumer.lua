--- tests/hardware/core/run_text_migration_consumer.lua
--- ==============================================================================
--- MODULE: Native Typed-Text Migration Contract
--- DESCRIPTION:
--- Exercises the real collector, SQLite backend, vault and AES provider. An open
--- vault seals what is written from then on; the acceptance of the pass over the
--- stored rows is a separate receipt. A scripted key store and an owned machine
--- identity keep the proof independent of the host's.
--- ==============================================================================

--- Returns a typing time on the driver's own clock (ergopti_hotstrings passes
--- Monotonic.now_ms()). A fixed 1000 ms made the session tracker's verdict
--- depend on the host's uptime; one origin keeps the scripted gaps exact.
--- @param offset_ms number Scripted time of the keystroke.
--- @return number typed_ms
local typing_origin_ms
local function typed_at(offset_ms)
	typing_origin_ms = typing_origin_ms or math.floor(require("core.logger.engine.monotonic").now_ms()) - 10000
	return typing_origin_ms + offset_ms
end

local root = assert(arg[1])
package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. root .. "/../_shared/?.lua;" .. root .. "/../_shared/?/init.lua;" .. package.path
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()
local Fixture = require("tests.support.metrics.native_fixture")
local Preferences = require("tests.support.metrics.preferences_fixture")
local VaultCodec = require("metrics.engine.privacy.vault_codec")
local uv = require("luv")
local cipher = require("metrics.engine.privacy.text_cipher")
local directory = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-migration-consumer-XXXXXX"))
local path, machine_id = directory .. "/metrics.sqlite", directory .. "/machine-id"
local machine = assert(io.open(machine_id, "wb"))
assert(machine:write("0123456789abcdef0123456789abcdef\n"))
assert(machine:close())
cipher._set_machine_id_path(machine_id)
local Logger = require("core.logger.engine.shim")
local original_error, failures = Logger.error, 0
local original_success, completions = Logger.success, 0
Logger.success = function(tag, ...)
	if tag == "metrics.engine.privacy.text_migration" then completions = completions + 1 end
	return original_success(tag, ...)
end
Logger.error = function(tag, ...)
	if tag == "metrics.engine.privacy.text_migration" then failures = failures + 1 end
	return original_error(tag, ...)
end
local ok, failure = xpcall(function()
	Preferences.with(function(preferences)
		Fixture.with(function(k)
			local vault, item = require("metrics.engine.privacy.vault"), nil
			assert(uv.fs_mkdir(directory .. "/state", 448) and uv.fs_mkdir(directory .. "/metrics", 448))
			vault._reset_for_test()
			vault._set_store_for_test({
				probe_lock_async = function(_, on_answer) on_answer("unlocked") end,
				store_async = function(_, token, _, on_answer) item = token on_answer("device") end,
				lookup_many = function() return { device = item }, {} end,
			}, directory .. "/state")
			k.init({ sqlite_path = path, metrics_dir = directory .. "/metrics" })
			require("tests.support.metrics.consent_fixture").enable(k)
			local writer = require("metrics.engine.journal.sqlite_writer")
			assert(require("core.network.engine.openssl_cipher").available, "This public-consumer proof requires native AES")
			local device = assert(writer.query_rows("SELECT device_id FROM devices LIMIT 1;"))[1]
			assert(writer.insert_typing_events(device, { { app = "owned-app", text = "historical-original" } }))
			local key = require("metrics.engine.privacy.text_migration_runner").CURSOR_META_KEY
			assert(writer.exec_sql("CREATE TRIGGER owned_cursor_refusal BEFORE INSERT ON meta WHEN NEW.key='" .. key .. "' BEGIN SELECT RAISE(FAIL,'owned refusal'); END;"))
			vault.provision(function(ready, reason) assert(ready, reason) end)
			assert(vault.keyring().create())
			assert(not k.migrate_stored_text(), "a refused resume point starts no pass")
			print("durable_intent=" .. tostring(writer.get_meta(key)))
			print("migration_errors=" .. failures)
			assert(completions == 0, "refusing historical work must never announce its success")
			assert(not k.get_migration_progress().running and writer.get_meta(key) == nil and failures == 1)
			k.on_keydown("b", typed_at(1000), "owned-app")
			Fixture.flush(k)
			local rows = assert(writer.query_rows("SELECT text FROM events_typing ORDER BY id;"))
			assert(#rows == 2)
			print("historical_row_encrypted=" .. tostring(VaultCodec.is_envelope(rows[1])))
			print("future_row_encrypted=" .. tostring(VaultCodec.is_envelope(rows[2])))
			assert(not VaultCodec.is_envelope(rows[1]) and VaultCodec.is_envelope(rows[2]))
			assert(writer.exec_sql("DROP TRIGGER owned_cursor_refusal;"))
			assert(k.migrate_stored_text())
			require("platform.system.notifier").send = function() return true end
			for _ = 1, #rows + 8 do if not k.get_migration_progress().running then break end; k.pump_migration() end
			assert(not k.get_migration_progress().running)
			rows = assert(writer.query_rows("SELECT text FROM events_typing ORDER BY id;"))
			assert(VaultCodec.is_envelope(rows[1]) and cipher.decrypt(rows[1]) == "historical-original")
			assert(completions == 1)
			print("manual_migration_retry_completed=true")
		end)
	end)
end, debug.traceback)
Logger.error = original_error
Logger.success = original_success
local cleaned, cleanup_error = pcall(function()
	cipher._set_machine_id_path(nil)
	local function remove(folder)
		for name, kind in uv.fs_scandir_next, assert(uv.fs_scandir(folder)) do
			if kind == "directory" then remove(folder .. "/" .. name) else assert(uv.fs_unlink(folder .. "/" .. name)) end
		end
		assert(uv.fs_rmdir(folder))
	end
	remove(directory)
end)
assert(ok, failure)
assert(cleaned, cleanup_error)

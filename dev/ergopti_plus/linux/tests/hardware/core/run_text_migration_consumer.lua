--- tests/hardware/core/run_text_migration_consumer.lua
--- ==============================================================================
--- MODULE: Native Typed-Text Migration Settings Contract
--- DESCRIPTION:
--- Exercises the real collector, SQLite backend and AES provider. The setting
--- acknowledges future-write posture; migration acceptance is a separate receipt.
--- An owned machine identity keeps the proof independent of the host's ID.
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
local TextCrypto = require("metrics.engine.privacy.text_crypto")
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
			k.init({ sqlite_path = path })
			require("tests.support.metrics.consent_fixture").enable(k)
			local writer = require("metrics.engine.journal.sqlite_writer")
			assert(require("core.network.engine.openssl_cipher").available, "This public-consumer proof requires native AES")
			assert(cipher.is_available(), "The owned machine identity must derive a real encryption key")
			local device = assert(writer.query_rows("SELECT device_id FROM devices LIMIT 1;"))[1]
			assert(writer.insert_typing_events(device, { { app = "owned-app", text = "historical-original" } }))
			local key = require("metrics.engine.privacy.text_migration_runner").CURSOR_META_KEY
			assert(writer.exec_sql("CREATE TRIGGER owned_cursor_refusal BEFORE INSERT ON meta WHEN NEW.key='" .. key .. "' BEGIN SELECT RAISE(FAIL,'owned refusal'); END;"))
			local posture = k.set_encrypt_enabled(true)
			print("posture_return=" .. tostring(posture))
			print("posture_in_force=" .. tostring(k.is_encrypt_enabled()))
			print("migration_running=" .. tostring(k.get_migration_progress().running))
			print("durable_intent=" .. tostring(writer.get_meta(key)))
			print("migration_errors=" .. failures)
			assert(posture and k.is_encrypt_enabled())
			assert(preferences.snapshot()[require("settings.engine.keys").KEY.METRICS_ENCRYPT] == true)
			assert(completions == 0, "refusing historical work must never announce its success")
			assert(not k.get_migration_progress().running and writer.get_meta(key) == nil and failures == 1)
			k.on_keydown("b", typed_at(1000), "owned-app")
			Fixture.flush(k)
			local rows = assert(writer.query_rows("SELECT text FROM events_typing ORDER BY id;"))
			assert(#rows == 2)
			print("historical_row_encrypted=" .. tostring(TextCrypto.is_encrypted(rows[1])))
			print("future_row_encrypted=" .. tostring(TextCrypto.is_encrypted(rows[2])))
			assert(not TextCrypto.is_encrypted(rows[1]) and TextCrypto.is_encrypted(rows[2]))
			assert(writer.exec_sql("DROP TRIGGER owned_cursor_refusal;"))
			assert(k.migrate_stored_text())
			for _ = 1, #rows + 1 do if not k.get_migration_progress().running then break end; k.pump_migration() end
			assert(not k.get_migration_progress().running)
			rows = assert(writer.query_rows("SELECT text FROM events_typing ORDER BY id;"))
			assert(TextCrypto.is_encrypted(rows[1]) and cipher.decrypt(rows[1]) == "historical-original")
			assert(completions == 1)
			print("manual_migration_retry_completed=true")
			-- OFF is a successful posture value, not a failed operation. Its healthy
			-- migration must also survive stopping before the first periodic slice.
			assert(k.set_encrypt_enabled(false) == false and not k.is_encrypt_enabled())
			assert(writer.get_meta(key) == "decrypt:0")
			local migration = require("metrics.engine.privacy.text_migration")
			migration._set_backend(nil)
			assert(migration.resume("decrypt", device))
			for _ = 1, #rows + 1 do if not migration.is_running() then break end; k.pump_migration() end
			assert(not migration.is_running())
			rows = assert(writer.query_rows("SELECT text FROM events_typing ORDER BY id;"))
			assert(rows[1] == "historical-original" and rows[2] == "b")
			print("published_off_posture_resumes_byte_exact=true")
		end)
	end)
end, debug.traceback)
Logger.error = original_error
Logger.success = original_success
local cleaned, cleanup_error = pcall(function()
	cipher._set_machine_id_path(nil)
	for name in uv.fs_scandir_next, assert(uv.fs_scandir(directory)) do
		assert(uv.fs_unlink(directory .. "/" .. name))
	end
	assert(uv.fs_rmdir(directory))
end)
assert(ok, failure)
assert(cleaned, cleanup_error)

--- tests/hardware/core/run_text_migration_literal_receipts.lua
--- ==============================================================================
--- MODULE: Native Linux Sealing Migration Literal Receipts
--- DESCRIPTION:
--- Seals genuine SQLite typing rows with the production cipher, migration owner,
--- runner and backend. Only the vault's keys are fixed; AES/OpenSSL, parser, files and SQL are
--- real. No TOML write, actual machine identity or physical input is exercised.
--- ==============================================================================

local uv = require("luv")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local Writer = require("metrics.engine.journal.sqlite_writer")
local Cipher = require("metrics.engine.privacy.text_cipher")
local Migration = require("metrics.engine.privacy.text_migration")
local VaultCodec = require("metrics.engine.privacy.vault_codec")
local vault = require("tests.lua.metrics.open_vault").attach(Cipher)
local root = assert(uv.fs_mkdtemp("/tmp/ergopti-migration-literals-XXXXXX"))
local checks, failures = 0, 0

local function hex(text)
	return (text:gsub(".", function(byte) return string.format("%02X", string.byte(byte)) end))
end

local function check(name, test)
	checks = checks + 1
	local ok, err = xpcall(test, debug.traceback)
	Writer.close_db()
	if ok then print("PASS " .. name) else
		failures = failures + 1
		io.stderr:write("FAIL " .. name .. ": " .. tostring(err) .. "\n")
	end
end

for index, value in ipairs({ "ordinary été quote'\tLF\n", "a\r\nb", "\r\ntrailing\r\n", "a\0b", "\0", "'\0\r\n'", "double\r\r\nline" }) do
	check("native sealing migration " .. index .. " preserves both columns and foreign ownership", function()
		assert(Writer.open_db(root .. "/owned-" .. index .. ".sqlite"))
		vault.current.state = "absent"
		local events = value:find("\r", 1, true) and "[\r\n]" or "[]"
		assert(Writer.insert_typing_events("owned", {{ text = value, date = "2026-10-04", events_json = events }}))
		assert(Writer.insert_typing_events("foreign", {{ text = "foreign control", date = "2026-10-04", events_json = "[]" }}))
		local foreign_sql = "SELECT hex(text)||'|'||hex(events_json) FROM events_typing WHERE device_id='foreign';"
		local foreign = assert(Writer.query_rows(foreign_sql))
		assert(#foreign == 1)
		vault.current.state = "unlocked"
		assert(Migration.start("owned"))
		local pumps = 0
		while Migration.is_running() do
			pumps = pumps + 1; assert(pumps <= 6, "bounded native migration did not settle")
			Migration.pump()
		end
		assert(Migration.get_progress().converted == 1, "representable data was refused instead of encoded")
		local after = assert(Writer.query_rows("SELECT text||'|'||events_json FROM events_typing WHERE device_id='owned';"))
		local text, json = after[1]:match("^([^|]+)|([^|]+)$")
		assert(VaultCodec.is_envelope(text) and VaultCodec.is_envelope(json))
		assert(hex(Cipher.decrypt(text)) == hex(value) and hex(Cipher.decrypt(json)) == hex(events), "sealing changed the bytes")
		local retained = assert(Writer.query_rows(foreign_sql))
		assert(#retained == 1 and retained[1] == foreign[1], "local conversion modified another device's rows")
	end)
end

for name in uv.fs_scandir_next, assert(uv.fs_scandir(root)) do assert(uv.fs_unlink(root .. "/" .. name)) end
assert(uv.fs_rmdir(root))
print(string.format("Native sealing migration literals: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)

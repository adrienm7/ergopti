--- tests/hardware/run_machine_id_fallback_receipts.lua
--- ==============================================================================
--- MODULE: Native Linux Machine-ID Fallback Receipts
--- DESCRIPTION:
--- Exercises default production machine-ID lookup and actual OpenSSL encryption
--- with an empty /etc/machine-id and a synthetic valid /var/lib/dbus/machine-id.
--- Supply those files through the owned mount-namespace runner or read-only
--- Docker bind mounts. No machine-ID override, file API or cipher is mocked.
--- The fixture must run as an ordinary user; it never prints key or ID bytes.
--- Binary plaintext and a real encrypted typing batch also survive native
--- OpenSSL and SQLite reopen without losing NUL, Unicode or trailing newlines.
--- ==============================================================================

local uv = require("luv")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local Cipher = require("metrics.engine.privacy.text_cipher")
local Codec = require("metrics.engine.privacy.text_crypto")
local VaultCodec = require("metrics.engine.privacy.vault_codec")
local Writer = require("metrics.engine.journal.sqlite_writer")
local Json = require("core.text.engine.json")
assert(uv.getuid() ~= 0, "cipher validation must run as an ordinary user")
local function first_line(path)
	local file = assert(io.open(path, "r"))
	local line = file:read("*l")
	assert(file:close())
	return line
end
assert(not (first_line("/etc/machine-id") or ""):match("%S"), "fixture requires an empty primary machine-ID file")
assert((first_line("/var/lib/dbus/machine-id") or ""):match("%S"), "fixture requires the actual D-Bus fallback file")
local checks, failures = 0, 0
local function check(name, test)
	checks = checks + 1
	local ok, err = xpcall(test, debug.traceback)
	if ok then print("PASS " .. name) else
		failures = failures + 1
		io.stderr:write("FAIL " .. name .. ": " .. tostring(err) .. "\n")
	end
end

check("default lookup admits the real D-Bus fallback", function()
	assert(Cipher.legacy_available(), "valid native fallback was reported unavailable")
end)
-- What an older version stored on this machine: sealed under the fallback's key
local AES = require("core.network.engine.openssl_cipher")
local key = assert(Codec.parse_derived_key(require("core.network.engine.openssl_command").exec(
	assert(Codec.derive_key_command("file:/var/lib/dbus/machine-id")))))
local function version_1(id, text)
	local iv = Codec.iv_for("native-fallback", id, require("core.crypto.crypto").sha256)
	return Codec.wrap(iv, AES.encode_base64(assert(AES.encrypt(key, iv, text))))
end
local bytes = {}
for value = 0, 255 do bytes[#bytes + 1] = string.char(value) end
local plaintexts = {
	"Synthetic ASCII text", "Quoted ' text é漢\n\n",
	"a\0b", "\0", "\0\0a\n\n", "a\0é漢\0\n", table.concat(bytes),
}
for index, plaintext in ipairs(plaintexts) do
	check("fallback key opens exact native bytes " .. index, function()
		assert(Cipher.decrypt(version_1(index, plaintext)) == plaintext, "a stored value lost caller bytes")
	end)
end
check("fallback does not reinterpret unencrypted historical data", function()
	assert(Cipher.decrypt("Historical synthetic text") == "Historical synthetic text")
end)
check("empty values stay empty", function()
	assert(Cipher.encrypt("native-fallback", 6, "") == "")
end)
local database_root = assert(uv.fs_mkdtemp("/tmp/ergopti-binary-cipher-XXXXXX"))
require("tests.lua.metrics.open_vault").attach(Cipher)
check("native sealed typing survives SQLite persistence and reopen byte for byte", function()
	local database = database_root .. "/metrics.sqlite"
	local plaintext = "Persisted native\0typed bytes é漢\n\n"
	local events_json = Json.encode({ text = plaintext })
	assert(Writer.open_db(database))
	assert(Writer.insert_typing_events("native-binary-device", {
		{ text = plaintext, events_json = events_json, app = "Native binary fixture" },
	}), "the real encrypted typing batch did not commit")
	Writer.close_db()
	assert(Writer.open_db(database))
	local rows = assert(Writer.query_rows("SELECT text,events_json FROM events_typing WHERE device_id='native-binary-device';"))
	assert(#rows == 1, "the encrypted row was lost or duplicated on reopen")
	local text, data = rows[1]:match("^([^|]+)|(.+)$")
	assert(VaultCodec.is_envelope(text) and VaultCodec.is_envelope(data), "SQLite persisted unencrypted typed columns")
	assert(Cipher.decrypt(text) == plaintext, "accepted SQLite ciphertext lost typed NUL bytes")
	assert(Json.decode(Cipher.decrypt(data)).text == plaintext, "persisted encrypted JSON lost typed bytes")
end)
Writer.close_db()
for name in uv.fs_scandir_next, assert(uv.fs_scandir(database_root)) do assert(uv.fs_unlink(database_root .. "/" .. name)) end
assert(uv.fs_rmdir(database_root))
assert(not uv.loop_alive(), "fixture retained native ownership")
print(string.format("Native machine-ID fallback receipts: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)

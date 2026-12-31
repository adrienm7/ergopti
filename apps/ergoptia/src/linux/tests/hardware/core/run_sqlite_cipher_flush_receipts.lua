--- tests/hardware/core/run_sqlite_cipher_flush_receipts.lua
--- ==============================================================================
--- MODULE: Native Cipher-Owned SQLite Flush Receipts
--- DESCRIPTION:
--- Extracts the cipher case from the two-ABI SQLite ownership fixture. LuaJIT
--- opens a real vault whose key store answers late: the rows wait in memory,
--- are stored in clear when it stays locked, and are sealed once it opens. PUC
--- Lua 5.4 has no native AES: nothing is lost, everything is stored in clear.
--- ==============================================================================

local uv = require("luv")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()
local root = assert(uv.fs_mkdtemp("/tmp/ergopti-cipher-flush-XXXXXX"))
for _, key in ipairs({ "CONFIG", "DATA", "CACHE", "STATE" }) do
	assert(uv.os_setenv("XDG_" .. key .. "_HOME", root .. "/" .. key:lower()))
end
local APP_FOLDER = require("core.fs._generated.app_dirs").linux.folder_name -- the application's XDG folder
assert(uv.fs_mkdir(root .. "/config", 448)); assert(uv.fs_mkdir(root .. "/config/" .. APP_FOLDER, 448))
local file = assert(io.open(root .. "/config/" .. APP_FOLDER .. "/config.toml", "w"))
assert(file:write("[metrics]\nenabled=true\n") and file:close())
local Cipher = require("metrics.engine.privacy.text_cipher")
local AES = require("core.network.engine.openssl_cipher")
local K = require("metrics.engine.keystats")
local W = require("metrics.engine.journal.sqlite_writer")
local Drain = require("tests.support.core.sqlite_flush_native")
local checks = 0
local function pass(name) checks = checks + 1; print("PASS " .. name) end
local function scalar(sql) return tonumber(assert(W.query_rows(sql))[1]) end
local Vault = require("metrics.engine.privacy.vault")
local secret, item, answer = "owned-secret", nil, nil
assert(uv.fs_mkdir(root .. "/device", 448) and uv.fs_mkdir(root .. "/metrics", 448))
local store = {
	probe_lock_async = function(_, on_answer) on_answer("unlocked") end,
	store_async = function(_, token, _, on_answer) item = token on_answer("device") end,
	lookup_many = function() return { device = item }, {} end,
}
Vault._set_store_for_test(store, root .. "/device")
if rawget(_G, "jit") then
	-- An earlier start left a vault
	assert(AES.available, "the native LuaJIT fixture requires real EVP AES")
	Vault.open(root .. "/metrics", { attach_vault = function() end }, function() end)
	Vault.provision(function(ready, reason) assert(ready, reason) end)
	assert(Vault.keyring().create())
	Vault._reset_for_test()
	store.probe_lock_async = function(_, on_answer) answer = on_answer end
end
assert(K.init({ sqlite_path = root .. "/metrics.sqlite", log_dir = root .. "/logs", metrics_dir = root .. "/metrics" }) ~= false)
for index = 1, #secret do K.on_keydown(secret:sub(index, index), 2500 + index, "cipher-refusal") end
if rawget(_G, "jit") then
	local revision = W.get_revision()
	assert(Cipher.is_waiting() and K.flush() == false and K._pending_buffer_count_for_test() == 12)
	assert(scalar("SELECT COUNT(*) FROM events_typing;") == 0 and W.get_revision() == revision)
	pass("the rows wait in memory until the key store answers")
	answer("locked")
	assert(not Cipher.is_waiting() and not Cipher.is_enabled())
else
	assert(not AES.available, "this fixture covers actual PUC Lua without FFI")
	local previous, calls = io.popen, 0
	io.popen = function() calls = calls + 1; error("missing native capability must not invoke CLI KDF or AES") end
	local ok, err = pcall(function()
		assert(Cipher.encrypt("owned", 1, "synthetic text") == "synthetic text")
		assert(Cipher.decrypt("ergopti-enc-v1:" .. string.rep("ab", 16) .. ":YQ==") == "")
	end)
	io.popen = previous
	assert(ok, err); assert(calls == 0)
	pass("actual PUC Lua starts no KDF or AES process")
end
assert(Drain.flush(K))
local rows = assert(W.query_rows("SELECT text FROM events_typing WHERE app='cipher-refusal';"))
assert(#rows == 1 and rows[1] == secret, "a closed vault loses no row")
assert(scalar("SELECT SUM(c) FROM ngram_chars WHERE app='cipher-refusal';") == 12)
assert(not K.has_flush_debt() and K._pending_buffer_count_for_test() == 0)
pass("a closed vault stores one row in clear and all twelve aggregate counts")
if rawget(_G, "jit") then
	store.probe_lock_async = function(_, on_answer) on_answer("unlocked") end
	Vault.reload(function(state) assert(state == "unlocked") end)
	K.vault_opened()
	require("platform.system.notifier").send = function() return true end
	for _ = 1, 20 do K.pump_migration() end
	rows = assert(W.query_rows("SELECT text FROM events_typing WHERE app='cipher-refusal';"))
	assert(#rows == 1 and require("metrics.engine.privacy.vault_codec").is_envelope(rows[1]) and Cipher.decrypt(rows[1]) == secret)
end
pass("an opened vault seals the stored row")
local deadline = uv.hrtime() + 60e9
repeat uv.run("nowait"); if K.stop() then break end; uv.sleep(1) until uv.hrtime() >= deadline
assert(K.stop() and K.get_flush_status().stopping)
pass("shutdown acknowledges exact physical retirement")
require("tests.support.core.sqlite_flush_native").close(W)
local function remove(path)
	if assert(uv.fs_lstat(path)).type == "directory" then
		for name in uv.fs_scandir_next, assert(uv.fs_scandir(path)) do remove(path .. "/" .. name) end
		assert(uv.fs_rmdir(path))
	else assert(uv.fs_unlink(path)) end
end
remove(root)
assert(not uv.loop_alive())
assert(checks == 4)
print(string.format("Native cipher-owned SQLite flush: %d checks, 0 failures", checks))

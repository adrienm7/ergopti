--- metrics/engine/privacy/vault.lua

--- ==============================================================================
--- MODULE: Metrics Vault (Hammerspoon)
--- DESCRIPTION:
--- macOS counterpart of linux/metrics/engine/privacy/vault.lua. Supplies the
--- ports of the shared vault keyring (_shared/metrics/engine/privacy/vault_keyring.lua)
--- and attaches it to the typed-text cipher: the driver's openssl primitive
--- (text_cipher.lua, secrets on standard input), /dev/urandom, the vault file
--- at the root of the metrics folder, and this device's key in the login
--- Keychain through the signed launcher (ai/engine/api/token_crypto.lua).
---
--- FEATURES & RATIONALE:
--- 1. The Keychain answers asynchronously and Hammerspoon has one run loop, so
---    the keyring is attached locked ("keychain-pending") at once and reloaded
---    when the device key arrives: typed text is refused meanwhile, never
---    written under the version 1 key.
--- 2. Creating or opening a vault first provisions the device key in the
---    Keychain (provision); the keyring's synchronous store port then only
---    reads the cached key, and a store request it did not expect is refused.
--- 3. The vault file is replaced atomically (a sibling temporary file renamed
---    over it), so a crash never leaves a half-written vault.key.
--- 4. Initialization is owned: open() runs once per process.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Keyring = require("metrics.engine.privacy.vault_keyring")
local Sha256 = require("core.crypto.engine.sha256")

local LOG = "metrics.engine.privacy.vault"

--- The Keychain entry of this device's key, as token_crypto.lua names it.
local DEVICE_REFERENCE = "keychain:metrics-vault-device"
local DEVICE_ENTRY_ID = "metrics-vault-device"

local _keyring = nil
-- This device's key once the Keychain answered: raw bytes, false when it holds
-- none, nil while the read is pending.
local _device_key = nil
local _device_reason = "keychain-pending"
local _keychain_override = nil





-- ========================
-- ========================
-- ======= 1/ Ports =======
-- ========================
-- ========================

local function to_hex(raw)
	return (raw:gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
end

local function from_hex(hex)
	if type(hex) ~= "string" or #hex % 2 ~= 0 or hex:find("[^%x]") then return nil end
	return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function keychain()
	return _keychain_override or require("ai.engine.api.token_crypto")
end

--- Reads a whole file: its text, nil when absent, or false and a reason.
local function read_text(path)
	local handle, reason, code = io.open(path, "rb")
	if not handle then
		if code == 2 then return nil end
		return false, tostring(reason)
	end
	local text = handle:read("*a")
	handle:close()
	if type(text) ~= "string" then return false, "read failed" end
	return text
end

--- Replaces a file atomically with a sibling temporary file.
local function write_text(path, text)
	local temporary = path .. ".tmp"
	local handle, reason = io.open(temporary, "wb")
	if not handle then return nil, tostring(reason) end
	local written, write_reason = handle:write(text)
	local closed = handle:close()
	if not written or not closed then
		os.remove(temporary)
		return nil, tostring(write_reason or "write failed")
	end
	local renamed, rename_reason = os.rename(temporary, path)
	if not renamed then
		os.remove(temporary)
		return nil, tostring(rename_reason)
	end
	return true
end

local function random(count)
	local handle = io.open("/dev/urandom", "rb")
	if not handle then return nil end
	local bytes = handle:read(count)
	handle:close()
	if type(bytes) ~= "string" or #bytes ~= count then return nil end
	return bytes
end

local function store_get()
	if _device_key then return _device_key end
	if _device_key == false then return nil end
	return nil, _device_reason
end

local function store_put()
	return nil, "the device key is provisioned in the Keychain before a vault is created or opened"
end

--- Reads this device's key from the Keychain, then reloads the keyring.
local function read_device_key(on_done)
	keychain().decrypt_async(DEVICE_REFERENCE, function(ok, hex, reason)
		local key = ok and from_hex(hex) or nil
		if key and #key == 32 then
			_device_key, _device_reason = key, nil
		elseif reason == "absent" then
			_device_key, _device_reason = false, nil
		else
			_device_key, _device_reason = nil, "the Keychain refused the device key (" .. tostring(reason) .. ")"
		end
		local state, locked = _keyring.load()
		Logger.info(LOG, "Metrics vault %s%s.", state, locked and (" (" .. locked .. ")") or "")
		if type(on_done) == "function" then on_done(state, locked) end
	end)
end





-- =============================
-- =============================
-- ======= 2/ Public API =======
-- =============================
-- =============================

--- Builds the keyring over the metrics folder and attaches it to the cipher.
--- A vault that exists starts locked until the Keychain answers. Once per process.
--- @param metrics_dir string The metrics folder (vault.key lives at its root).
--- @param cipher table The driver's text cipher (attach_vault, vault_aes).
--- @param on_done function|nil Receives (state, reason) once the vault settled.
--- @return string state The state right now: "absent", "locked" or "unlocked".
function M.open(metrics_dir, cipher, on_done)
	assert(_keyring == nil, "the metrics vault is already open")
	assert(type(metrics_dir) == "string" and metrics_dir ~= "", "the metrics vault needs its folder")
	local path = metrics_dir:gsub("/+$", "") .. "/" .. Keyring.FILE_NAME
	_keyring = Keyring.new({
		digest = Sha256.digest,
		random = random,
		aes_encrypt = cipher.vault_aes.encrypt,
		aes_decrypt = cipher.vault_aes.decrypt,
		store_get = store_get,
		store_put = store_put,
		read_file = function() return read_text(path) end,
		write_file = function(text) return write_text(path, text) end,
	})
	Logger.start(LOG, "Opening the metrics vault…")
	local state = _keyring.load()
	cipher.attach_vault(_keyring)
	if state == "absent" then
		Logger.success(LOG, "Metrics vault absent.")
		if type(on_done) == "function" then on_done(state) end
	else
		read_device_key(on_done)
	end
	return state
end

--- Ensures this device has its key in the Keychain before create() or
--- unlock_with_recovery(); the callback receives (ok, reason).
--- @param callback function
function M.provision(callback)
	if _device_key then return callback(true) end
	local fresh = random(32)
	if not fresh then return callback(false, "no random source") end
	keychain().encrypt_async(DEVICE_ENTRY_ID, to_hex(fresh), function(ok, _, reason)
		if ok then
			_device_key, _device_reason = fresh, nil
			Logger.success(LOG, "Metrics vault device key stored in the Keychain.")
			return callback(true)
		end
		Logger.error(LOG, "The Keychain refused the metrics vault device key (%s).", tostring(reason))
		callback(false, "the Keychain refused the device key (" .. tostring(reason) .. ")")
	end)
end

--- The open keyring, or nil before open().
function M.keyring() return _keyring end

--- Replaces the Keychain port (test seam).
function M._set_keychain_for_test(port) _keychain_override = port end

--- Forgets the keyring and the cached key (test seam: open() is once per process).
function M._reset_for_test()
	_keyring, _device_key, _device_reason = nil, nil, "keychain-pending"
end

return M

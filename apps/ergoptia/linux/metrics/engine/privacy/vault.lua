--- metrics/engine/privacy/vault.lua

--- ==============================================================================
--- MODULE: Metrics Vault (Linux)
--- DESCRIPTION:
--- Supplies the ports of the shared vault keyring
--- (_shared/metrics/engine/privacy/vault_keyring.lua) and attaches it to the
--- typed-text cipher: native AES through OpenSSL's EVP, /dev/urandom, the
--- vault file at the root of the metrics folder, and this device's key in the
--- Secret Service through secret-tool (ai/engine/settings/api_token_store.lua).
---
--- FEATURES & RATIONALE:
--- 1. The device key reaches secret-tool on its standard input, never in an
---    argument; the opaque reference the store returns lives in the driver's
---    state folder, outside the synced metrics folder.
--- 2. Without a running Secret Service the vault cannot be created or opened
---    on this device: the refusal names that reason (store.unavailable) for the
---    menu, and the cipher keeps refusing typed text while a vault exists.
--- 3. The vault file is replaced whole and synced (core/fs/engine/private_file.lua),
---    so a crash never leaves a half-written vault.key, and this device keeps
---    its own copy of it in the driver's state folder.
--- 4. Initialization is owned: open() runs once per process and a second call
---    is refused, so two keyrings can never seal under two folder keys.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Keyring = require("metrics.engine.privacy.vault_keyring")
local Sha256 = require("core.crypto.engine.sha256")
local NativeCipher = require("core.network.engine.openssl_cipher")
local PrivateFile = require("core.fs.engine.private_file")

local LOG = "metrics.engine.privacy.vault"

--- The file under the driver's state folder that holds the Secret Service
--- reference of this device's key.
local DEVICE_REFERENCE_FILE = "metrics_vault_device.ref"

--- This device's copy of the vault file, beside that reference.
local COPY_FILE = "metrics_vault_copy.key"

--- The secret-tool entry id of this device's key.
local DEVICE_ENTRY_ID = "metrics-vault-device"

local _keyring = nil
local _store_override = nil
local _state_folder_override = nil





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

local function token_store()
	return _store_override or require("ai.engine.settings.api_token_store")
end

--- A file of this device's own state, never in the synced metrics folder.
local function state_path(name)
	if _state_folder_override then return _state_folder_override .. "/" .. name end
	return require("settings.engine.paths").state(name)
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

local function random(count)
	local handle = io.open("/dev/urandom", "rb")
	if not handle then return nil end
	local bytes = handle:read(count)
	handle:close()
	if type(bytes) ~= "string" or #bytes ~= count then return nil end
	return bytes
end

local function aes_encrypt(key_hex, iv_hex, text)
	local bytes = NativeCipher.encrypt(key_hex, iv_hex, text)
	if type(bytes) ~= "string" or bytes == "" then return nil end
	return NativeCipher.encode_base64(bytes)
end

local function aes_decrypt(key_hex, iv_hex, payload)
	local bytes = NativeCipher.decode_base64(payload)
	if not bytes then return nil end
	return NativeCipher.decrypt(key_hex, iv_hex, bytes)
end

--- This device's key from the Secret Service: raw bytes, nil when never
--- stored, or nil and the reason the store refused.
local function store_get()
	local reference, read_reason = read_text(state_path(DEVICE_REFERENCE_FILE))
	if reference == false then return nil, read_reason end
	if reference == nil then return nil end
	reference = reference:gsub("%s+$", "")
	local tokens, reasons = token_store().lookup_many({ reference })
	local key = from_hex(tokens[reference])
	if key then return key end
	return nil, tostring(reasons[reference] or "the Secret Service returned no key")
end

local function store_put(_, raw)
	local reference, reason = token_store().store(DEVICE_ENTRY_ID, to_hex(raw))
	if not reference then
		return nil, "no Secret Service accepted the device key (is GNOME Keyring or KWallet running?): "
			.. tostring(reason)
	end
	return PrivateFile.replace(state_path(DEVICE_REFERENCE_FILE), reference .. "\n")
end





-- =============================
-- =============================
-- ======= 2/ Public API =======
-- =============================
-- =============================

--- Builds the keyring over the metrics folder, loads it and attaches it to the
--- typed-text cipher. Once per process.
--- @param metrics_dir string The metrics folder (vault.key lives at its root).
--- @param cipher table The driver's text cipher (attach_vault).
--- @return string state "absent", "locked" or "unlocked"
--- @return string|nil reason Why the vault stays locked.
function M.open(metrics_dir, cipher)
	assert(_keyring == nil, "the metrics vault is already open")
	assert(type(metrics_dir) == "string" and metrics_dir ~= "", "the metrics vault needs its folder")
	local path = metrics_dir:gsub("/+$", "") .. "/" .. Keyring.FILE_NAME
	_keyring = Keyring.new({
		digest = Sha256.digest,
		random = random,
		aes_encrypt = aes_encrypt,
		aes_decrypt = aes_decrypt,
		store_get = store_get,
		store_put = store_put,
		read_file = function() return read_text(path) end,
		write_file = function(text) return PrivateFile.replace(path, text) end,
		read_copy = function() return read_text(state_path(COPY_FILE)) end,
		write_copy = function(text) return PrivateFile.replace(state_path(COPY_FILE), text) end,
		warn = function(message) Logger.warn(LOG, "%s", message) end,
	})
	Logger.start(LOG, "Opening the metrics vault…")
	local state, reason = _keyring.load()
	if state == "locked" then
		Logger.warn(LOG, "Metrics vault locked on this device (%s); typed text is not stored.", tostring(reason))
	else
		Logger.success(LOG, "Metrics vault %s.", state)
	end
	cipher.attach_vault(_keyring)
	return state, reason
end

--- Why the vault cannot be used on this device, or nil when it can be tried.
--- @return string|nil reason
function M.unavailable()
	if not NativeCipher.available then return "native AES unavailable" end
	if _store_override then return nil end
	if not require("core.process.adapters.shell_runner").has_command("secret-tool", true) then
		return require("ai.engine.settings.api_token_store").TOOL_MISSING
	end
	return nil
end

--- The open keyring, or nil before open().
function M.keyring() return _keyring end

--- Replaces the Secret Service and the state folder (test seam).
function M._set_store_for_test(store, folder)
	_store_override, _state_folder_override = store, folder
end

--- Forgets the keyring (test seam: open() is once per process).
function M._reset_for_test()
	_keyring = nil
end

return M

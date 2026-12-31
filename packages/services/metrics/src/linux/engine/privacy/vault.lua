--- metrics/engine/privacy/vault.lua

--- ==============================================================================
--- MODULE: Metrics Vault (Linux)
--- DESCRIPTION:
--- Supplies the ports of the shared vault keyring
--- (common/metrics/engine/privacy/vault_keyring.lua) and attaches it to the
--- typed-text cipher: native AES through OpenSSL's EVP, /dev/urandom, the
--- vault file at the root of the metrics folder, and this device's key in the
--- Secret Service through secret-tool (ai/engine/settings/api_token_store.lua).
---
--- FEATURES & RATIONALE:
--- 1. The device key reaches secret-tool on its standard input, never in an
---    argument; the opaque reference the store returns lives in the driver's
---    state folder, outside the synced metrics folder.
--- 2. The key is cached: the keyring reads it at once, and only reload() and
---    provision() ask the Secret Service, off the event loop where they can and
---    never through a locked one, whose password prompt nobody asked for, nor
---    one that has no keyring yet unless a person asked: storing there opens a
---    window that asks for a new password. Until
---    it answers a vault that exists is « pending ». Without a Secret Service the
---    refusal names the reason, and the statistics are recorded in clear.
--- 3. The vault file is replaced whole and synced (core/fs/engine/private_file.lua),
---    so a crash never leaves a half-written vault.key, and this device keeps
---    its own copy of it in the driver's state folder.
--- 4. Initialization is owned: open() runs once per process and a second call
---    is refused, so two keyrings can never seal under two folder keys.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Codec = require("metrics.engine.privacy.vault_codec")
local Data = require("metrics.engine.privacy.vault_data")
local Keyring = require("metrics.engine.privacy.vault_keyring")
local Random = require("core.crypto.engine.random_source")
local Sha256 = require("core.crypto.engine.sha256")
local NativeCipher = require("core.network.engine.openssl_cipher")
local PrivateFile = require("core.fs.engine.private_file")
local Timings = require("core.timing.engine.timings")

local LOG = "metrics.engine.privacy.vault"

--- The file under the driver's state folder that holds the Secret Service
--- reference of this device's key.
local DEVICE_REFERENCE_FILE = Data.device.reference_file

--- This device's copy of the vault file, beside that reference.
local COPY_FILE = Data.device.copy_file

--- The file that names the vault whose recovery code was noted, there too.
local NOTED_FILE = Data.device.noted_file

--- The secret-tool entry id of this device's key.
local DEVICE_ENTRY_ID = Data.device.entry_id

--- Longest the Secret Service may take to answer at a start or to store a key.
local STORE_TIMEOUT_MS = Timings.ms("keystats", "vault_store_timeout_ms")

local _keyring = nil
-- This device's key once the Secret Service answered: raw bytes, false when none
-- was ever stored, nil while unknown, for _device_reason.
local _device_key = nil
local _device_reason = Keyring.PENDING
-- Whether a service that cannot say if it is locked was already asked
local _asked_blind = false
-- The requests of the provision() in flight, { callback, asked } each, or nil
local _provisioning = nil
local _store_override = nil
local _state_folder_override = nil





-- ========================
-- ========================
-- ======= 1/ Ports =======
-- ========================
-- ========================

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

local function store_get()
	if _device_key then return _device_key end
	if _device_key == false then return nil end
	return nil, _device_reason
end

local function store_put()
	return nil, "the device key is stored by provision() before a vault is created or opened"
end

--- Whether the Secret Service can be asked without opening a password prompt
--- that nobody asked for.
--- @param on_answer function Receives (ready, reason, prompts): `prompts` when a
---   store will ask the person who started it for a new keyring's password.
--- @param asked boolean|nil Whether a person started this.
local function probe(on_answer, asked)
	local reason = M.unavailable()
	if reason then return on_answer(false, reason) end
	token_store().probe_lock_async(STORE_TIMEOUT_MS, function(state, detail)
		if state == "locked" then return on_answer(false, "the system's key store is locked") end
		if state == "none" then return on_answer(asked == true, tostring(detail), true) end
		-- One that cannot say is asked once a start: a prompt may follow
		if state == "unknown" and _asked_blind then return on_answer(false, tostring(detail or state)) end
		_asked_blind = _asked_blind or state == "unknown"
		on_answer(true)
	end)
end

--- Keeps what a question about the device key was answered. A key obtained since
--- the question was asked stays: the late answer knows nothing of it, and the next
--- request would store another one over it.
--- @param before string|boolean|nil The key held when the question was asked.
--- @param key string|boolean|nil Raw bytes, false when none is stored, nil when unknown.
--- @param reason string|nil Why it is unknown.
local function learn(before, key, reason)
	if not key and _device_key and _device_key ~= before then return end
	_device_key, _device_reason = key, reason
end

--- Reads this device's key from the Secret Service into the cache.
--- @param on_answer function Called without arguments once it is known or refused.
local function ask_store(on_answer)
	local before = _device_key
	local reference, read_reason = read_text(state_path(DEVICE_REFERENCE_FILE))
	if not reference then
		-- Absent, no key was ever stored; unreadable, nothing is known
		if reference == nil then learn(before, false) else learn(before, nil, read_reason) end
		return on_answer()
	end
	reference = reference:gsub("%s+$", "")
	probe(function(ready, reason)
		if not ready then
			learn(before, nil, reason)
			return on_answer()
		end
		local tokens, reasons = token_store().lookup_many({ reference })
		-- The entry was deleted: a new key may take its place
		if reasons[reference] == "absent" then learn(before, false)
		else learn(before, Codec.from_hex(tokens[reference]), tostring(reasons[reference] or "the Secret Service returned no key")) end
		on_answer()
	end)
end

-- What the vault and the backup file are sealed with
local CIPHER = { digest = Sha256.digest, random = Random.bytes, aes_encrypt = aes_encrypt, aes_decrypt = aes_decrypt }

--- @return table ports { digest, random, aes_encrypt, aes_decrypt }
function M.cipher() return CIPHER end

--- Stores a new device key in the Secret Service, which holds none.
--- @param callback function Receives (ok, reason).
--- @param asked boolean|nil Whether a person started this.
local function store_fresh_key(callback, asked)
	local fresh = Random.bytes(Codec.KEY_BYTES)
	if not fresh then return callback(false, "no random source") end
	probe(function(ready, refusal, prompts)
		if not ready then return callback(false, refusal) end
		-- Whoever chooses a password needs more time than a silent store
		local deadline = prompts and require("core.ui.ui.native_dialog").UNATTENDED_DIALOG_TIMEOUT_MS or STORE_TIMEOUT_MS
		token_store().store_async(DEVICE_ENTRY_ID, Codec.to_hex(fresh), deadline, function(reference, reason)
			if not reference then return callback(false, tostring(reason)) end
			local kept, write_reason = PrivateFile.replace(state_path(DEVICE_REFERENCE_FILE), reference .. "\n")
			if not kept then return callback(false, tostring(write_reason)) end
			_device_key, _device_reason = fresh, nil
			callback(true)
		end)
	end, asked)
end





-- =============================
-- =============================
-- ======= 2/ Public API =======
-- =============================
-- =============================

--- Builds the keyring over the metrics folder and attaches it to the typed-text
--- cipher. A vault that exists is pending until the Secret Service answers. Once
--- per process.
--- @param metrics_dir string The metrics folder (vault.key lives at its root).
--- @param cipher table The driver's text cipher (attach_vault).
--- @param on_done function Receives (state, reason) once the vault settled, possibly before this returns.
function M.open(metrics_dir, cipher, on_done)
	assert(_keyring == nil, "the metrics vault is already open")
	local path = require("metrics.engine.privacy.vault_file").path_in(metrics_dir)
	_keyring = Keyring.new(setmetatable({
		store_get = store_get,
		store_put = store_put,
		read_file = function() return read_text(path) end,
		write_file = function(text) return PrivateFile.replace(path, text) end,
		read_copy = function() return read_text(state_path(COPY_FILE)) end,
		write_copy = function(text) return PrivateFile.replace(state_path(COPY_FILE), text) end,
		warn = function(message) Logger.warn(LOG, "%s", message) end,
	}, { __index = CIPHER }))

	Logger.start(LOG, "Opening the metrics vault…")
	local state = _keyring.load()
	cipher.attach_vault(_keyring)
	if state == "absent" then
		Logger.success(LOG, "Metrics vault absent.")
		return on_done(state)
	end
	M.reload(function(settled, reason)
		if settled == "unlocked" then
			Logger.success(LOG, "Metrics vault open.")
		else
			Logger.warn(LOG, "Metrics vault locked on this device (%s); statistics are recorded in clear.", tostring(reason))
		end
		on_done(settled, reason)
	end)
end

--- Asks the Secret Service again, then reads the vault file.
--- @param on_done function Receives (state, reason).
function M.reload(on_done)
	ask_store(function() on_done(_keyring.load()) end)
end

--- Answers the requests the provision in flight gathered. One whose follow-up
--- raises does not keep the others waiting.
--- @param asked boolean|nil Whether that provision could prompt.
local function settle_provision(asked, ok, reason)
	local waiting = _provisioning
	_provisioning = nil
	for _, request in ipairs(waiting) do
		-- A person may be prompted where the request they joined could not
		if not ok and request.asked and not asked then
			M.provision(request.callback, true)
		else
			local called, failure = pcall(request.callback, ok, reason)
			if not called then Logger.error(LOG, "What follows the device key failed: %s.", tostring(failure)) end
		end
	end
end

--- Makes sure this device has its key before a vault is created or opened with a
--- code. A key the Secret Service already holds is kept: a new one would orphan
--- the copies of the folder key wrapped before. A request made while another one
--- waits shares its answer, or each would store a key of its own.
--- @param callback function Receives (ok, reason).
--- @param asked boolean|nil Whether a person started this: only then may the
---   Secret Service ask for a new keyring's password.
function M.provision(callback, asked)
	if _device_key then return callback(true) end
	local request = { callback = callback, asked = asked == true }
	if _provisioning then
		_provisioning[#_provisioning + 1] = request
		return
	end
	_provisioning = { request }
	local function settle(ok, reason) settle_provision(request.asked, ok, reason) end
	if _device_key == false then return store_fresh_key(settle, asked) end
	ask_store(function()
		if _device_key then return settle(true) end
		if _device_key == false then return store_fresh_key(settle, asked) end
		settle(false, _device_reason)
	end)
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

--- The id of the vault whose recovery code was noted, or nil.
--- @return string|nil
function M.read_mark() return read_text(state_path(NOTED_FILE)) or nil end

--- Records the id of the vault whose recovery code was noted.
--- @return boolean recorded
function M.write_mark(id) return PrivateFile.replace(state_path(NOTED_FILE), id) == true end

--- The open keyring, or nil before open().
function M.keyring() return _keyring end

--- Replaces the Secret Service and the state folder (test seam).
function M._set_store_for_test(store, folder)
	_store_override, _state_folder_override = store, folder
end

--- Forgets the keyring (test seam: open() is once per process).
function M._reset_for_test()
	_keyring, _device_key, _device_reason, _asked_blind, _provisioning = nil, nil, Keyring.PENDING, false, nil
end

return M

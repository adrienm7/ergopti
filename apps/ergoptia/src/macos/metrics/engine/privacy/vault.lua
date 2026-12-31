--- metrics/engine/privacy/vault.lua

--- ==============================================================================
--- MODULE: Metrics Vault (Hammerspoon)
--- DESCRIPTION:
--- macOS counterpart of linux/metrics/engine/privacy/vault.lua. Supplies the
--- ports of the shared vault keyring (common/metrics/engine/privacy/vault_keyring.lua)
--- and attaches it to the typed-text cipher: the in-process AES
--- (core/crypto/aes_cbc.lua), /dev/urandom, the vault file at the root of the
--- metrics folder, and this device's key in the login Keychain through the
--- signed launcher (ai/engine/api/token_crypto.lua).
---
--- FEATURES & RATIONALE:
--- 1. The Keychain answers asynchronously and Hammerspoon has one run loop, so
---    the keyring is attached pending at once and reloaded when the device key
---    arrives: the rows typed meanwhile wait in the outbox. A Keychain that says
---    nothing for a while, behind a question nobody saw, stops the wait: the
---    rows are written in clear, and sealed when it answers.
--- 2. Creating or opening a vault first provisions the device key in the
---    Keychain (provision); the keyring's synchronous store port then only
---    reads the cached key, and a store request it did not expect is refused.
---    A key the Keychain already holds is kept: a new one would orphan every
---    copy of the folder key this device wrapped before.
--- 3. A Keychain that refused is asked again only when a person wants it: each
---    question may open the system's password prompt.
--- 4. The vault file is replaced whole (core/fs/adapters/file_system.lua) and
---    flushed with /bin/sync, the one flush a process without fsync
---    has, so a crash never leaves a half-written vault.key; this device keeps
---    its own copy of it in Application Support.
--- 5. Initialization is owned: open() runs once per process.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Codec = require("metrics.engine.privacy.vault_codec")
local Data = require("metrics.engine.privacy.vault_data")
local Keyring = require("metrics.engine.privacy.vault_keyring")
local Sha256 = require("core.crypto.engine.sha256")
local Aes = require("core.crypto.aes_cbc")
local Random = require("core.crypto.engine.random_source")
local FileSystem = require("core.fs.adapters.file_system")
local Shell = require("core.process.adapters.shell_runner")
local TimerScheduler = require("core.events.timer_scheduler")
local Timings = require("core.timing.engine.timings")

local LOG = "metrics.engine.privacy.vault"

--- The Keychain entry of this device's key, as token_crypto.lua names it.
local DEVICE_ENTRY_ID = Data.device.entry_id
local DEVICE_REFERENCE = "keychain:" .. DEVICE_ENTRY_ID

--- This device's copy of the vault file, in the app's support folder.
local COPY_FILE = Data.device.copy_file

--- The file that names the vault whose recovery code was noted, there too.
local NOTED_FILE = Data.device.noted_file

--- Longest the rows wait for the Keychain at a start.
local ANSWER_TIMEOUT_SEC = Timings.sec("keystats", "vault_store_timeout_ms")

local _keyring = nil
-- This device's key once the Keychain answered: raw bytes, false when it holds
-- none, nil while the read is pending.
local _device_key = nil
local _device_reason = Keyring.PENDING
-- Whether the Keychain already refused in this process.
local _refused = false
-- The callbacks of the provision() in flight, or nil.
local _provisioning = nil
local _keychain_override = nil
local _support_folder_override = nil





-- ========================
-- ========================
-- ======= 1/ Ports =======
-- ========================
-- ========================

local function keychain()
	return _keychain_override or require("ai.engine.api.token_crypto")
end

--- Reads a whole file: its text, nil when absent, or false and a reason.
local function read_text(path)
	local text, status, detail = FileSystem.read_with_status(path)
	if status == "ok" then return text end
	if status == "absent" then return nil end
	-- The adapter calls a missing folder an error; before the first start the
	-- metrics folder and the support folder do not exist, and neither does a vault
	if FileSystem.directory_status(path:match("^(.*)/")) == "absent" then return nil end
	return false, tostring(detail)
end

--- Replaces a file whole, then asks for it to reach the disk.
local function write_text(path, text)
	local written, reason = FileSystem.write(path, text)
	if written ~= true then return nil, tostring(reason) end
	local flushed, flush_reason = Shell.exec_checked("/bin/sync")
	if type(flushed) ~= "string" then
		Logger.warn(LOG, "%s was replaced but not flushed to disk (%s).", path, tostring(flush_reason))
	end
	return true
end

--- A file of this device's own, outside the synced metrics folder.
local function own_path(name)
	local folder = _support_folder_override
	if not folder then
		local home = os.getenv("HOME")
		if type(home) ~= "string" or home:sub(1, 1) ~= "/" then error("the metrics vault needs an absolute HOME") end
		folder = home .. "/" .. require("core.fs._generated.app_dirs").macos.support_relative
	end
	return folder .. "/" .. name
end

local function store_get()
	if _device_key then return _device_key end
	if _device_key == false then return nil end
	return nil, _device_reason
end

local function store_put()
	return nil, "the device key is provisioned in the Keychain before a vault is created or opened"
end

--- Asks the Keychain for this device's key and caches the answer.
--- @param on_answer function Called without arguments once it answered.
--- @param asked boolean Whether a person asked for it: a refusal then does not hold.
local function ask_keychain(on_answer, asked)
	if _refused and not asked then return on_answer() end
	local before = _device_key
	keychain().decrypt_async(DEVICE_REFERENCE, function(ok, hex, reason)
		local key = ok and Codec.from_hex(hex) or nil
		if key and #key == 32 then
			_device_key, _device_reason = key, nil
		elseif _device_key and _device_key ~= before then
			-- A late answer knows nothing of the key stored since it was asked for:
			-- without that key, the next request would store another one over it
			return on_answer()
		elseif reason == "absent" then
			_device_key, _device_reason = false, nil
		else
			_device_key, _device_reason = nil, "the Keychain refused the device key (" .. tostring(reason) .. ")"
		end
		_refused = _device_key == nil
		on_answer()
	end)
end

-- What the vault and the backup file are sealed with
local CIPHER = { digest = Sha256.digest, random = Random.bytes, aes_encrypt = Aes.encrypt, aes_decrypt = Aes.decrypt }

--- @return table ports { digest, random, aes_encrypt, aes_decrypt }
function M.cipher() return CIPHER end

--- Reads this device's key from the Keychain, then the vault file again.
--- @param on_done function Receives (state, reason).
--- @param asked boolean Whether a person asked for it.
function M.reload(on_done, asked)
	ask_keychain(function()
		local state, locked = _keyring.load()
		Logger.info(LOG, "Metrics vault %s%s.", state, locked and (" (" .. locked .. ")") or "")
		on_done(state, locked)
	end, asked)
end





-- =============================
-- =============================
-- ======= 2/ Public API =======
-- =============================
-- =============================

--- Builds the keyring over the metrics folder and attaches it to the cipher.
--- A vault that exists starts locked until the Keychain answers. Once per process.
--- @param metrics_dir string The metrics folder (vault.key lives at its root).
--- @param cipher table The driver's text cipher (attach_vault).
--- @param on_done function Receives (state, reason) once the vault settled.
--- @return string state The state right now: "absent", "locked" or "unlocked".
function M.open(metrics_dir, cipher, on_done)
	assert(_keyring == nil, "the metrics vault is already open")
	local path = require("metrics.engine.privacy.vault_file").path_in(metrics_dir)
	_keyring = Keyring.new(setmetatable({
		store_get = store_get,
		store_put = store_put,
		read_file = function() return read_text(path) end,
		write_file = function(text) return write_text(path, text) end,
		read_copy = function() return read_text(own_path(COPY_FILE)) end,
		write_copy = function(text) return write_text(own_path(COPY_FILE), text) end,
		warn = function(message) Logger.warn(LOG, "%s", message) end,
	}, { __index = CIPHER }))

	Logger.start(LOG, "Opening the metrics vault…")
	local state = _keyring.load()
	cipher.attach_vault(_keyring)
	if state == "absent" then
		Logger.success(LOG, "Metrics vault absent.")
		on_done(state)
	else
		M.reload(on_done, false)
		local _, armed = TimerScheduler.after(ANSWER_TIMEOUT_SEC, M.stop_waiting)
		if armed ~= true then M.stop_waiting() end
	end
	return state
end

--- Ends the wait for the Keychain: the rows go on in clear until it answers.
function M.stop_waiting()
	if not _keyring or select(2, _keyring.state()) ~= Keyring.PENDING then return end
	_device_reason = "the Keychain has not answered"
	_keyring.load()
	Logger.warn(LOG, "The Keychain has not answered; statistics are recorded in clear until it does.")
end

--- The id of the vault whose recovery code was noted, or nil.
--- @return string|nil
function M.read_mark() return read_text(own_path(NOTED_FILE)) or nil end

--- Records the id of the vault whose recovery code was noted.
--- @return boolean recorded
function M.write_mark(id) return FileSystem.write(own_path(NOTED_FILE), id) == true end

--- Stores a new device key in the Keychain, which holds none.
local function store_fresh_key(callback)
	local fresh = Random.bytes(32)
	if not fresh then return callback(false, "no random source") end
	keychain().encrypt_async(DEVICE_ENTRY_ID, Codec.to_hex(fresh), function(ok, _, reason)
		if ok then
			_device_key, _device_reason, _refused = fresh, nil, false
			Logger.success(LOG, "Metrics vault device key stored in the Keychain.")
			return callback(true)
		end
		Logger.error(LOG, "The Keychain refused the metrics vault device key (%s).", tostring(reason))
		_refused, _device_reason = true, "the Keychain refused the device key (" .. tostring(reason) .. ")"
		callback(false, _device_reason)
	end)
end

--- Answers every request the provision in flight gathered. One whose follow-up
--- raises does not keep the others waiting.
local function settle_provision(ok, reason)
	local waiting = _provisioning
	_provisioning = nil
	for _, callback in ipairs(waiting) do
		local called, failure = xpcall(callback, debug.traceback, ok, reason)
		if not called then Logger.error(LOG, "What follows the device key failed: %s.", tostring(failure)) end
	end
end

--- Ensures this device has its key in the Keychain before create() or
--- unlock_with_recovery(); the callback receives (ok, reason). The Keychain is
--- asked first, and a refusal is never taken for an absent key. A request made
--- while another waits for the Keychain shares its answer: each would store its
--- own key, and the last one would orphan the vault wrapped by the first.
--- @param callback function
--- @param asked boolean Whether a person asked for it.
function M.provision(callback, asked)
	if _device_key then return callback(true) end
	if _refused and not asked then return callback(false, _device_reason) end
	if _provisioning then
		_provisioning[#_provisioning + 1] = callback
		return
	end
	_provisioning = { callback }
	if _device_key == false then return store_fresh_key(settle_provision) end
	ask_keychain(function()
		if _device_key then return settle_provision(true) end
		if _device_key == false then return store_fresh_key(settle_provision) end
		settle_provision(false, _device_reason)
	end, asked)
end

--- The open keyring, or nil before open().
function M.keyring() return _keyring end

--- Replaces the Keychain port and the support folder (test seam).
function M._set_keychain_for_test(port, support_folder)
	_keychain_override, _support_folder_override = port, support_folder
end

--- Forgets the keyring and the cached key (test seam: open() is once per process).
function M._reset_for_test()
	_keyring, _device_key, _device_reason, _refused, _provisioning = nil, nil, Keyring.PENDING, false, nil
end

return M

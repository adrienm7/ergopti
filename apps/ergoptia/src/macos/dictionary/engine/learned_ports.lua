--- dictionary/engine/learned_ports.lua

--- ==============================================================================
--- MODULE: Learned Words, Ports (macOS)
--- DESCRIPTION:
--- Where macOS keeps the words the user types often: a sealed file in the support folder
--- of the app, whose key lives in the Keychain. A Keychain that refuses leaves the words
--- in memory: they last until the driver stops.
--- ==============================================================================

local M = {}

local Aes = require("core.crypto.aes_cbc")
local Codec = require("metrics.engine.privacy.vault_codec")
local Crypto = require("core.crypto.crypto")
local File = require("dictionary.engine.learned_file")
local FileSystem = require("core.fs.adapters.file_system")
local Random = require("core.crypto.engine.random_source")
local Timers = require("core.events.timer_scheduler")

local MS_PER_SEC = 1000
local SEC_PER_DAY = 86400
-- The Keychain entry's reference, as token_crypto.lua names it.
local KEYCHAIN_PREFIX = "keychain:"

--- Reads a whole file: its text, nil when absent, or false and a reason.
local function read_text(path)
	local text, status, detail = FileSystem.read_with_status(path)
	if status == "ok" then return text end
	-- The adapter calls a missing folder an error; before the first words it does not exist
	if status == "absent" or FileSystem.directory_status(path:match("^(.*)/")) == "absent" then return nil end
	return false, tostring(detail)
end

--- The key in the Keychain.
--- @param keychain table ai/engine/api/token_crypto.
--- @param entry string The entry's id.
--- @return table key { get, put } of learned_file.lua
function M.key_store(keychain, entry)
	return {
		get = function(callback)
			keychain.decrypt_async(KEYCHAIN_PREFIX .. entry, function(ok, hex, reason)
				local key = ok and Codec.from_hex(hex) or nil
				if key then return callback(key) end
				if reason == "absent" then return callback(nil) end
				callback(false, "the Keychain refused the key (" .. tostring(reason) .. ")")
			end)
		end,
		put = function(key, callback)
			keychain.encrypt_async(entry, Codec.to_hex(key), function(ok, _, reason) callback(ok == true, reason) end)
		end,
	}
end

--- The sealed file of this computer.
--- @param names table constants.toml [learned].
--- @return table learned_file.lua's file
local function sealed_file(names)
	local folder = assert(os.getenv("HOME"), "the learned words need HOME")
		.. "/" .. require("core.fs.engine.app_dirs").macos.support_relative
	local path = folder .. "/" .. names.file
	return File.new({
		read = function() return read_text(path) end,
		write = function(text)
			return require("settings.engine.paths").ensure_dir(folder .. "/") == true and FileSystem.write(path, text) == true
		end,
		remove = function() return not FileSystem.exists(path) or FileSystem.delete(path) == true end,
		key = M.key_store(require("ai.engine.api.token_crypto"), names.key_entry),
		random = Random.bytes,
		digest = function(bytes) return Codec.from_hex(Crypto.sha256(bytes)) end,
		encrypt = Aes.encrypt,
		decrypt = Aes.decrypt,
	})
end

--- The ports learned_owner.lua takes on this computer.
--- @param letters table charset.lua's letters.
--- @param limits table constants.toml [learned].
--- @return table
function M.ports(letters, limits)
	return {
		letters = letters,
		limits = limits,
		file = sealed_file(limits),
		-- The day of the clock on the wall: midnight here, not in Greenwich.
		day = function()
			local now = os.date("*t")
			return os.time({ year = now.year, month = now.month, day = now.day, hour = 12 }) // SEC_PER_DAY
		end,
		after = Timers.after,
		cancel = Timers.cancel,
		save_after_sec = limits.save_after_ms / MS_PER_SEC,
	}
end

return M

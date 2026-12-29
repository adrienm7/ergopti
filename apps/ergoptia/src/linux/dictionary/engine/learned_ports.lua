--- dictionary/engine/learned_ports.lua

--- ==============================================================================
--- MODULE: Learned Words, Ports (Linux)
--- DESCRIPTION:
--- Where Linux keeps the words the user types often: a sealed file in the state folder
--- of the app, whose key lives in the Secret Service. A store this session cannot open
--- without asking for a password is not opened: the words then last until the daemon stops.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local File = require("dictionary.engine.learned_file")
local NativeCipher = require("core.network.engine.openssl_cipher")
local PrivateFile = require("core.fs.engine.private_file")
local Random = require("core.crypto.engine.random_source")
local Sha256 = require("core.crypto.crypto").sha256

local MS_PER_SEC = 1000
local SEC_PER_DAY = 86400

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

--- The key in the Secret Service, named by a reference kept in a file of its own: the
--- service gives a new name at each store.
--- @param store table ai/engine/settings/api_token_store.
--- @param reference_path string
--- @param entry string The entry's id.
--- @param timeout_ms number
--- @return table key { get, put } of learned_file.lua
function M.key_store(store, reference_path, entry, timeout_ms)
	--- Runs an action only when the store answers without a password prompt.
	local function when_open(on_open, on_refused)
		store.probe_lock_async(timeout_ms, function(state, detail)
			if state == "locked" or state == "none" then return on_refused("the key store is " .. state) end
			on_open(detail)
		end)
	end
	return {
		get = function(callback)
			local reference, reason = read_text(reference_path)
			if reference == nil then return callback(nil) end
			if not reference then return callback(false, reason) end
			reference = reference:gsub("%s+$", "")
			when_open(function()
				local tokens, reasons = store.lookup_many({ reference })
				if reasons[reference] == "absent" then return callback(nil) end
				local key = tokens[reference] and Codec.from_hex(tokens[reference])
				if not key then return callback(false, tostring(reasons[reference] or "no key in the answer")) end
				callback(key)
			end, function(refusal) callback(false, refusal) end)
		end,
		put = function(key, callback)
			when_open(function()
				store.store_async(entry, Codec.to_hex(key), timeout_ms, function(reference, reason)
					if not reference then return callback(false, tostring(reason)) end
					local kept, refusal = PrivateFile.replace(reference_path, reference .. "\n")
					callback(kept == true, refusal)
				end)
			end, function(refusal) callback(false, refusal) end)
		end,
	}
end

--- The sealed file of this computer.
--- @param names table constants.toml [learned].
--- @return table learned_file.lua's file
local function sealed_file(names)
	local state = require("settings.engine.paths").state
	local path = state(names.file)
	return File.new({
		read = function() return read_text(path) end,
		write = function(text) return PrivateFile.replace(path, text) == true end,
		remove = function()
			local removed, _, code = os.remove(path)
			return removed == true or code == 2
		end,
		key = M.key_store(require("ai.engine.settings.api_token_store"), state(names.key_reference_file), names.key_entry,
			require("core.timing.engine.timings").ms("keystats", "vault_store_timeout_ms")),
		random = Random.bytes,
		digest = function(bytes) return Codec.from_hex(Sha256(bytes)) end,
		encrypt = function(key, iv, text)
			local bytes = NativeCipher.encrypt(key, iv, text)
			return bytes and NativeCipher.encode_base64(bytes) or nil
		end,
		decrypt = function(key, iv, payload)
			local bytes = NativeCipher.decode_base64(payload)
			return bytes and NativeCipher.decrypt(key, iv, bytes) or nil
		end,
	})
end

--- The ports learned_owner.lua takes on this computer.
--- @param letters table charset.lua's letters.
--- @param limits table constants.toml [learned].
--- @return table
function M.ports(letters, limits)
	local Timers = require("core.events.timer_scheduler")
	return {
		letters = letters,
		limits = limits,
		file = sealed_file(limits),
		-- The day of the clock on the wall: midnight here, not in Greenwich.
		day = function()
			local now = os.date("*t")
			return math.floor(os.time({ year = now.year, month = now.month, day = now.day, hour = 12 }) / SEC_PER_DAY)
		end,
		after = Timers.after,
		cancel = Timers.cancel,
		save_after_sec = limits.save_after_ms / MS_PER_SEC,
	}
end

return M

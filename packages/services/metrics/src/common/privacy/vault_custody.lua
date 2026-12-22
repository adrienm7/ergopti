--- _shared/metrics/engine/privacy/vault_custody.lua

--- ==============================================================================
--- MODULE: Metrics Vault Custody (Shared)
--- DESCRIPTION:
--- What one device holds of the metrics vault: the synced vault file, its own copy
--- of that file outside the synced folder, and its wrapping key in the operating
--- system's secure store. Reads and writes them through the ports of
--- vault_keyring.lua.
---
--- FEATURES & RATIONALE:
--- 1. A synced folder is written by several machines: the last writer can drop a
---    device's line, replace the file by another vault's, or lose it. The own copy
---    is what a device heals the file from.
--- 2. A write counts only once it reads back.
--- 3. A file that exists but cannot be read is never taken for an absent one.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local File = require("metrics.engine.privacy.vault_file")
local Wrap = require("metrics.engine.privacy.vault_wrap")

--- Name under which the secure store keeps this device's wrapping key.
local DEVICE_KEY_NAME = "ergopti-metrics-vault-device"

--- This device's copy of the vault file.
--- @return table|nil file, string|nil reason Set when a copy exists but cannot be used.
function M.own_copy(ports)
	local text, reason = ports.read_copy()
	if text == nil then return nil end
	if text == false then return nil, reason or "unreadable" end
	return File.parse(text)
end

--- The vault file, or this device's copy when the file was lost or damaged.
--- A file of a later format is neither: it stays locked and untouched.
--- @return table|nil file, string|nil reason, boolean|nil lost
function M.current_file(ports)
	local text, reason = ports.read_file()
	if text == false then return nil, reason or "unreadable" end
	if text ~= nil then
		local file, parse_reason = File.parse(text)
		if file or parse_reason ~= "malformed" then return file, parse_reason end
	end
	local copy, copy_reason = M.own_copy(ports)
	if copy then return copy, nil, true end
	if copy_reason then return nil, copy_reason end
	return nil, text == nil and "absent" or "malformed"
end

--- The vault file, when it still holds the folder key `folder_id` names.
--- @return table|nil file, string|nil reason
function M.file_of(ports, folder_id)
	local file, reason = M.current_file(ports)
	if not file then return nil, reason end
	if file.folder_id ~= folder_id then return nil, "key-mismatch" end
	return file
end

--- Keeps this device's copy equal to the vault file.
function M.keep_copy(ports, text)
	if ports.read_copy() == text then return end
	local written, reason = ports.write_copy(text)
	if not written then
		ports.warn("This device's copy of the vault file could not be written (" .. tostring(reason) .. ").")
	end
end

--- Publishes a vault file; it counts only once it reads back.
--- @return boolean|nil ok, string|nil reason
function M.publish(ports, file)
	local text = File.serialize(file)
	local written, reason = ports.write_file(text)
	if not written then return nil, reason or "write-failed" end
	if ports.read_file() ~= text then return nil, "write-not-verified" end
	M.keep_copy(ports, text)
	return true
end

--- This device's wrapping key, created and stored when `create` is true.
--- @return string|nil key 32 raw bytes, string|nil reason
function M.device_key(ports, create)
	local raw, reason = ports.store_get(DEVICE_KEY_NAME)
	if type(raw) == "string" then
		if #raw ~= Codec.KEY_BYTES then return nil, "store-corrupt" end
		return raw
	end
	if reason then return nil, reason end
	if not create then return nil, "no-device-key" end
	local fresh = Wrap.random_bytes(ports, Codec.KEY_BYTES)
	if not fresh then return nil, "random-failed" end
	local stored, store_reason = ports.store_put(DEVICE_KEY_NAME, fresh)
	if not stored then return nil, store_reason or "store-failed" end
	return fresh
end

--- Adds or replaces this device's wrapped copy of a folder key in a parsed file.
--- @return boolean|nil ok, string|nil reason
function M.add_device(ports, file, folder_key)
	local wrapping, reason = M.device_key(ports, true)
	if not wrapping then return nil, reason end
	local envelope, seal_reason = Wrap.seal_key(ports, wrapping, folder_key)
	if not envelope then return nil, seal_reason end
	File.set_device(file, Codec.key_id(wrapping, ports.digest), envelope)
	return true
end

--- Opens this device's line of a parsed file.
--- @param wrapping string This device's wrapping key.
--- @return string|nil folder_key, string|nil reason
function M.open_line(ports, file, wrapping)
	local envelope = file.devices[Codec.key_id(wrapping, ports.digest)]
	if not envelope then return nil, "needs-recovery" end
	return Wrap.open_key(ports, wrapping, envelope, file.folder_id)
end

--- The folder key another vault's file holds for this device, then its former ones.
--- @return table|nil keys Array of { id, folder_key }, string|nil reason
local function keys_of(ports, file, wrapping)
	local key, reason = M.open_line(ports, file, wrapping)
	if not key then return nil, reason end
	local keys, former_key = { { file.folder_id, key } }, Wrap.former_key(ports, key)
	for _, id in ipairs(file.former_order) do
		local former, former_reason = Wrap.open_key(ports, former_key, file.former[id], id)
		if not former then return nil, former_reason end
		keys[#keys + 1] = { id, former }
	end
	return keys
end

--- Adds the former keys of this device's copy that a synced file lacks: the
--- lines of the same vault as they are, and the key of another vault this
--- device created or used before, sealed under the current one.
--- @param key string The folder key of `file`.
--- @param copy table|nil Another parsed file this device can open.
--- @return boolean|nil changed, string|nil reason
function M.keep_former(ports, file, key, copy, wrapping)
	if not copy then return false end
	local changed = false
	if copy.folder_id == file.folder_id then
		for _, id in ipairs(copy.former_order) do changed = File.add_former(file, id, copy.former[id]) or changed end
		return changed
	end
	local keys, reason = keys_of(ports, copy, wrapping)
	if not keys then return nil, reason end
	for _, entry in ipairs(keys) do
		local envelope, seal_reason = Wrap.seal_key(ports, Wrap.former_key(ports, key), entry[2])
		if not envelope then return nil, seal_reason end
		changed = File.add_former(file, entry[1], envelope) or changed
	end
	return changed
end

return M

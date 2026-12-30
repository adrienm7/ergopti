--- common/metrics/engine/transfer/vault_transfer.lua

--- ==============================================================================
--- MODULE: Metrics Vault Transfer (Shared)
--- DESCRIPTION:
--- The vault's part of a statistics transfer (transfer/transfer_file.lua): what
--- travels, and how the computer that receives it can read the transferred rows.
--- The transferred vault becomes this device's when it has none; otherwise its key
--- joins this device's vault as a former key.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local Custody = require("metrics.engine.privacy.vault_custody")
local File = require("metrics.engine.privacy.vault_file")
local Wrap = require("metrics.engine.privacy.vault_wrap")

--- The part of the vault file that travels: everything but the device lines, which
--- open nothing on another computer.
--- @param ports table The ports of vault_keyring.lua.
--- @param folder_id string Id of the open folder key.
--- @return string|nil text, string|nil reason
function M.export(ports, folder_id)
	local file, reason = Custody.file_of(ports, folder_id)
	if not file then return nil, reason end
	file.devices, file.order = {}, {}
	return File.serialize(file)
end

--- Adds a transferred folder key to the vault this device already has.
--- @return table|nil file The vault file to publish; false when it holds the key already.
--- @return string|nil reason
local function join(ports, own, transferred, key)
	local file, reason = Custody.file_of(ports, own.folder_id)
	if not file then return nil, reason end
	local wrapping, wrapping_reason = Custody.device_key(ports, true)
	if not wrapping then return nil, wrapping_reason end
	-- keep_former() reads a file this device can open: the transferred one gets its line
	local added, add_reason = Custody.add_device(ports, transferred, key)
	if not added then return nil, add_reason end
	local kept, kept_reason = Custody.keep_former(ports, file, own.folder_key, transferred, wrapping)
	if kept == nil then return nil, kept_reason end
	return kept and file
end

--- Opens the vault part of a transfer. Nothing changes on this device until adopt().
--- @param ports table The ports of vault_keyring.lua.
--- @param vault table The keyring's own state { state, folder_key, folder_id } and unlock(key, file).
--- @param text string As export() wrote it.
--- @param code string|nil As typed by the user.
--- @param key string|nil The raw folder key instead of the code, when the file was
---   opened another way (a backup's password).
--- @return table|nil transfer {
---   open_text = function(envelope) -> string|nil, reason: what seal_text() sealed there,
---   adopt = function() -> boolean|nil, reason: makes the transferred rows readable here }
--- @return string|nil reason
function M.open(ports, vault, text, code, key)
	local file, reason = File.parse(text)
	-- The vault text travels in the transfer file: unreadable, it is that file that is damaged
	if not file then return nil, reason == "malformed" and "damaged" or reason end
	if key and Codec.key_id(key, ports.digest) ~= file.folder_id then return nil, "damaged" end
	if not key then
		key, reason = Wrap.recover(ports, file, code)
		if not key then return nil, reason end
	end
	local transfer = {}

	function transfer.open_text(envelope) return Wrap.open_text(ports, key, envelope) end

	function transfer.adopt()
		if vault.state == "locked" then return nil, "locked" end
		local target, target_key = file, key
		if vault.state == "unlocked" then
			local joined, join_reason = join(ports, vault, file, key)
			if joined == nil then return nil, join_reason end
			if joined == false then return true end
			target, target_key = joined, vault.folder_key
		else
			local added, add_reason = Custody.add_device(ports, file, key)
			if not added then return nil, add_reason end
		end
		local published, publish_reason = Custody.publish(ports, target)
		if not published then return nil, publish_reason end
		vault.unlock(target_key, target)
		return true
	end

	return transfer
end

return M

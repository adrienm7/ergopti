--- common/metrics/engine/privacy/vault_keyring.lua

--- ==============================================================================
--- MODULE: Metrics Vault Keyring (Shared)
--- DESCRIPTION:
--- Owns the keys of the metrics vault (option « Coffre + code ») for the three
--- drivers: one random folder key that seals every version 2 envelope of the
--- ledger, a copy of it wrapped by a key derived from the recovery code, and one
--- copy per device wrapped by that device's own random key, which only the
--- operating system's secure store holds. The wrapped copies live in one text
--- file next to data.sql (vault.key), so a synced folder carries them with the
--- ledger while no secret ever leaves a machine unwrapped.
---
--- FEATURES & RATIONALE:
--- 1. This module holds the open keys and decides; the file's text is
---    vault_file.lua's, the wrapping of keys vault_wrap.lua's, what this device
---    keeps vault_custody.lua's and the transfer vault_transfer.lua's.
--- 2. A vault file that cannot be opened on this device leaves the keyring
---    locked, with its reason. Nothing is ever lost for that: the cipher goes on
---    in clear, and the stored rows are sealed once the vault opens. Only an
---    answer still awaited (PENDING) makes the driver wait.
--- 3. The vault file is the only holder of the folder key, and a synced folder
---    is written by several machines: the last writer can drop a device's line,
---    replace the file by another vault's, or lose it. Every device therefore
---    keeps its own copy of the last file it opened, outside the synced folder,
---    and heals from it: a lost file comes back, a dropped device line is
---    added again, and a write counts only once it reads back.
--- 4. Two devices that each created a vault before they synced hold two folder
---    keys. The one that then enters the surviving vault's code keeps its own
---    key as a `former` line, sealed under the surviving folder key, so rows
---    sealed under either key stay readable on every device.
--- 5. Values are sealed under a random IV. The version 1 IV, a hash of the row
---    id, repeats when a row is written again with another text, which shows in
---    CBC how much of their beginning two texts share.
--- 6. Pure: the random source, the AES primitive, the secure store and the
---    files are ports, so the macOS, Linux and Windows drivers share one policy
---    and a test drives every branch in memory.
--- ==============================================================================

local Codec = require("metrics.engine.privacy.vault_codec")
local Custody = require("metrics.engine.privacy.vault_custody")
local File = require("metrics.engine.privacy.vault_file")
local Transfer = require("metrics.engine.transfer.vault_transfer")
local Wrap = require("metrics.engine.privacy.vault_wrap")

local M = {}

--- Name of the vault file, next to data.sql.
M.FILE_NAME = require("metrics.engine.privacy.vault_data").file.name

--- Why the vault is locked while the system's key store has not answered yet.
M.PENDING = "store-pending"

--- Why it is locked when only its recovery code can open it here.
M.NEEDS_RECOVERY = "needs-recovery"





-- ========================
-- ========================
-- ======= 1/ State =======
-- ========================
-- ========================

--- The open keys of one driver: { state, reason, folder_key, folder_id, known },
--- where known maps the id of every folder key this device opened to
--- { key_hex, mac_key }. state is nil before load().

local function learn(ports, vault, key)
	vault.known[Codec.key_id(key, ports.digest)] = { key_hex = Codec.to_hex(key), mac_key = Codec.mac_key(key, ports.digest) }
end

--- Takes the folder key and every former key its file carries.
local function unlock(ports, vault, key, file)
	vault.folder_key, vault.folder_id, vault.known = key, Codec.key_id(key, ports.digest), {}
	learn(ports, vault, key)
	for _, id in ipairs(file.former_order) do
		local former, reason = Wrap.open_key(ports, Wrap.former_key(ports, key), file.former[id], id)
		if former then
			learn(ports, vault, former)
		else
			ports.warn("The former folder key " .. id .. " could not be opened (" .. tostring(reason) .. ").")
		end
	end
	vault.state = "unlocked"
	vault.reason = nil
end

--- Forgets every key.
--- @param state string "absent" or "locked"
local function lock(vault, state, reason)
	vault.folder_key, vault.folder_id, vault.known = nil, nil, {}
	vault.state, vault.reason = state, reason
	return state, reason
end





-- ==========================
-- ==========================
-- ======= 2/ Opening =======
-- ==========================
-- ==========================

--- The folder key of the vault file for this device, or of its own copy when the
--- file lost this device's line, which is then put back.
--- @return string|nil key, string|nil reason, boolean|nil healed
local function open_own_line(ports, file, copy, wrapping)
	local key, reason = Custody.open_line(ports, file, wrapping)
	if key then return key end
	if not copy or copy.folder_id ~= file.folder_id then return nil, reason end
	key = Custody.open_line(ports, copy, wrapping)
	if not key then return nil, reason end
	local id = Codec.key_id(wrapping, ports.digest)
	File.set_device(file, id, copy.devices[id])
	return key, nil, true
end

--- Writes back what a sync lost.
local function heal(ports, file)
	local published, reason = Custody.publish(ports, file)
	ports.warn(published and "The vault file had lost entries of this device; they were restored from its copy."
		or "The vault file could not be healed (" .. tostring(reason) .. ").")
end

--- Learns the keys of this device's copy. Another vault took this one's place in
--- the synced folder: the rows this device sealed before stay readable here until
--- the code is entered.
local function learn_own_copy(ports, vault, copy, wrapping)
	if not copy then return end
	-- A copy this device's key does not open teaches nothing.
	for _, entry in ipairs(Custody.keys_of(ports, copy, wrapping) or {}) do learn(ports, vault, entry[2]) end
end

--- Reads the vault file, opens it with this device's key when it can and heals what
--- a sync lost from this device's copy.
--- @return string state "absent", "locked" or "unlocked"
--- @return string|nil reason Why the vault stays locked.
local function load(ports, vault)
	local file, reason, lost = Custody.current_file(ports)
	if not file and reason == "absent" then return (lock(vault, "absent")) end
	if not file then return lock(vault, "locked", reason) end
	local wrapping, store_reason = Custody.device_key(ports, false)
	-- A device that never held a copy opens the vault with the code.
	if store_reason == "no-device-key" then store_reason = M.NEEDS_RECOVERY end
	if not wrapping then return lock(vault, "locked", store_reason) end
	local copy, copy_reason = Custody.own_copy(ports)
	if copy_reason then ports.warn("This device's copy of the vault file is unusable (" .. copy_reason .. ").") end
	local key, open_reason, healed = open_own_line(ports, file, copy, wrapping)
	if not key then
		lock(vault, "locked", open_reason)
		learn_own_copy(ports, vault, copy, wrapping)
		return vault.state, vault.reason
	end
	local added, former_reason = Custody.keep_former(ports, file, key, copy, wrapping)
	if added == nil then
		ports.warn("The former vault of this device could not be carried over (" .. tostring(former_reason) .. ").")
	end
	unlock(ports, vault, key, file)
	if lost or healed or added then
		heal(ports, file)
	elseif added ~= nil then
		-- A copy whose key could not be carried over is the last trace of
		-- that key: it is never overwritten.
		Custody.keep_copy(ports, File.serialize(file))
	end
	return vault.state
end

--- Why no vault can be created here, or nil when there is none yet.
local function creation_refusal(ports)
	local existing, read_reason = ports.read_file()
	if existing == false then return read_reason or "unreadable" end
	if existing ~= nil then return "exists" end
	local copy, copy_reason = Custody.own_copy(ports)
	if copy or copy_reason then return copy_reason or "exists" end
	return nil
end

--- Creates a vault: a folder key, its recovery wrapping and this device's copy.
--- @return string|nil code The recovery code to show once, or nil.
--- @return string|nil reason
local function create(ports, vault)
	local refusal = creation_refusal(ports)
	if refusal then return nil, refusal end
	local key = Wrap.random_bytes(ports, Codec.KEY_BYTES)
	if not key then return nil, "random-failed" end
	local recovery, code = Wrap.new_recovery(ports, key)
	if not recovery then return nil, code end
	local file = File.new(Codec.key_id(key, ports.digest), recovery)
	local added, reason = Custody.add_device(ports, file, key)
	if not added then return nil, reason end
	local published, publish_reason = Custody.publish(ports, file)
	if not published then return nil, publish_reason end
	unlock(ports, vault, key, file)
	return code
end

--- This device's copy, when it may hold the key of another vault.
--- @return table|nil copy, string|nil reason Set when the copy may hold one but cannot be read.
local function former_copy(ports, wrapping)
	local copy, reason = Custody.own_copy(ports)
	-- A damaged copy holds nothing any more.
	if reason and reason ~= "malformed" then return nil, reason end
	-- Without this device's key the copy opens nothing any more: its other
	-- vault, if any, was already lost with that key.
	if copy and not copy.devices[Codec.key_id(wrapping, ports.digest)] then return nil end
	return copy
end

--- Opens the vault with a recovery code and adds this device's copy.
--- @param code string As typed by the user.
--- @return boolean|nil ok, string|nil reason
local function unlock_with_recovery(ports, vault, code)
	local file, reason = Custody.current_file(ports)
	if not file then return nil, reason end
	local key, recover_reason = Wrap.recover(ports, file, code)
	if not key then return nil, recover_reason end
	local wrapping, wrapping_reason = Custody.device_key(ports, true)
	if not wrapping then return nil, wrapping_reason end
	local copy, copy_reason = former_copy(ports, wrapping)
	if copy_reason then return nil, copy_reason end
	local kept, kept_reason = Custody.keep_former(ports, file, key, copy, wrapping)
	if kept == nil then return nil, kept_reason end
	local added, add_reason = Custody.add_device(ports, file, key)
	if not added then return nil, add_reason end
	local published, publish_reason = Custody.publish(ports, file)
	if not published then return nil, publish_reason end
	unlock(ports, vault, key, file)
	return true
end

--- Replaces the recovery wrapping: the previous code stops opening the vault.
--- @return string|nil code The new recovery code to show once.
--- @return string|nil reason
local function renew_recovery(ports, vault)
	local file, reason = Custody.file_of(ports, vault.folder_id)
	if not file then return nil, reason end
	local recovery, code = Wrap.new_recovery(ports, vault.folder_key)
	if not recovery then return nil, code end
	file.recovery = recovery
	local published, publish_reason = Custody.publish(ports, file)
	if not published then return nil, publish_reason end
	return code
end





-- ==========================
-- ==========================
-- ======= 3/ Keyring =======
-- ==========================
-- ==========================

--- Builds one driver's keyring.
--- @param ports table {
---   digest = function(raw) -> 32 raw bytes (sha256),
---   random = function(count) -> count raw bytes from the OS random source, or nil,
---   aes_encrypt = function(key_hex, iv_hex, text) -> base64 or nil,
---   aes_decrypt = function(key_hex, iv_hex, base64) -> text or nil,
---   store_get = function(name) -> raw|nil, reason|nil: nil, nil when absent,
---   store_put = function(name, raw) -> true|nil, reason,
---   read_file = function() -> text|nil|false, reason: nil when the vault file
---     is absent, false and a reason when it exists but cannot be read,
---   write_file = function(text) -> true|nil, reason: durable atomic replacement,
---   read_copy = function() -> text|nil|false, reason: this device's own copy of
---     the vault file, outside the synced folder, with read_file's convention,
---   write_copy = function(text) -> true|nil, reason,
---   warn = function(message): reports what the keyring healed or could not copy }
--- @return table keyring
function M.new(ports)
	assert(type(ports) == "table", "a vault keyring needs its ports")
	for _, name in ipairs({ "digest", "random", "aes_encrypt", "aes_decrypt", "store_get", "store_put",
		"read_file", "write_file", "read_copy", "write_copy", "warn" }) do
		assert(type(ports[name]) == "function", "a vault keyring needs the port " .. name)
	end
	local vault = { known = {} }
	function vault.unlock(key, file) unlock(ports, vault, key, file) end
	--- Runs a command only an open vault can serve.
	local function unlocked(command)
		return function(...)
			if vault.state ~= "unlocked" then return nil, "locked" end
			return command(...)
		end
	end

	local keyring = {
		load = function() return load(ports, vault) end,
		create = function() return create(ports, vault) end,
		unlock_with_recovery = function(code) return unlock_with_recovery(ports, vault, code) end,
		renew_recovery = unlocked(function() return renew_recovery(ports, vault) end),
		--- Vault part of a transfer to another computer, and its reading there.
		transfer_vault = unlocked(function() return Transfer.export(ports, vault.folder_id) end),
		open_transfer = function(text, code, key) return Transfer.open(ports, vault, text, code, key) end,
		--- Seals one short text under the folder key.
		seal_text = unlocked(function(text) return Wrap.seal_text(ports, vault.folder_key, text) end),
		--- A fresh random IV for one value; nil when the random source failed.
		random_iv = function() return Wrap.random_iv(ports) end,
	}

	--- @return string|nil state, string|nil reason
	function keyring.state() return vault.state, vault.reason end

	--- The folder key and its id, while unlocked.
	--- @return string|nil key_hex, string|nil key_id, string|nil mac_key
	function keyring.active()
		if vault.state ~= "unlocked" then return nil end
		local entry = vault.known[vault.folder_id]
		return entry.key_hex, vault.folder_id, entry.mac_key
	end

	--- The MAC key of a folder key this device opened; nil for an unknown id.
	function keyring.mac_key_for(id) return vault.known[id] and vault.known[id].mac_key end

	--- The AES key of a folder key this device opened; nil for an unknown id.
	function keyring.key_hex_for(id) return vault.known[id] and vault.known[id].key_hex end

	--- The ids of every folder key this device opened, as one comparable text: a row
	--- that could not be read is worth another look only when this changes.
	--- @return string
	function keyring.known_ids()
		return table.concat(require("core.text.engine.table_util").sorted_keys(vault.known), ",")
	end

	return keyring
end

return M

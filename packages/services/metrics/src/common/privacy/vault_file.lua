--- common/metrics/engine/privacy/vault_file.lua

--- ==============================================================================
--- MODULE: Metrics Vault File (Shared)
--- DESCRIPTION:
--- The text of vault.key: the id of the folder key it holds, that key wrapped by
--- the recovery code, one wrapped copy per device, and the keys of former vaults.
--- Pure: vault_keyring.lua reads and writes it through its ports.
---
--- FEATURES & RATIONALE:
--- 1. A cut or unknown line refuses the whole file: publishing it again would
---    make the loss of a recovery code permanent.
--- 2. A later format names a new first line, and is left untouched.
--- ==============================================================================

local M = {}

local Codec = require("metrics.engine.privacy.vault_codec")
local Data = require("metrics.engine.privacy.vault_data")

--- First line of a vault file. A later format names a new header.
local HEADER = Data.file.header

--- Highest derivation count a file may ask for: a damaged or hostile synced file
--- must not freeze the driver for hours in a derivation.
local MAX_RECOVERY_ITERATIONS = Data.recovery.max_iterations

--- Bytes of a recovery wrapping's salt.
M.SALT_BYTES = Data.recovery.salt_bytes

--- A file that holds one folder key and no device yet.
--- @param folder_id string Id of the folder key.
--- @param recovery table { salt, iterations, envelope } of vault_wrap.lua.
--- @return table file As parse() returns it.
function M.new(folder_id, recovery)
	return { folder_id = folder_id, recovery = recovery, devices = {}, order = {}, former = {}, former_order = {} }
end

--- Adds or replaces the wrapped copy of one device.
function M.set_device(file, id, envelope)
	if not file.devices[id] then file.order[#file.order + 1] = id end
	file.devices[id] = envelope
end

--- Adds a former folder key the file lacks.
--- @return boolean added
function M.add_former(file, id, envelope)
	if id == file.folder_id or file.former[id] then return false end
	file.former[id] = envelope
	file.former_order[#file.former_order + 1] = id
	return true
end

local function is_key_id(id) return #id == Codec.KEY_ID_HEX_LENGTH end

--- What each kind of line adds to the file; false refuses the line.
local READERS = {
	folder = function(file, value)
		if file.folder_id or not value:match("^%x+$") or not is_key_id(value) then return false end
		file.folder_id = value
	end,
	recovery = function(file, value)
		local salt, iterations, envelope = value:match("^(%x+):(%d+):(.+)$")
		if file.recovery or not salt or #salt ~= M.SALT_BYTES * 2 or not Codec.fields(envelope) then return false end
		file.recovery = { salt = salt, iterations = tonumber(iterations), envelope = envelope }
	end,
	device = function(file, value)
		local id, envelope = value:match("^(%x+):(.+)$")
		if not id or not is_key_id(id) or not Codec.fields(envelope) or file.devices[id] then return false end
		M.set_device(file, id, envelope)
	end,
	former = function(file, value)
		local id, envelope = value:match("^(%x+):(.+)$")
		if not id or not is_key_id(id) or not Codec.fields(envelope) or file.former[id] then return false end
		file.former[id] = envelope
		file.former_order[#file.former_order + 1] = id
	end,
}

--- Whether the lines read make a whole file.
local function is_complete(file)
	return file.folder_id and file.recovery and file.recovery.iterations >= 1
		and file.recovery.iterations <= MAX_RECOVERY_ITERATIONS
end

--- Parses a vault file.
--- @param text string
--- @return table|nil file { folder_id, recovery = { salt, iterations, envelope },
---   devices = { [id] = envelope }, order = { id }, former = { [id] = envelope }, former_order = { id } }
--- @return string|nil reason "malformed" or "unknown-format"
function M.parse(text)
	if type(text) ~= "string" or text == "" then return nil, "malformed" end
	local file, header = M.new(nil, nil), nil
	for line in (text:gsub("\r\n", "\n") .. "\n"):gmatch("([^\n]*)\n") do
		if line ~= "" and not header then
			header = line
			if header ~= HEADER then return nil, "unknown-format" end
		elseif line ~= "" then
			local kind, value = line:match("^(%l+):(.+)$")
			if not READERS[kind] or READERS[kind](file, value) == false then return nil, "malformed" end
		end
	end
	if not header then return nil, "unknown-format" end
	if not is_complete(file) then return nil, "malformed" end
	return file
end

--- Serializes a vault file; device and former lines keep their first-seen order.
--- @param file table As returned by parse().
--- @return string text
function M.serialize(file)
	local lines = {
		HEADER,
		"folder:" .. file.folder_id,
		table.concat({ "recovery", file.recovery.salt, tostring(file.recovery.iterations), file.recovery.envelope }, ":"),
	}
	for _, id in ipairs(file.order) do lines[#lines + 1] = "device:" .. id .. ":" .. file.devices[id] end
	for _, id in ipairs(file.former_order) do lines[#lines + 1] = "former:" .. id .. ":" .. file.former[id] end
	return table.concat(lines, "\n") .. "\n"
end

--- Where the vault file of a metrics folder stands.
--- @param metrics_dir string The metrics folder: the file lives at its root.
--- @return string path
function M.path_in(metrics_dir)
	assert(type(metrics_dir) == "string" and metrics_dir ~= "", "the metrics vault needs its folder")
	return (metrics_dir:gsub("/+$", "")) .. "/" .. Data.file.name
end

return M

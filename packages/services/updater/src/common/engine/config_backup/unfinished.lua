--- common/updater/engine/config_backup/unfinished.lua

--- ==============================================================================
--- MODULE: Unfinished Restore (Shared)
--- DESCRIPTION:
--- Writes the files of a restore so that they end up all new or all old. A power cut or a
--- full disk between two files would otherwise leave settings that fit neither. Used by
--- updater/engine/config_backup/core.lua, whose Windows mirror is
--- windows/updater/engine/config_backup_unfinished.ahk.
---
--- FEATURES & RATIONALE:
--- 1. A marker beside the backups stands while the files are written: which backup holds
---    what is replaced, and which files did not exist. It goes away with the last file.
--- 2. A write that fails undoes the others at once. A program that stopped finds the marker
---    at its next start, before it reads its settings, and undoes them there.
--- 3. A marker that cannot go away undoes the restore too: left behind, it would undo it at
---    the next start, once people work with it.
--- ==============================================================================

local NativePath = require("core.fs.engine.native_path")

local M = {}

M.SCHEMA_VERSION = 1

--- Where one file of a backup lives, as text for the logs.
local function described(destination)
	return type(destination) == "table" and destination.id or destination
end

--- Names one file of a backup.
local function identity(file) return file.root .. "\0" .. file.path end

--- Writes one file and reads it back.
--- @return boolean|nil written
--- @return string|nil error
local function publish(ports, file, content)
	local io_port = ports.io
	local destination = ports.target(file.root, file.path)
	if type(destination) == "table" then
		-- A native port: written back, and read back, through its owner.
		local written, write_err = destination.port.replace(content)
		if written and destination.port.read() ~= content then
			return false, "the native store does not hold the restored value"
		end
		return written, write_err
	end
	local written, write_err = io_port.make_dir(NativePath.dirname(destination) or destination)
	if written then written, write_err = io_port.replace(destination, content) end
	-- POSIX renames by name and neither OS denies a same-user process the
	-- staging name, so a swap before the rename cannot be refused. Reading
	-- the file back is what keeps a substituted file from reporting success.
	if written and io_port.read(destination) ~= content then
		return false, "the published file does not hold the restored bytes"
	end
	return written, write_err
end

--- What a file of the configuration holds now.
local function current(ports, file)
	local io_port = ports.io
	local destination = ports.target(file.root, file.path)
	if type(destination) == "table" then return (destination.port.read()) end
	return (io_port.read(destination))
end

--- Removes a file the restore added.
local function withdraw(ports, file)
	local io_port = ports.io
	local destination = ports.target(file.root, file.path)
	if type(destination) == "table" then return destination.port.remove() end
	local _, status = io_port.read(destination)
	if status == "absent" then return true end
	return io_port.remove(destination)
end

--- Puts back what a restore replaced, and removes what it added.
--- @param ports table Those of M.new.
--- @param pre table The backup of what was replaced.
--- @param added table { { root, path } }
--- @return boolean undone
local function undo(ports, pre, added)
	local io_port = ports.io
	local copies = {}
	for index, file in ipairs(pre.files) do
		local content, status = io_port.read((pre.path .. "/" .. file.root .. "/" .. file.path))
		if content == nil then
			ports.logger.error(ports.log, "The restore could not be undone: %s/%s is not in %s (%s).",
				file.root, file.path, pre.path, tostring(status))
			return false
		end
		copies[index] = content
	end
	local whole = true
	local function step(file, done, detail)
		if done then return end
		whole = false
		ports.logger.error(ports.log, "The restore could not be undone for %s: %s; what it replaced is in %s.",
			described(ports.target(file.root, file.path)), tostring(detail), pre.path)
	end
	for index, file in ipairs(pre.files) do
		-- The file that refused the restore refuses this too, and still holds what it held
		if current(ports, file) ~= copies[index] then step(file, publish(ports, file, copies[index])) end
	end
	for _, file in ipairs(added) do step(file, withdraw(ports, file)) end
	if not whole then return false end
	local removed, detail = io_port.remove(ports.marker)
	if not removed then
		ports.logger.error(ports.log, "The marker of an undone restore stays: %s.", tostring(detail))
		return false
	end
	ports.logger.info(ports.log, "The restore is undone; the settings are those of %s.", pre.path)
	return true
end

--- @param ports table {
---   io, json, logger, log: those of core.lua,
---   target = function(root, path) -> path, native root or nil,
---   load = function(id) -> record|nil, reason: one backup,
---   folder = the folder of the backups, marker = the path of the marker }
--- @return table { write_back, recover }
function M.new(ports)
	local io_port, Logger, LOG = ports.io, ports.logger, ports.log
	local owner = {}

	--- Writes the copies of a backup over the current configuration, all or none.
	--- @param files table { { root, path } }
	--- @param copies table Their contents, in the same order.
	--- @param pre table The backup of what is replaced.
	--- @return boolean written
	function owner.write_back(files, copies, pre)
		local replaced, added = {}, {}
		for _, file in ipairs(pre.files) do replaced[identity(file)] = true end
		for _, file in ipairs(files) do
			if not replaced[identity(file)] then added[#added + 1] = { root = file.root, path = file.path } end
		end
		local text = ports.json.encode({ schema_version = M.SCHEMA_VERSION, pre = pre.id, added = added })
		local marked, mark_err = io_port.replace(ports.marker, text)
		if marked and io_port.read(ports.marker) ~= text then marked, mark_err = false, "it does not read back" end
		if not marked then
			Logger.error(LOG, "Restore refused: its marker cannot be written: %s.", tostring(mark_err))
			return false
		end
		for index, file in ipairs(files) do
			local written, write_err = publish(ports, file, copies[index])
			if not written then
				Logger.error(LOG, "Restore failed writing %s: %s; the replaced configuration is in %s.",
					described(ports.target(file.root, file.path)), tostring(write_err), pre.path)
				undo(ports, pre, added)
				return false
			end
		end
		local removed, remove_err = io_port.remove(ports.marker)
		if not removed then
			Logger.error(LOG, "Restore failed: its marker stays: %s.", tostring(remove_err))
			undo(ports, pre, added)
			return false
		end
		return true
	end

	--- Undoes a restore the program did not finish. Called at the start, before the settings
	--- are read.
	--- @return boolean undone False when there is nothing to undo or it failed (logged).
	function owner.recover()
		local text, status = io_port.read(ports.marker)
		if text == nil and status == "absent" then return false end
		Logger.start(LOG, "A restore was cut; putting the replaced settings back…")
		local decoded = text and ports.json.decode(text) or nil
		local pre, reason
		if type(decoded) == "table" and decoded.schema_version == M.SCHEMA_VERSION and type(decoded.added) == "table" then
			pre, reason = ports.load(decoded.pre)
		end
		if not pre then
			Logger.error(LOG, "The cut restore cannot be undone: %s.", tostring(reason or status or "its marker is unreadable"))
			return false
		end
		for _, file in ipairs(decoded.added) do
			if type(file) ~= "table" or not ports.target(file.root, file.path) then
				Logger.error(LOG, "The cut restore cannot be undone: its marker names a file outside the configuration.")
				return false
			end
		end
		if not undo(ports, pre, decoded.added) then return false end
		Logger.success(LOG, "The settings from before the cut restore are back.")
		return true
	end

	return owner
end

return M

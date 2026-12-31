--- core/lifecycle/engine/reload/restart_pause.lua

--- ==============================================================================
--- MODULE: Restart Pause Handoff
--- DESCRIPTION:
--- Preserves the live pause across complete Linux restarts, including systemd
--- which does not inherit new launcher arguments. The bootstrap sidecar stays
--- put when the configuration editor changes the user's configuration directory.
--- The script chords that answer during that pause travel in a file beside it: an
--- older build reads the record alone, and would refuse one it does not know.
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.shim")
local LOG = "restart_pause"
local Files = require("core.fs.adapters.file_system")
local Storage = require("core.fs.adapters.storage")
local Shell = require("core.process.adapters.shell_runner")
local Writer = require("core.text.engine.toml_codec.writer")
local Native = require("luv")
local NativePath = require("core.fs.engine.native_path")
local SystemCommands = require("core.process.engine.system_commands")
local sequence = 0

local function marker_path()
	return Storage.path() .. ".restart-pause"
end

--- The file of the script chords that answer during the carried pause.
local function chords_path()
	return marker_path() .. "-chords"
end

--- Removes the chords file.
--- @return boolean gone
local function drop_chords()
	local ok, removed = pcall(function()
		local path = chords_path()
		local _, status = Files.read_with_status(path)
		return status == "absent" or Files.delete(path) == true
	end)
	return ok and removed == true
end

--- Writes the chords file, over what an earlier attempt left.
--- @param chords string
--- @return boolean written
local function write_chords(chords)
	local ok, written = pcall(function()
		return drop_chords() and Files.write_if_unchanged(chords_path(), chords, { status = "absent" })
	end)
	return ok and written == true
end

local function source_owner(path, content)
	return { path = path, content = content,
		files = { read_with_status = Files.read_with_status, delete = Files.delete } }
end

--- Removes one exact record.
local function retire(lease)
	local ok, removed = pcall(Writer.remove_if_unchanged, lease.path, lease.files,
		{ status = "ok", content = lease.content })
	return ok and removed == true
end

--- Retires only the image admitted by this restart attempt.
--- @param lease table The preparation receipt.
--- @return boolean retired
function M.rollback(lease)
	-- Nothing reads the chords without the record.
	if not drop_chords() then Logger.warn(LOG, "The script chords of a refused restart could not be removed.") end
	return retire(lease)
end

--- Publishes a one-shot, explicit live pause state before restart dispatch.
--- A pending handoff belongs to a startup that has not applied it yet; refuse
--- another restart rather than erase that request or silently resume it.
--- @param paused boolean The current controller state.
--- @param chords string|nil The script chords that answer during this pause.
--- @return table|nil lease
--- @return string|nil detail
function M.prepare(paused, chords)
	if type(paused) ~= "boolean" then return nil, "restart pause must be a boolean" end
	local ok, path = pcall(marker_path)
	if not ok then return nil, tostring(path) end
	local read, _, status = pcall(Files.read_with_status, path)
	if not read or status ~= "absent" then return nil, "restart pause handoff is pending or unreadable" end
	local parent = NativePath.dirname(path)
	local made, acknowledged = pcall(Shell.run, SystemCommands.path("mkdir") .. " -p -- " .. Shell.quote(parent) .. " 2>/dev/null")
	if not made or acknowledged ~= true then return nil, "restart pause directory could not be prepared" end
	local settled
	if chords == nil then settled = drop_chords() else settled = write_chords(chords) end
	if not settled then
		drop_chords()
		Logger.error(LOG, "The script chords of this pause could not be written.")
		return nil, "chords unwritten"
	end
	sequence = sequence + 1
	local content = string.format("ERGOPTI_RESTART_PAUSE_V1\npaused=%s\nowner=%d:%.0f:%d\n",
		tostring(paused), Native.os_getpid(), Native.hrtime(), sequence)
	local lease = source_owner(path, content)
	local published, result = pcall(Files.write_if_unchanged, path, content, { status = "absent" })
	if published and result == true then return lease end
	M.rollback(lease)
	return nil, "restart pause publication was not acknowledged"
end

--- Reads the pending record.
--- @return boolean|nil paused Nil without a usable record.
--- @return string|nil problem Why a record that exists cannot be used.
--- @return function|nil drop Removes the record; answers whether it is gone.
local function pending_record()
	local located, path = pcall(marker_path)
	if not located then return nil, tostring(path) end
	local read, content, status = pcall(Files.read_with_status, path)
	if read and status == "absent" then return nil end
	if not read or status ~= "ok" then
		return nil, "the record is unreadable", function()
			local ok, removed = pcall(Files.delete, path)
			return ok and removed == true
		end
	end
	local lease = source_owner(path, content)
	local function drop() return retire(lease) end
	local paused = type(content) == "string"
		and content:match("^ERGOPTI_RESTART_PAUSE_V1\npaused=(%a+)\nowner=%d+:%d+:%d+\n$")
	if paused ~= "true" and paused ~= "false" then return nil, "the record is damaged", drop end
	return paused == "true", nil, drop
end

--- Takes the chords that answer during the carried pause. Without them the pause
--- is still restored and the configured chords answer.
--- @return string|nil text
local function carried_chords()
	local ok, text, status = pcall(function() return Files.read_with_status(chords_path()) end)
	if ok and status == "absent" then return nil end
	if not drop_chords() then Logger.warn(LOG, "The script chords of the restart could not be removed.") end
	if ok and status == "ok" then return text end
	Logger.error(LOG, "The script chords of the pause before the restart are unreadable: the configured chords answer.")
	return nil
end

--- Pauses the controller, or leaves it awake when its owners refuse.
--- @param controller table
--- @return boolean paused
local function pause(controller)
	local asked, paused = pcall(function()
		return controller.toggle_pause() == true and controller.is_paused() == true
	end)
	if asked and paused then return true end
	Logger.error(LOG, "The pause before the restart was refused (%s): the driver starts awake.", tostring(paused))
	-- A refused listener leaves the controller paused over owners that still run.
	local woken, awake = pcall(function() return controller.is_paused() == false or controller.toggle_pause() == true end)
	if not woken or awake ~= true then
		Logger.error(LOG, "The refused pause could not be undone: %s.", tostring(awake))
	end
	return false
end

--- Applies the pause a restart carried, through the normal transition, before
--- capture. The record is removed first: one that stays would pause every later
--- start. Whatever is wrong with it costs the pause, never the driver: it is
--- logged and the driver starts awake, as on Windows and macOS.
--- @param controller table The newly constructed script actions controller.
--- @param carry_chords function Receives the text of the chords that answer during it.
--- @return boolean restored True when the driver starts paused.
function M.restore(controller, carry_chords)
	local paused, problem, drop = pending_record()
	local chords = paused == true and carried_chords() or nil
	if drop and not drop() then problem = (problem and problem .. ", and " or "") .. "the record could not be removed" end
	if problem then
		Logger.error(LOG, "The pause before the restart is lost (%s): the driver starts awake.", problem)
		return false
	end
	if paused ~= true or not pause(controller) then return false end
	if chords then carry_chords(chords) end
	return true
end

return M

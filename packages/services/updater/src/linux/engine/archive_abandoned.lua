--- updater/engine/archive_abandoned.lua

--- ==============================================================================
--- MODULE: Abandoned Archive Folders
--- DESCRIPTION:
--- A private transfer folder whose disposal was given up is marked with the name
--- of the archive it holds. The next start removes that archive, then the folder.
--- A folder without the mark may belong to a running installation and is never
--- touched, and a file the mark does not name is never removed.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local LOG = "updater.engine.archive_abandoned"

local NAMES = require("core.text._generated.identifiers").linux_archive
M.MARK = "." .. NAMES.abandoned_mark
local FOLDER_HEX_CHARS = 32

--- The temporary folder the private transfer folders are created in.
--- @return string
function M.parent() return os.getenv("TMPDIR") or "/tmp" end

local function plain_name(name)
	return type(name) == "string" and name ~= "" and name ~= "." and name ~= ".." and name ~= M.MARK
		and not name:find("[/%z]")
end

local function private_folder_name(name)
	local prefix = "." .. NAMES.folder_prefix
	local hex = name:sub(#prefix + 1)
	return name:sub(1, #prefix) == prefix and #hex == FOLDER_HEX_CHARS and hex:find("^%x+$") ~= nil
end

--- Marks the folder of an abandoned archive.
--- @param artifact_path string|nil Displayed path of the committed archive.
--- @param basename string Name of the archive inside its folder.
--- @return boolean marked
function M.mark(artifact_path, basename)
	local folder = type(artifact_path) == "string" and artifact_path:match("^(.+)/[^/]+$") or nil
	if not folder or not plain_name(basename) then return false end
	local file = io.open(folder .. "/" .. M.MARK, "w")
	if not file then
		Logger.warn(LOG, "Cannot mark the abandoned archive folder.")
		return false
	end
	local written = file:write(basename)
	return file:close() == true and written ~= nil
end

--- Removes one marked folder, keeping it and its mark when another file remains.
local function remove(uv, folder)
	local mark = io.open(folder .. "/" .. M.MARK, "r")
	if not mark then return false end
	local basename = mark:read("*a")
	mark:close()
	if not plain_name(basename) then return false end
	uv.fs_unlink(folder .. "/" .. basename)
	local scan = uv.fs_scandir(folder)
	if not scan then return false end
	for name in function() return uv.fs_scandir_next(scan) end do
		if name ~= M.MARK then return false end
	end
	return uv.fs_unlink(folder .. "/" .. M.MARK) == true and uv.fs_rmdir(folder) == true
end

--- Removes what earlier runs abandoned under the temporary folder.
--- @param parent string Absolute temporary folder of the transfers.
--- @return number removed Folders removed.
function M.sweep(parent)
	local loaded, uv = pcall(require, "luv")
	if not loaded or type(parent) ~= "string" or parent:sub(1, 1) ~= "/" then return 0 end
	local scan = uv.fs_scandir(parent)
	if not scan then return 0 end
	local removed, user = 0, uv.getuid()
	for name in function() return uv.fs_scandir_next(scan) end do
		if private_folder_name(name) then
			local folder = parent .. "/" .. name
			local stat = uv.fs_lstat(folder)
			if stat and stat.type == "directory" and stat.uid == user and remove(uv, folder) then
				removed = removed + 1
			end
		end
	end
	if removed > 0 then Logger.info(LOG, "Removed %d abandoned archive folder(s).", removed) end
	return removed
end

return M

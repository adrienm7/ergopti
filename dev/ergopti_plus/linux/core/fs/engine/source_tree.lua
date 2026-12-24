--- core/fs/engine/source_tree.lua

--- ==============================================================================
--- MODULE: Developer Source Tree (Linux)
--- DESCRIPTION:
--- Lists what the file watchers follow in a developer run: the folders or the
--- .lua files of a source tree, read in this process.
--- ==============================================================================

local M = {}

local NativeDirectory = require("core.fs.engine.native_directory")

--- Whether a walk of a developer source tree enters this folder.
--- @param name string Folder name.
--- @return boolean
local function is_source_folder(name)
	return name ~= "tests" and name:sub(1, 1) ~= "."
end

--- Appends the folders or .lua files below one folder, depth first.
--- @param folder string Absolute folder.
--- @param kind string "d" for folders, "f" for .lua files.
--- @param paths table Receives the absolute paths.
local function collect(folder, kind, paths)
	local entries, message = NativeDirectory.entries(folder)
	if entries == nil then
		error("Developer source enumeration failed: " .. folder .. ": " .. tostring(message), 0)
	end
	for _, entry in ipairs(entries) do
		local path = NativeDirectory.join(folder, entry.name)
		if entry.kind == "directory" and is_source_folder(entry.name) then
			if kind == "d" then paths[#paths + 1] = path end
			collect(path, kind, paths)
		elseif kind == "f" and entry.kind == "file" and entry.name:match("%.lua$") then
			paths[#paths + 1] = path
		end
	end
end

--- Lists the folders or .lua files of a developer source tree, without test
--- folders and hidden folders, in this process: every Reload of a developer run
--- lists both trees before the keyboard is served. A folder that cannot be
--- listed raises, since a partial walk cannot establish complete coverage.
--- @param root string Absolute source tree.
--- @param kind string "d" for folders, "f" for .lua files.
--- @return table paths Absolute paths.
function M.list(root, kind)
	local paths = kind == "d" and { root } or {}
	collect(root, kind, paths)
	return paths
end

return M

--- widgets/adapters/widget_file.lua

--- ==============================================================================
--- MODULE: The File Of The Desktop Widgets (macOS)
--- DESCRIPTION:
--- Where the widgets are kept: with what belongs to this computer, not in the settings,
--- since their places say nothing on another one. The backup of the configuration takes
--- the file from here, without loading the widgets.
--- ==============================================================================

local M = {}

local Service = require("widgets.engine.widget_service")

--- @param name string|nil Another file beside it.
--- @return string
function M.path(name)
	return assert(os.getenv("HOME"), "the desktop widgets need HOME") .. "/"
		.. require("core.fs.engine.app_dirs").macos.support_relative .. "/" .. (name or Service.FILE)
end

--- @return string|nil
function M.read()
	local FileSystem = require("core.fs.adapters.file_system")
	return FileSystem.exists(M.path()) and FileSystem.read(M.path()) or nil
end

--- @param name string
--- @param text string
--- @return boolean written
function M.write(name, text)
	local file = M.path(name)
	return require("settings.engine.paths").ensure_dir(file:match("^(.*/)")) == true
		and require("core.fs.adapters.file_system").write(file, text) == true
end

return M

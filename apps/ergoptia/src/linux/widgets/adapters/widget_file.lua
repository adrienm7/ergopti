--- widgets/adapters/widget_file.lua

--- ==============================================================================
--- MODULE: The File Of The Desktop Widgets (Linux)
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
	return require("settings.engine.paths").state(name or Service.FILE)
end

--- @param most integer The most bytes a file of widgets can have.
--- @return string|nil
function M.read(most)
	return require("core.fs.adapters.file_system").read_bounded(M.path(), most)
end

--- @param name string
--- @param text string
--- @return boolean written
function M.write(name, text)
	return require("core.fs.engine.private_file").replace(M.path(name), text) == true
end

return M

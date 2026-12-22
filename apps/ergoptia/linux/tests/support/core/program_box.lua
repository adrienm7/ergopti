--- tests/support/core/program_box.lua

--- ==============================================================================
--- MODULE: Program Box
--- DESCRIPTION:
--- Points the programs a driver command names at a test's own folder. The
--- driver names every program by its trusted path, so a stand-in first on PATH
--- is never run: a test that executes the real command text in a real shell
--- moves the text's programs into the folder that holds its stand-ins.
--- ==============================================================================

local M = {}

local SystemCommands = require("core.process.engine.system_commands")

-- What the driver keeps literal: the shell itself and env.
local LITERAL = { sh = true, env = true }

--- Whether a file is readable.
--- @param path string
--- @return boolean
local function exists(path)
	local file = io.open(path, "rb")
	if file then file:close() end
	return file ~= nil
end

--- Moves the programs of a filled command into a folder.
--- @param command string A command the driver built, or a text still holding « @{name} ».
--- @param folder string The folder of the stand-ins.
--- @param only boolean|nil True when the folder holds every program there is:
---   one it lacks is then missing, as on a machine without that tool.
--- @return string command
function M.move(command, folder, only)
	local filled = SystemCommands.fill(command)
	return (filled:gsub("[%w._+%-/]+", function(word)
		local name = word:match("^/usr/s?bin/([^/]+)$") or word:match("^/s?bin/([^/]+)$")
		if not name or LITERAL[name] then return nil end
		local stand_in = folder .. "/" .. name
		if exists(stand_in) then return stand_in end
		return only and SystemCommands.ABSENT_DIR .. "/" .. name or nil
	end))
end

return M

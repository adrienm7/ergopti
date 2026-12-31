--- apps/adapters/encryptor_guard.lua

--- ==============================================================================
--- MODULE: Encryptor Guard (Linux)
--- DESCRIPTION:
--- Erases what a conversion leaves on the disk, however its program ends: the
--- private folder with the password, and the stages beside the output, which are
--- the clear text of the user's file while decrypting.
---
--- FEATURES & RATIONALE:
--- 1. A shell of its own waits on a pipe from the program. The system closes the
---    pipe of a program that is killed, which no signal handler could answer.
--- 2. That shell ignores the signals of a log-out, so it outlives the program.
--- 3. A running openssl holds the pipe too: nothing is written after the erasure.
--- ==============================================================================

local M = {}
local SystemCommands = require("core.process.engine.system_commands")
local quote = require("core.text.engine.utils_core").shell_quote

--- Starts the guard of one conversion.
--- @param private string The private folder, erased whole at the end.
--- @return table|nil guard { erase(path), close() }; nil when no shell could start.
function M.start(private)
	local cat, rm = SystemCommands.path("cat"), SystemCommands.path("rm")
	local wait = "trap '' HUP INT TERM; named=$(" .. cat .. "); eval \"$named\"; " -- system-api: POSIX shell
	local pipe = io.popen(wait .. rm .. " -rf -- " .. quote(private), "w")
	if not pipe then return nil end
	return {
		--- Names one more file to erase; a file that has left that name is no error.
		erase = function(path)
			pipe:write(rm, " -f -- ", quote(path), "\n")
			pipe:flush()
		end,
		--- Ends the conversion: returns once everything named is gone.
		close = function() pipe:close() end,
	}
end

return M

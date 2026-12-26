--- _shared/tests.lua.core_lifecycle.runner_success_exit.lua

--- ==============================================================================
--- MODULE: No Test Ends The Runner As Green
--- DESCRIPTION:
--- Several driver scripts end their own process. Run inside a test, such a
--- script ends the test runner: with a success status the modules left never
--- run, and the suite reads as green. While the runner loads its modules, an
--- exit that asks for success raises instead, so it is a red of that module.
--- An exit with a failure status still ends the run.
--- ==============================================================================

local M = {}

local refusing = false

--- Refuses success exits until the returned function is called.
--- @return function restore Puts the previous os.exit back.
function M.refuse()
	local exit, before = os.exit, refusing
	refusing = true
	os.exit = function(status, ...)
		if status == nil or status == true or status == 0 then error("a test ended the runner with a success status", 2) end
		return exit(status, ...)
	end
	return function() os.exit, refusing = exit, before end
end

--- Whether the running suite is guarded. A case asks this before it calls
--- os.exit(0): without the guard that call would itself end the run as green.
--- @return boolean
function M.refusing() return refusing end

return M

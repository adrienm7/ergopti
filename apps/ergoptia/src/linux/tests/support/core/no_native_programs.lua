--- tests/support/core/no_native_programs.lua

--- ==============================================================================
--- MODULE: No Native Programs
--- DESCRIPTION:
--- Runs a test body in which no program starts. A test that drives every action of the
--- catalogue records the shell, but the actions that own their process start it through
--- luv: such a test pressed the real mouse buttons and held the machine's real sleep
--- inhibitor, which nothing released. A later test that ran the event loop to its end
--- then waited for it for ever (run 51742288564, five hours).
--- ==============================================================================

local M = {}

--- Runs `body` with luv refusing every program, as when none can be started.
--- @param body function
--- @return table refused The programs asked for, in order.
function M.run(body)
	local luv = require("luv")
	local spawn, refused = luv.spawn, {}
	luv.spawn = function(program)
		refused[#refused + 1] = tostring(program)
		return nil, "ENOENT: this test starts no program", "ENOENT"
	end
	local ok, err = pcall(body)
	luv.spawn = spawn
	if not ok then error(err, 0) end
	return refused
end

return M

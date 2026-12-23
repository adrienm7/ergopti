--- tests/support/core/luv_owners.lua

--- ==============================================================================
--- MODULE: Owners of luv, Loaded Before Any Double
--- DESCRIPTION:
--- The loop, the timer scheduler and the shell runner keep the luv they were
--- loaded with. A test file that installs a fake luv and then requires a module
--- depending on them loaded them against its fake, for the whole process: later
--- files armed timers that no loop would ever fire. Twenty-two files did, and
--- which of them mattered depended on the order of the run
--- (luv-owner-bound-to-double).
---
--- The runner loads them first, so their luv is the real one in every order. A
--- test that needs one of them over a fake loads its own copy, as before.
--- ==============================================================================

local M = {}

-- Every module that keeps luv and that other product modules require.
M.NAMES = { "core.events.timer_scheduler", "core.events.loop", "core.process.adapters.shell_runner" }

--- Loads the owners. Call it before the first test file.
function M.bind()
	for _, name in ipairs(M.NAMES) do require(name) end
end

--- The luv a loaded module keeps, read from its functions.
--- @param module table
--- @return any luv nil when no function of it captured one.
function M.captured(module)
	for _, member in pairs(module) do
		if type(member) == "function" then
			local index = 1
			local name, value = debug.getupvalue(member, index)
			while name do
				if name == "luv" then return value end
				index = index + 1
				name, value = debug.getupvalue(member, index)
			end
		end
	end
	return nil
end

return M

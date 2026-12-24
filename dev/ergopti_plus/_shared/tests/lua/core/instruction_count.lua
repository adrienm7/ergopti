--- _shared/tests/lua/core/instruction_count.lua

--- ==============================================================================
--- MODULE: Instruction Count
--- DESCRIPTION:
--- The virtual machine instructions a call runs: the same figure on a busy host
--- and on an idle one, so a contract can bound a cost without a clock.
--- ==============================================================================

local M = {}

-- Lua 5.4.6 counts up to two thirds too many between 3 and 10;
-- 100 is within 4 % on a known loop, on both runtimes.
local COUNT_STEP = 100

--- Counts the instructions of one call, to the nearest step.
--- @param run function
--- @return number instructions
function M.of(run)
	local compiler = rawget(_G, "jit")
	-- LuaJIT counts only what its interpreter runs.
	if compiler then compiler.off(); compiler.flush() end
	local hook, mask, step = debug.gethook()
	local steps = 0
	debug.sethook(function() steps = steps + 1 end, "", COUNT_STEP)
	local ok, err = pcall(run)
	debug.sethook(hook, mask, step)
	if compiler then compiler.on() end
	if not ok then error(err, 0) end
	return steps * COUNT_STEP
end

return M

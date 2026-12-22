--- core/lifecycle/engine/collector_pacing.lua

--- ==============================================================================
--- MODULE: Garbage Collector Pacing
--- DESCRIPTION:
--- Spreads each Lua collection cycle over many short steps, so the keyboard
--- event tap never pays for a large part of one.
---
--- FEATURES & RATIONALE:
--- 1. Lua 5.4 collects while it allocates. Its default step multiplier marks or
---    sweeps about 51 000 objects per 8 KB allocated: a cycle over this driver's
---    heap then fell on four keys in a row, 16 to 18 ms each and up to 42 ms.
--- 2. The multiplier is the smallest Lua stores. The work of a cycle and the
---    heap size that starts one are unchanged; only the share one allocation
---    pays is smaller, so a cycle ends after a few more megabytes allocated.
--- 3. Applied once, at the top of init.lua: the setting belongs to the Lua state
---    and covers every module and callback of the driver.
--- ==============================================================================

local M = {}

-- Heap growth, in percent, that starts the next cycle: Lua's own default.
M.PAUSE_PERCENT = 200
-- Objects handled per 16 bytes allocated. Lua stores this divided by four.
M.STEP_MULTIPLIER = 4
-- Base-2 logarithm of the bytes allocated between two steps: Lua's default, 8 KB.
M.STEP_SIZE_LOG2 = 13

--- Selects the incremental collector with this driver's pacing.
function M.apply()
	collectgarbage("incremental", M.PAUSE_PERCENT, M.STEP_MULTIPLIER, M.STEP_SIZE_LOG2)
end

return M

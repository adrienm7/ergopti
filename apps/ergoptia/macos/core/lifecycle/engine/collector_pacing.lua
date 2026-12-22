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
--- 2. The multiplier is the smallest Lua applies. An expansion allocates seven
---    times what a plain key does, and pays seven times its share of a cycle.
--- 3. A cycle paced this way ends later, so it starts earlier: the heap peaks at
---    the same size and a cycle comes as often as with Lua's own pause.
--- 4. Applied once, at the top of init.lua: the setting belongs to the Lua state
---    and covers every module and callback of the driver.
--- ==============================================================================

local M = {}

-- The heap, in percent of what the last cycle kept, that starts the next one.
local PAUSE_PERCENT = 150
-- Objects handled per 16 bytes allocated. Lua stores this divided by four and
-- applies at least one, which it does for every value below four.
local STEP_MULTIPLIER = 1
-- Lua keeps its own value: the step size.
local UNCHANGED = 0

--- Selects the incremental collector with this driver's pacing.
function M.apply()
	collectgarbage("incremental", PAUSE_PERCENT, STEP_MULTIPLIER, UNCHANGED)
end

return M

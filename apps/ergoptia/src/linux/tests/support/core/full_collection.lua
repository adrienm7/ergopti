--- tests/support/core/full_collection.lua

--- ==============================================================================
--- MODULE: Full Collections That Are Full
--- DESCRIPTION:
--- Many cases ask whether the driver still holds a value: they drop their own
--- references, collect, and look at a weak table. LuaJIT's compiled traces hold
--- the closures they were specialised on, and whatever those closures hold.
--- Which code gets compiled varies from run to run, so such a case was red now
--- and then with nothing kept. A full collection drops those traces first.
---
--- FEATURES & RATIONALE:
--- 1. Nothing else changes: a value the driver keeps is still found, and every
---    other use of collectgarbage() is passed on as it is.
--- 2. Here once, for every case and for the shared contracts, instead of a flush
---    that each new case would have to remember.
--- ==============================================================================

local M = {}

local collect = collectgarbage

--- Makes a full collection drop LuaJIT's traces first. Plain Lua has none.
function M.install()
	if not jit then return end
	collectgarbage = function(option, ...)
		if option == nil or option == "collect" then jit.flush() end
		return collect(option, ...)
	end
end

return M

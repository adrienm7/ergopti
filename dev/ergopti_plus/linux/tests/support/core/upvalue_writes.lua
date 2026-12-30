--- tests/support/core/upvalue_writes.lua

--- ==============================================================================
--- MODULE: Upvalue Writes the Compiled Code Sees (Linux test runner)
--- DESCRIPTION:
--- A test that replaces a function's upvalue expects the function to read the new
--- value.
---
--- FEATURES & RATIONALE:
--- 1. LuaJIT takes an upvalue no Lua code assigns for a constant and compiles its
---    value in. debug.setupvalue does not undo that: a function made hot by the
---    files run before keeps the old value, and the test is red in some orders
---    only. Each such write therefore drops the compiled code.
--- 2. Tests only: no driver code writes an upvalue through the debug library.
--- ==============================================================================

local M = {}

--- Makes every debug.setupvalue of this process drop the compiled code. Plain Lua
--- compiles nothing and keeps its own function.
function M.install()
	if not jit then return end
	local write = debug.setupvalue
	debug.setupvalue = function(...)
		jit.flush()
		return write(...)
	end
end

return M

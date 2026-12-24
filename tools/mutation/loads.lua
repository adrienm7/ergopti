--- tools/mutation/loads.lua

--- ==============================================================================
--- MODULE: Mutant Load Check
--- DESCRIPTION:
--- Prints one line per listed Lua file: 1 when the interpreter loads it, 0 when
--- it does not. A mutant that does not load tests nothing and is discarded.
---
--- USAGE:  lua loads.lua <list file>
--- ==============================================================================

-- assert returns its message too, which io.lines would read as a format.
local list = assert(arg[1], "usage: lua loads.lua <list file>")
for path in io.lines(list) do
	print(loadfile(path) and 1 or 0)
end

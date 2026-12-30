-- tools/coverage/lua/line_hook.lua

--- ==============================================================================
--- MODULE: Lua Line Hook Loader
--- DESCRIPTION:
--- Starts line_hook.c in a Lua process. LUA_INIT loads it before the test
--- runner, and in every Lua process a test starts.
---
--- FEATURES & RATIONALE:
--- 1. LuaJIT calls no hook from compiled code, so the compiler is off here.
--- 2. A test may set a hook of its own, then put back the one it found. The
---    native hook has no Lua value, so debug.gethook answers none while it runs
---    and it returns as soon as the test's own hook goes.
--- ==============================================================================

local compiler = rawget(_G, "jit")
if compiler then compiler.off() end

local folder = assert(os.getenv("ERGOPTI_LUA_COVERAGE_BUILD"), "the built hooks are required")
local library = folder .. (compiler and "/luajit.so" or "/lua54.so")
local watch = assert(package.loadlib(library, "watch"))

local native_set, native_get = debug.sethook, debug.gethook

debug.sethook = function(...)
	local first, second = ...
	local hook = first
	if type(first) == "thread" then hook = second end
	native_set(...)
	if hook == nil then watch() end
end

debug.gethook = function(...)
	local hook, mask, count = native_get(...)
	if type(hook) ~= "function" then return nil end
	return hook, mask, count
end

watch()

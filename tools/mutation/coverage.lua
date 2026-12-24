--- tools/mutation/coverage.lua

--- ==============================================================================
--- MODULE: Mutation Line Coverage
--- DESCRIPTION:
--- Records which source lines one Lua test file executes, so each mutant runs
--- only the tests that reach it. LUA_INIT loads it before the test runner.
---
--- FEATURES & RATIONALE:
--- 1. The driver's runner is unchanged: the hook comes from the environment.
--- 2. LuaJIT calls no hook from compiled code, so the compiler is off here.
--- 3. Lua 5.4 gives each coroutine its own hook, so created ones receive it.
--- ==============================================================================

local out_path = assert(os.getenv("ERGOPTI_MUTATION_COVERAGE"), "the coverage output path is required")
if rawget(_G, "jit") then jit.off() end

local getinfo, sethook, native_exit = debug.getinfo, debug.sethook, os.exit
local seen = {}

local function record(_, line)
	local source = getinfo(2, "S").source
	local lines = seen[source]
	if not lines then
		lines = {}
		seen[source] = lines
	end
	lines[line] = true
end

local function publish()
	sethook()
	local handle = assert(io.open(out_path, "a"))
	for source, lines in pairs(seen) do
		if source:sub(1, 1) == "@" then
			local list = {}
			for line in pairs(lines) do list[#list + 1] = tostring(line) end
			handle:write(source:sub(2), "\t", table.concat(list, ","), "\n")
		end
	end
	handle:close()
end

local native_create, native_wrap = coroutine.create, coroutine.wrap
if not rawget(_G, "jit") then
	coroutine.create = function(body)
		local thread = native_create(body)
		sethook(thread, record, "l")
		return thread
	end
	coroutine.wrap = function(body)
		return native_wrap(function(...)
			sethook(record, "l")
			return body(...)
		end)
	end
end

os.exit = function(...)
	publish()
	return native_exit(...)
end
sethook(record, "l")

-- tools/mutation/coverage.lua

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
--- 4. A test the line hook breaks (a memory bound, a deadline) is measured
---    again by the files it loads: each of them then counts as a whole, "*".
--- ==============================================================================

local out_path = assert(os.getenv("ERGOPTI_MUTATION_COVERAGE"), "the coverage output path is required")
local whole_files = os.getenv("ERGOPTI_MUTATION_COVERAGE_WHOLE") == "1"
if rawget(_G, "jit") and not whole_files then jit.off() end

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

--- Notes the whole file a chunk was read from, and hands the chunk over.
--- @param chunk any What a loader returned: a function, or why there is none.
local function note(chunk, ...)
	if type(chunk) == "function" then seen[getinfo(chunk, "S").source] = { ["*"] = true } end
	return chunk, ...
end

--- Notes the files the loaders of this state read from now on.
local function note_loads()
	local native_load, loaders = loadfile, package.loaders or package.searchers
	local native_search = loaders[2]
	loaders[2] = function(...) return note(native_search(...)) end
	function loadfile(...) return note(native_load(...)) end
	function dofile(...) return assert(loadfile(...))() end
end

local native_create, native_wrap = coroutine.create, coroutine.wrap
if not rawget(_G, "jit") and not whole_files then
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
if whole_files then
	note_loads()
else
	sethook(record, "l")
end

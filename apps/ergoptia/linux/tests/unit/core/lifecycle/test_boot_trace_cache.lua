--- tests/unit/core/lifecycle/test_boot_trace_cache.lua

--- ==============================================================================
--- MODULE: Size of LuaJIT's Trace Cache
--- DESCRIPTION:
--- Many LuaJIT builds keep 1,000 compiled traces by default and drops them all to make room
--- for the next one. The daemon compiles about 4,500, so it threw away the key
--- path's compiled code over and over: 21 times in a session that rebuilt its
--- menu twelve times. The entry point now asks for room. These cases run a
--- workload of more hot loops than that, in a child interpreter, with the entry
--- point's own options and under those limits. They are named here: a recent
--- LuaJIT has larger defaults, under which the workload overflows nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The limits the entry point was written against, whatever this build's are.
local SMALL_CACHE = 'jit.opt.start("maxtrace=1000", "maxmcode=512")'

-- More hot loops than the small cache holds, each a trace of its own.
local HOT_LOOPS = 1500

--- Counts the cache flushes of the workload in a fresh LuaJIT.
--- @param options string Lua statement run before it.
--- @return integer flushes
local function flushes_with(options)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	assert(file:write(options, "\n", string.format([[
		local flushes = 0
		jit.attach(function(what) if what == "flush" then flushes = flushes + 1 end end, "trace")
		local loops = {}
		for index = 1, %d do
			loops[index] = loadstring("local sum = ... for step = 1, 100 do sum = sum + step end return sum + " .. index)
		end
		for _, loop in ipairs(loops) do loop(1) end
		jit.attach(function() end)
		io.write("flushes=", flushes)
	]], HOT_LOOPS)))
	file:close()
	local pipe = assert(io.popen("luajit '" .. path .. "' 2>&1", "r"))
	local output = pipe:read("*a")
	pipe:close()
	os.remove(path)
	return assert(tonumber(output:match("^flushes=(%d+)$")), "the workload failed: " .. output)
end

helpers.describe("LuaJIT's trace cache (boot-trace-cache)", function()
	helpers.it("(boot-trace-cache) holds more traces than the daemon compiles, where a small cache drops them all", function()
		local source = assert(helpers.read_driver_unit("local boot_guard = ..."))
		local options = source:match("if jit then (jit%.opt%.start%b()) end")
		helpers.assert_type(options, "string", "the entry point sizes the trace cache")
		helpers.assert_true(source:find(options, 1, true) < source:find("EntryGuard.run(entry", 1, true),
			"before the modules load and start compiling")
		helpers.assert_true(flushes_with(SMALL_CACHE) > 0, "the workload overflows a small cache")
		helpers.assert_eq(flushes_with(options), 0, "and fits the daemon's")
	end)
end)

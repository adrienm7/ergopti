--- tests/support/diagnostics/module_graph_bench_fixture.lua

--- ==============================================================================
--- MODULE: Module Graph Bench Fixture
--- DESCRIPTION:
--- The synthetic driver and the child set-ups of the module graph bench test:
--- modules of known cost under fake clocks for the measured child, and scripted
--- sample outputs for the parent.
---
--- FEATURES & RATIONALE:
--- 1. Sample values come in an order whose middle one is not the median, so a
---    bench that forgot to sort them prints another figure.
--- ==============================================================================

local RepoPaths = require("core.text._generated.repo_paths")

local M = {}

M.CHAIN = 12

-- An entry that requires a small graph, forks twice and ends like the daemon.
M.ENTRY = [==[
SPEND(1)
require("outer")
require("inner")
require("leaf")
package.preload.built_in = function() return true end
require("built_in")
require("string")
require("chain1")
package.loaded.leaf = nil
require("leaf")
print("FIRST " .. require("answering"))
local pipe, status = io.popen("fake"), os.execute("fake")
local count, bytes = 0, 0
for _ in pairs(package.loaded) do count = count + 1 end
for _, name in ipairs({ "outer", "inner", "middle", "deep", "leaf", "answering" }) do
	local handle = assert(io.open(name .. ".lua", "rb"))
	bytes = bytes + #handle:read("*a")
	handle:close()
end
for depth = 1, 12 do
	local handle = assert(io.open("chain" .. depth .. ".lua", "rb"))
	bytes = bytes + #handle:read("*a")
	handle:close()
end
print("LOADED " .. count)
print("BYTES " .. bytes)
print("ARGV " .. arg[0] .. " " .. table.concat(arg, " "))
print("ANSWERS " .. pipe .. " " .. status .. " " .. require("inner"))
os.exit(0)
]==]

-- An entry that records what its process was given.
M.OBSERVING_ENTRY = [==[
io.stderr:write("noise on the error stream\n")
local out = assert(io.open("../../../../observed", "wb"))
local xdg = ""
for _, name in ipairs({ "CONFIG_HOME", "STATE_HOME", "DATA_HOME", "CACHE_HOME" }) do
	xdg = xdg .. (os.getenv("XDG_" .. name) or "")
end
out:write("HOME=", os.getenv("HOME"), "\n", "USER=", os.getenv("USER"), "\n", "XDG=", xdg, "\n",
	"ARG=", arg[1], "\n")
out:close()
os.exit(0)
]==]

--- The synthetic checkout holding the driver that runs `entry`.
function M.driver(entry)
	local driver = RepoPaths.ids["ergoptia.linux"] .. "/"
	local files = {
		[driver .. "ergopti_hotstrings.lua"] = entry,
		[driver .. "outer.lua"] = [==[
SPEND(2)
require("inner")
local ok, failure = pcall(require, "broken")
assert(not ok)
print("REFUSED " .. failure)
require("middle")
SPEND(3)
return true
]==],
		[driver .. "inner.lua"] = "SPEND(3)\nreturn 'inner'\n",
		[driver .. "broken.lua"] = "SPEND(1)\nerror('broken on purpose', 0)\n",
		[driver .. "middle.lua"] = "SPEND(2)\nrequire('deep')\nreturn true\n",
		[driver .. "deep.lua"] = "SPEND(6)\nreturn true\n",
		[driver .. "answering.lua"] = "return 'an answer'\n",
		[driver .. "leaf.lua"] = "-- A module of its own.\nSPEND(4)\nreturn true\n",
	}
	-- A deep chain: each link costs its own depth.
	for depth = 1, M.CHAIN do
		local nested = depth < M.CHAIN and ("require('chain" .. (depth + 1) .. "')\n") or ""
		files[driver .. "chain" .. depth .. ".lua"] = nested .. "SPEND(" .. depth .. ")\nreturn true\n"
	end
	return files
end

-- A parent with no USER, and one whose XDG folders the child must not see.
M.WITHOUT_USER = [==[
local getenv = os.getenv
os.getenv = function(name)
	if name == "USER" then return nil end
	return getenv(name)
end
]==]
M.WITH_XDG = [==[
local ffi = require("ffi")
ffi.cdef("int setenv(const char *name, const char *value, int overwrite);")
for _, name in ipairs({ "CONFIG_HOME", "STATE_HOME", "DATA_HOME", "CACHE_HOME" }) do
	assert(ffi.C.setenv("XDG_" .. name, "/somewhere/" .. name, 1) == 0)
end
]==]

-- Fake CPU and wall clocks: the wall runs ten times faster.
M.CHILD_SETUP = [==[
-- Both clocks cross a whole second during the run.
local cpu, wall = 999, 6999
function SPEND(ms) cpu, wall = cpu + ms, wall + ms * 10 end
package.loaded.ffi = {
	cdef = function(declarations) assert(declarations:find("getcwd", 1, true), "declared") end,
	new = function(kind)
		assert(kind == "module_graph_timespec", kind)
		return {}
	end,
	C = { clock_gettime = function(id, stamp)
		if REFUSING then return 1 end
		local ms = id == 2 and cpu or (id == 1 and wall or error("unknown clock " .. id))
		stamp.tv_sec = math.floor(ms / 1000)
		stamp.tv_nsec = (ms % 1000) * 1e6
		return 0
	end },
}
local native_loadstring = loadstring
loadstring = function(text, name)
	SPEND(name and 2 or 0.5)
	assert(name == nil or name:sub(1, 1) == "@", "a chunk is named after its file")
	return native_loadstring(text, name)
end
local popen, execute = io.popen, os.execute
io.popen = function(command, ...)
	if command == "fake" then return "a pipe" end
	return popen(command, ...)
end
os.execute = function(command, ...)
	if command == "fake" then return 7 end
	return execute(command, ...)
end
]==]

-- Scripted samples in place of the measured children.
M.PARENT_SETUP = [==[
local order = { 3, 1, 5, 7, 2, 4, 6 }
local samples, closed, homes = 0, 0, {}
local popen, execute = io.popen, os.execute
-- LuaJIT answers 0 for a success, or true when it is built for Lua 5.2.
local function succeeds(command)
	local status = execute(command)
	return status == true or status == 0
end
io.popen = function(command, mode)
	local home = command:match("HOME='(.-)' USER=")
	if not home then return popen(command, mode) end
	assert(mode == "r", "the sample is read")
	samples = samples + 1
	homes[#homes + 1] = { path = home, present = succeeds("test -d '" .. home .. "'") }
	local value = order[samples]
	local output = { "a line of the usage text", "MODULE_GRAPH other 1" }
	if not SILENT then
		output[#output + 1] = string.format("MODULE_GRAPH totals %d %d %d %d %d %d %d %d",
			100 + value, 200 + value, value * 1024000, 400 + value, 500 + value, 600 + value, 700 + value, 800 + value)
	end
	for index = 1, MODULES or 17 do
		output[#output + 1] = string.format("MODULE_GRAPH module module_%02d %d", index, TIED and 0 or index * 10 + value)
	end
	local pipe = {}
	function pipe.lines()
		local at = 0
		return function()
			at = at + 1
			return output[at]
		end
	end
	function pipe.close() closed = closed + 1 end
	return pipe
end
os.execute = function(command)
	if CREATED ~= nil and command:find("^mkdir %-p ") then
		execute(command)
		return CREATED
	end
	return execute(command)
end
function REPORT()
	io.stderr:write("SAMPLES ", samples, " closed ", closed, "\n")
	local kept = false
	for _, home in ipairs(homes) do
		if not home.present or succeeds("test -e '" .. home.path .. "'") then kept = true end
	end
	io.stderr:write("HOME ", kept and "wrong" or "present during samples, removed after", "\n")
end
]==]

return M

--- dictionary/tests/integration/replay_context_cases.lua

--- ==============================================================================
--- MODULE: Replay Of The Shared Word Cases (Lua)
--- DESCRIPTION:
--- Answers lines with the Lua word engine of macOS and Linux, on Lua 5.4 and on
--- LuaJIT, one answer line for each:
--- 1. cases: the lines of ReplayContextCases.java (dictionary.engine.words.replay),
---    which test-word-context.cjs gives to the Java and Swift engines too;
--- 2. host: the requests of host.lua, which test-word-engine-host.cjs gives to
---    the Windows word engine host too (word_host_vectors.json).
---
--- USAGE: lua replay_context_cases.lua cases|host <engine> <generated> <shared> <catalog> [fr=french …] < lines
--- ==============================================================================

local mode = assert(arg[1], "cases or host")
local folders = { assert(arg[2], "the folder of the engine"), assert(arg[3], "the folder of its generated modules") }
local shared = assert(arg[4], "the shared folder of the drivers, for the modules the engine borrows")
local catalog = assert(arg[5], "the catalog folder")

local function loader(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	file:close()
	return assert(loadfile(path))
end

-- The engine's modules come from the package, the others from the drivers' shared tree, as the mounts place them.
local function searcher(name)
	local inside = name:match("^dictionary%.engine%.words%.([%w_.]+)$")
	if not inside then return loader(shared .. "/" .. name:gsub("%.", "/") .. ".lua") end
	for _, folder in ipairs(folders) do
		local found = loader(folder .. "/" .. inside:gsub("%.", "/") .. ".lua")
		if found then return found end
	end
	return nil
end
table.insert(package.searchers or package.loaders, 2, searcher)

--- The text of a file of the catalog, or nil and why, as the Windows host's read_data answers.
local function read(name)
	local file = io.open(catalog .. "/" .. name, "rb")
	if not file then return nil, name .. " cannot be opened" end
	local text = file:read("*a")
	file:close()
	return text
end

local answer
if mode == "cases" then
	local names = {}
	for i = 6, #arg do names[#names + 1] = arg[i] end
	answer = require("dictionary.engine.words.replay").new(read, names)
elseif mode == "host" then
	answer = require("dictionary.engine.words.host").new(read)
else
	error("cases or host, not " .. mode)
end

io.stdout:setvbuf("full")
for line in io.stdin:lines() do io.stdout:write(answer(line), "\n") end
io.stdout:flush()

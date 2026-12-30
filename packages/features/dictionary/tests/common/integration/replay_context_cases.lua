--- dictionary/tests/integration/replay_context_cases.lua

--- ==============================================================================
--- MODULE: Replay Of The Shared Word Cases (Lua)
--- DESCRIPTION:
--- Answers lines with the Lua word engine of macOS and Linux, on Lua 5.4 and on
--- LuaJIT, one answer line for each:
--- 1. cases: the lines of ReplayContextCases.java (dictionary.engine.words.replay),
---    which test-word-context.cjs gives to the Java and Swift engines too;
--- 2. host: the requests of host.lua, which test-word-engine-host.cjs gives to
---    the Windows word engine host too (word_host_vectors.json);
--- 3. inflate: the bytes of the gzip file named after the catalog, unpacked by
---    data/inflate.lua, which test-word-engine-host.cjs holds to zlib's;
--- 4. run: a test of one module (check_distant.lua), given the catalog's reader.
---
--- USAGE: lua replay_context_cases.lua cases <engine> <generated> <shared> <catalog> [fr=french …] < lines
---        lua replay_context_cases.lua host <engine> <generated> <shared> <data> <words> < lines
---        lua replay_context_cases.lua inflate <engine> <generated> <shared> <catalog> <file.gz> > bytes
---        lua replay_context_cases.lua run <engine> <generated> <shared> <catalog> <test.lua>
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

--- Reads a file of a folder: its text, or nil and why, as the Windows host's read_data answers.
local function reader(folder)
	return function(name)
		local file = io.open(folder .. "/" .. name, "rb")
		if not file then return nil, name .. " cannot be opened" end
		local text = file:read("*a")
		file:close()
		return text
	end
end

if mode == "inflate" then
	local file = assert(io.open(assert(arg[6], "the gzip file"), "rb"))
	local packed = file:read("*a")
	file:close()
	io.stdout:write(require("dictionary.engine.words.data.inflate").gunzip(packed, 16 * 1024 * 1024))
	io.stdout:flush()
	return
end

if mode == "run" then
	assert(loadfile(assert(arg[6], "the test")))(reader(catalog))
	return
end

local answer
if mode == "cases" then
	local names = {}
	for i = 6, #arg do names[#names + 1] = arg[i] end
	answer = require("dictionary.engine.words.replay").new(reader(catalog), names)
elseif mode == "host" then
	answer = require("dictionary.engine.words.host").new(reader(catalog), reader(assert(arg[6], "the words folder")))
else
	error("cases, host, inflate or run, not " .. mode)
end

io.stdout:setvbuf("full")
for line in io.stdin:lines() do io.stdout:write(answer(line), "\n") end
io.stdout:flush()

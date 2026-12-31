--- dictionary/engine/word_interpreted.lua

--- ==============================================================================
--- MODULE: The Word Engine, Interpreted (Linux)
--- DESCRIPTION:
--- Has LuaJIT interpret the modules of the word engine shared with the phones
--- instead of compiling them.
---
--- FEATURES & RATIONALE:
--- 1. A word is looked for along paths that change with each letter: a trace
---    compiled for one word is seldom taken by the next, and LuaJIT spends the
---    time of a word on traces it then leaves. Measured on the words with two
---    mistakes (npm run bench:word-two-mistakes), 99 % of the words took
---    3.48 ms compiled and 1.91 ms interpreted, the median 1.05 and 0.61 ms.
--- 2. Only these modules: the rest of the daemon, the keys first, keeps its
---    traces. jit.off(chunk, true) turns off the chunk of a module and every
---    function written in it, so one searcher covers each module once.
--- 3. The searcher stands before the others and hands each module of the
---    engine to them: the bundle of bytecode, the module roots or the Lua files
---    find it as before, and it only changes how it runs.
--- 4. Applied once, before a module of the engine is loaded: one loaded before
---    would stay compiled, so apply() refuses to come after one.
--- ==============================================================================

local M = {}

local _applied = false

--- Whether a module is one of the word engine's, all under dictionary.engine.words.
--- @param name string The module.
--- @return boolean
local function is_engine(name)
	return name:find("^dictionary%.engine%.words%.") ~= nil
end

--- Has the modules of the word engine that are loaded from now on run interpreted.
--- @param searchers table|nil The searchers, package.loaders by default.
function M.apply(searchers)
	if _applied then error("word_interpreted: applied twice", 2) end
	if type(jit) ~= "table" then error("word_interpreted: LuaJIT only, the Linux driver's interpreter", 2) end
	for name in pairs(package.loaded) do
		if is_engine(name) then error("word_interpreted: " .. name .. " was loaded before, it would stay compiled", 2) end
	end
	local list = searchers or package.loaders
	if type(list) ~= "table" then error("word_interpreted: no searchers", 2) end
	-- Another copy of this module, loaded by a test that loads Main again, puts its searcher before this one: each asks
	-- the others, so one already searching answers nothing rather than asking them back without end.
	local searching = false
	local function interpreted(name)
		if searching or not is_engine(name) then return nil end
		searching = true
		local ok, loader, extra = pcall(function()
			for _, searcher in ipairs(list) do
				if searcher ~= interpreted then
					local found, where = searcher(name)
					if type(found) == "function" then return found, where end
				end
			end
		end)
		searching = false
		if not ok then error(loader, 0) end
		if type(loader) ~= "function" then return nil end
		jit.off(loader, true)
		return loader, extra
	end
	table.insert(list, 1, interpreted)
	_applied = true
end

return M

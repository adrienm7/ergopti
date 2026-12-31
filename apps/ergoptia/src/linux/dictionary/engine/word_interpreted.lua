--- dictionary/engine/word_interpreted.lua

--- ==============================================================================
--- MODULE: The Word Engine, Interpreted (Linux)
--- DESCRIPTION:
--- Has LuaJIT interpret the modules of the word engine shared with the phones
--- (common/dictionary/engine/words) instead of compiling them.
---
--- FEATURES & RATIONALE:
--- 1. A word is looked for along paths that change with each letter: a trace
---    compiled for one word is seldom taken by the next, and LuaJIT spends the
---    time of a word on traces it then leaves. Measured on the words with two
---    mistakes (tools/bench/word-two-mistakes.cjs), 99 % of the words took
---    3.48 ms compiled and 1.88 ms interpreted, the median 1.05 and 0.61 ms.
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

local PREFIX = "dictionary.engine.words."

local _applied = false

--- Whether a module is one of the word engine's.
--- @param name string The module.
--- @return boolean
function M.is_engine(name)
	return name:sub(1, #PREFIX) == PREFIX
end

--- Has the modules of the word engine that are loaded from now on run interpreted.
--- @param searchers table|nil The searchers, package.loaders by default.
function M.apply(searchers)
	if _applied then error("word_interpreted: applied twice", 2) end
	if type(jit) ~= "table" then error("word_interpreted: LuaJIT only, the Linux driver's interpreter", 2) end
	for name in pairs(package.loaded) do
		if M.is_engine(name) then error("word_interpreted: " .. name .. " was loaded before, it would stay compiled", 2) end
	end
	local list = searchers or package.loaders
	if type(list) ~= "table" then error("word_interpreted: no searchers", 2) end
	table.insert(list, 1, function(name)
		if not M.is_engine(name) then return nil end
		for i = 2, #list do
			local loader, extra = list[i](name)
			if type(loader) == "function" then
				jit.off(loader, true)
				return loader, extra
			end
		end
		return nil
	end)
	_applied = true
end

return M

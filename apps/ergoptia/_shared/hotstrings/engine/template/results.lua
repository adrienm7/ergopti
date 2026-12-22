--- _shared/hotstrings/engine/template/results.lua

--- ==============================================================================
--- MODULE: Hotstring Entries With Several Results
--- DESCRIPTION:
--- A template entry may hold more than one output:
---   "hi" = { output = "Hello", template = true, alternatives = ["Hi", "Hey"], pick = "random" }
--- `output` is the first result, so a reader that ignores the two other keys still
--- types it. `pick` says how one is taken: `choose` (the default) shows the list at
--- the caret, `random` draws one, never the same twice in a row. This module admits
--- such an entry at load and draws; the drivers own the list and the output.
---
--- FEATURES & RATIONALE:
--- 1. A plain entry costs nothing: it has no `alternatives`, so it never reaches
---    this module and its mapping is unchanged.
--- 2. One language: every result is a template, compiled at load; a broken one
---    refuses the entry and names its place, so no result fails when it fires.
--- 3. A draw is a function of the count, the last index and an injected random, so
---    the rule is tested without chance.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local M = {}

--- The refusals of this module, besides the parser's vocabulary.
M.REFUSALS = {
	alternatives_without_template = "alternatives_without_template",
	bad_alternatives = "bad_alternatives",
	bad_pick = "bad_pick",
}

--- The two ways to take a result.
M.CHOOSE, M.RANDOM = "choose", "random"

--- Whether an entry names the keys this module reads.
--- @param entry table A parsed entry.
--- @return boolean
function M.has_several(entry)
	return entry.alternatives ~= nil or entry.pick ~= nil
end

--- Whether the two keys hold values a personal file can store: a list of texts and a
--- mode. A bare value written by hand is kept, so one wrong row never blocks a save;
--- admission is what refuses it.
--- @param entry table A row of the editor model.
--- @return boolean
function M.saveable(entry)
	if type(entry.pick) == "table" then return false end
	if type(entry.alternatives) ~= "table" then return true end
	for key, text in pairs(entry.alternatives) do
		if type(key) ~= "number" or type(text) ~= "string" then return false end
	end
	return true
end

--- The two keys as the file stores them; an empty list is no list.
--- @param entry table A saveable row.
--- @param normalize function (text) -> the text as the writer stores a template output.
--- @return table|nil alternatives
--- @return string|nil pick
function M.stored(entry, normalize)
	local list = entry.alternatives
	if type(list) ~= "table" then return list, entry.pick end
	if #list == 0 then return nil, entry.pick end
	local texts = {}
	for index, text in ipairs(list) do texts[index] = normalize(text) end
	return texts, entry.pick
end

--- Whether two rows hold the same other results, in the same order, and the same mode.
--- @param a table A row.
--- @param b table A row.
--- @return boolean
function M.same(a, b)
	local left, right = a.alternatives, b.alternatives
	if a.pick ~= b.pick or type(left) ~= type(right) then return false end
	if type(left) ~= "table" then return left == right end
	if #left ~= #right then return false end
	for index, text in ipairs(left) do if right[index] ~= text then return false end end
	return true
end

--- The results of an entry as texts, or nil when the list is malformed: it must hold
--- texts, none empty and none written twice.
local function texts_of(entry, limits)
	local list = entry.alternatives
	if type(list) ~= "table" or #list == 0 or #list + 1 > limits.results_max then return nil end
	local texts, seen = {}, {}
	for index = 0, #list do
		local text = index == 0 and entry.output or list[index]
		if type(text) ~= "string" or text == "" or seen[text] then return nil end
		seen[text] = true
		texts[index + 1] = text
	end
	return texts
end

--- The mode of an entry, or nil when it names none that exists.
local function pick_of(registry, entry)
	if entry.pick == nil then return M.CHOOSE end
	for _, mode in ipairs(registry.data.pick_modes) do if mode == entry.pick then return mode end end
	return nil
end

--- Admits an entry with several results and compiles each.
--- @param engine table A template engine.
--- @param entry table A parsed `template = true` entry with `alternatives` or `pick`.
--- @param options table { os }
--- @return table|nil compiled { ok = true, results = { compiled... }, texts, pick, secret }
--- @return table|nil refusal { reason, pos, name, result = the 1-based result it is in }
function M.compile(engine, entry, options)
	local texts = texts_of(entry, engine.limits)
	if not texts then return nil, { reason = M.REFUSALS.bad_alternatives } end
	local pick = pick_of(engine.registry, entry)
	if not pick then return nil, { reason = M.REFUSALS.bad_pick } end
	local results, secret = {}, false
	for index, text in ipairs(texts) do
		local compiled = engine.compile(text, options)
		if not compiled.ok then
			return nil, { reason = compiled.reason, pos = compiled.pos, name = compiled.name, result = index }
		end
		if compiled.draw then
			return nil, { reason = "not_whole_output", pos = 1, name = compiled.draw.from, result = index }
		end
		results[index] = compiled
		secret = secret or compiled.secret
	end
	return { ok = true, results = results, texts = texts, pick = pick, secret = secret }
end

--- Draws an index, never the last one when there is another.
--- @param count integer How many results there are, at least 1.
--- @param last integer|nil The index drawn before.
--- @param random function (min, max) -> integer, inclusive.
--- @return integer index
function M.draw(count, last, random)
	assert(count >= 1, "a draw needs a result")
	if count == 1 or not last or last > count then return random(1, count) end
	local index = random(1, count - 1)
	return index >= last and index + 1 or index
end

--- Takes the result a `pick = "random"` entry types now; any other compiled entry is
--- returned as it is. The index is remembered on the compiled entry, in memory, only
--- when the caller says the text was typed: a refused draw may come again.
--- @param compiled table From `engine.compile` or `compile` above.
--- @param random function (min, max) -> integer, inclusive.
--- @return table taken The compiled template to render.
--- @return function typed Call it once the text landed.
function M.take(compiled, random)
	if not compiled.results then return compiled, function() end end
	assert(compiled.pick == M.RANDOM, "a choice is made by the user, not drawn")
	local index = M.draw(#compiled.results, compiled.last, random)
	return compiled.results[index], function() compiled.last = index end
end

return M

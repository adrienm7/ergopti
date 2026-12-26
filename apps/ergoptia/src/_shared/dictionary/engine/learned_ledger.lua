--- _shared/dictionary/engine/learned_ledger.lua

--- ==============================================================================
--- MODULE: Words Counted By A Ledger (Shared)
--- DESCRIPTION:
--- What learned.lua does of words that something else counted, as the typing
--- statistics do for the completions of macOS and Linux. The Windows port is in
--- windows/dictionary/engine/personal.ahk, held to the « complete_personal »
--- vectors of _shared/tests/corpus/dictionary/dictionary_vectors.json.
--- ==============================================================================

local Host = require("dictionary.engine.learned_host")
local Learned = require("dictionary.engine.learned")

local M = {}

--- Adds what a ledger counted of a word: it kept no sentence, so a capital that
--- started one is still there, and counted() settles it.
--- @param memory table Learned memory.
--- @param limits table Learned limits.
--- @param letters table
--- @param word string
--- @param times integer
--- @param day integer
function M.gather(memory, limits, letters, word, times, day)
	if not Learned.is_word(limits, word) or Host.length(word) < limits.shortest then return end
	local known = memory.words[word] or { times = 0, day = day }
	Learned.restore(memory, letters, "", word, known.times + times, math.max(known.day, day))
end

--- Whether the same word is typed more often in small letters or with a capital:
--- « Bonjour » starts sentences, « Pierre » is a name.
local function is_outdone(memory, letters, entry)
	local lower = Host.lower(letters, entry.word)
	local twin = memory.words[lower == entry.word and Learned.title(letters, lower) or lower]
	if twin == nil then return false end
	return twin.times > entry.times or (twin.times == entry.times and lower ~= entry.word)
end

--- The gathered words that begin with what is typed, the most typed first, each
--- in the one form that is typed most.
--- @param memory table Learned memory.
--- @param limits table Learned limits.
--- @param letters table
--- @param typed string
--- @param most integer
--- @return table entries
function M.counted(memory, limits, letters, typed, most)
	local found = {}
	for _, entry in ipairs(Learned.begun(memory, limits, letters, typed)) do
		if #found >= most then break end
		if not is_outdone(memory, letters, entry) then found[#found + 1] = entry end
	end
	return found
end

return M

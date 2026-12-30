--- _shared/dictionary/engine/words/util.lua

--- ==============================================================================
--- MODULE: Words In Context, Shared Helpers (Shared)
--- DESCRIPTION:
--- The constants and small operations every part of the word engine shares,
--- so that each part says them the same way.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")

local M = {}

--- A word this likely is certain: scores are in zipf10, up to here.
M.CERTAIN_SCORE = 90
--- Lower than any score: no answer yet.
M.NEVER = Text.MIN_INT
M.APOSTROPHE = Letters.APOSTROPHE

--- Why a word was corrected.
M.ACCENT = "accent"
M.EDIT = "edit"
M.SPLIT = "split"
M.JOIN = "join"
M.GRAMMAR = "grammar"

function M.min(a, b)
	if a < b then return a end
	return b
end

function M.max(a, b)
	if a > b then return a end
	return b
end

--- Whether a list holds a value.
function M.contains(list, value)
	for i = 1, #list do
		if list[i] == value then return true end
	end
	return false
end

--- Where a list holds a value, from 1, or nil.
function M.index_of(list, value)
	for i = 1, #list do
		if list[i] == value then return i end
	end
	return nil
end

--- The characters from..to (1-based, both included) of a list of characters.
function M.slice(list, from, to)
	return table.concat(list, "", from, to)
end

function M.has_apostrophe(word)
	return word:find(M.APOSTROPHE, 1, true) ~= nil
end

function M.starts_with(text, prefix)
	return text:sub(1, #prefix) == prefix
end

function M.ends_with(word, ending)
	return ending == "" or word:sub(-#ending) == ending
end

function M.ends_with_any(word, endings)
	for _, ending in ipairs(endings) do
		if M.ends_with(word, ending) then return true end
	end
	return false
end

--- An accent typed on purpose is kept; one left out is forgiven.
--- @param letters table Letters.
--- @param typed string
--- @param word string
--- @return boolean
function M.keeps_accents(letters, typed, word)
	local asked_list, given_list = Text.chars(typed), Text.chars(word)
	for i = 1, M.min(#asked_list, #given_list) do
		local asked, given = asked_list[i], given_list[i]
		if asked ~= given then
			if letters:is_accented(asked) then return false end
			if not letters:same_base(asked, given) then return true end
		end
	end
	return true
end

--- What keeps the least cost of each word found, by its place.
--- @param found table place → cost, filled.
--- @return function keep(place, cost)
function M.costs_keeper(found)
	return function(place, cost)
		local known = found[place]
		if known == nil or cost < known then found[place] = cost end
	end
end

--- Where the run of one character that starts at a place ends (the place after it).
function M.end_of_run(list, start)
	local stop = start + 1
	while stop <= #list and list[stop] == list[start] do stop = stop + 1 end
	return stop
end

return M

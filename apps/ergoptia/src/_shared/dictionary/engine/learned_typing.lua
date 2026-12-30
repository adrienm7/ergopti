--- _shared/dictionary/engine/learned_typing.lua

--- ==============================================================================
--- MODULE: Learned Words While Typing (Shared)
--- DESCRIPTION:
--- What the dictionary layers of macOS and Linux ask of the learned words
--- (learned_owner.lua) at a word: its completion, the most typed word first, and what
--- its end teaches.
--- ==============================================================================

local M = {}

local Charset = require("dictionary.engine.charset")
local Learned = require("dictionary.engine.learned_owner")

--- A word that finishes the one typed, as the layers show a completion.
--- @param word string The letters typed.
--- @param output string The whole word.
--- @param ledger table constants.toml [ledger].
--- @return table completion { typed, output, erase, suffix, category, section, accept_label_key }
function M.completion(word, output, ledger)
	return { typed = word, output = output, erase = #Charset.chars(word),
		suffix = output:sub(1, #word) == word and output:sub(#word + 1) or nil,
		category = ledger.category, section = ledger.completion_section, accept_label_key = ledger.accept_label_key }
end

--- The learned word that finishes the one being typed, or nil.
--- @param word string The letters typed.
--- @param constants table constants.toml.
--- @return table|nil completion
function M.ending(word, constants)
	local best = Learned.ending(word)
	if best == nil then return nil end
	local typed, rules = #Charset.chars(word), constants.completion
	if typed < rules.min_prefix_length or #Charset.chars(best) < typed + rules.min_extra_letters then return nil end
	return M.completion(word, best, constants.ledger)
end

--- Teaches a word left as typed.
--- @param text string What is before the cursor, the end of word just typed included.
--- @param word string The word before that end.
--- @param end_char string That end.
function M.left(text, word, end_char)
	Learned.learn(text:sub(1, #text - #end_char - #word), word)
end

return M

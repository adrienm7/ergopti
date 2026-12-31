--- common/dictionary/engine/choices.lua

--- ==============================================================================
--- MODULE: What The User Asked Of The Words (Shared)
--- DESCRIPTION:
--- What the settings of the dictionary group mean, for macOS and Linux: whether
--- the words are needed at all, which ends of a word may correct it, what the
--- engine is told, and what the bubble under the caret offers. The settings are
--- the phone's (manifest section `hotstrings.dictionary`); Windows reads the
--- same rules in windows/dictionary/engine/choices.ahk.
---
--- FEATURES & RATIONALE:
--- 1. `correct` has three answers: « auto » corrects at the end of the word,
---    « offer » shows the correction in the bubble of the completions while the
---    word is typed, « off » leaves mistakes alone.
--- 2. Enter and Tab leave the line, or send it: they correct only when
---    `correct_send` says so, before the key reaches the application.
--- 3. One bubble: a correction asked for comes before the end of the word, and
---    the word after the last one is offered only when nothing is being typed.
--- 4. A word the user never wants (learned_share.lua) is offered by nothing, and no
---    correction writes it.
--- 5. The user's own words (learned_owner.lua) come first, and are never
---    corrected. The word engine decides what teaches: a part of an address or
---    of a path reaches neither store.
--- ==============================================================================

local ConfigKeys = require("settings.engine.keys")
local Learned = require("dictionary.engine.learned_owner")
local LearnedTyping = require("dictionary.engine.learned_typing")
local Written = require("dictionary.engine.written")

local M = {}

--- The configuration path of each setting of the group.
M.PATH = {
	correct = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_CORRECT,
	correct_send = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_CORRECT_SEND,
	grammar = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_GRAMMAR,
	completion = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_COMPLETION,
	learn = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN,
	learn_times = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_TIMES,
	learn_next = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_NEXT,
	words_bold = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_WORDS_BOLD,
	words_mild = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_WORDS_MILD,
	languages = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LANGUAGES,
	disabled_apps = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_DISABLED_APPS,
	next_word = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_NEXT_WORD,
}

--- The ends of a word that leave the line or send it.
M.SENDING = { ["\n"] = true, ["\r"] = true, ["\t"] = true }

--- The characters that never end a word to correct: an apostrophe joins an elision to the next word (« jusqu' »).
local JOINING = { ["'"] = true, ["’"] = true }

--- Whether the words are needed at all.
--- @param settings table The leaves of `hotstrings.dictionary`.
--- @return boolean
function M.needs_words(settings)
	return settings.correct ~= "off" or settings.completion == true
end

--- Whether the words typed are learned: while something uses them, as on the phone.
--- @param settings table
--- @return boolean
function M.learns(settings)
	return settings.learn == true and M.needs_words(settings)
end

--- Why an end of word corrects nothing, or nil when it does.
--- @param settings table
--- @param terminator string The character that ends the word.
--- @return string|nil
function M.correction_refusal(settings, terminator)
	if settings.correct ~= "auto" then return "off" end
	if JOINING[terminator] then return "not_a_word_end" end
	if M.SENDING[terminator] and not settings.correct_send then return "not_a_word_end" end
	return nil
end

--- What the engine itself is told (word_owner.lua configure()).
--- @param settings table
--- @return table
function M.engine_choices(settings)
	return { grammar = settings.grammar, words_mild = settings.words_mild, learn_times = settings.learn_times,
		completion = settings.completion }
end

--- A word left as typed teaches, when the settings let it: the word engine until the program stops, then the words kept.
--- The caller answers for the field: an ordinary one, in no private window.
--- @param settings table
--- @param words table word_owner.lua, ready: what it refuses to learn, a part of an address, is not kept.
--- @param before string The text before the cursor, without the end of word.
--- @param word string The word it ends with, waiting dots and colons aside.
--- @param ended_by string That end of word.
function M.teach(settings, words, before, word, ended_by)
	if not M.learns(settings) then return end
	if words.learn(before, ended_by) then LearnedTyping.left(Written.judged(before), word, "") end
end

--- A correction, unless it writes a word the user never wants.
--- @param correction table|nil What the word engine answered.
--- @return table|nil
function M.wanted(correction)
	return correction and Learned.proposes(correction.text) and correction or nil
end

--- A word of the engine, unless the user never wants it.
--- @param word string|nil
--- @return string|nil
local function wanted_word(word)
	return word and Learned.proposes(word) and word or nil
end

--- Whether something can be offered in the bubble.
--- @param settings table
--- @return boolean
function M.offers(settings)
	return settings.completion == true or settings.correct == "offer"
end

--- What the bubble offers for the text before the cursor.
--- @param words table word_owner.lua, ready.
--- @param settings table
--- @param word string|nil The letters typed of the word, nil when none is being typed.
--- @param before string The text before the cursor.
--- @param constants table constants.toml.
--- @return table|nil offer { output, erase, suffix = the letters to add when the ones typed are its start,
---   typed, category, section, accept_label_key }
function M.offer(words, settings, word, before, constants)
	local ledger = constants.ledger
	if word == nil then
		if not (settings.completion and settings.learn_next) then return nil end
		local following = Learned.next_word(before) or wanted_word(words.next_word(before))
		return following and LearnedTyping.completion("", following, ledger) or nil
	end
	if settings.correct == "offer" and not Learned.owns(word) then
		local correction = M.wanted(words.offer(before, settings.words_bold))
		-- A correction may reach back over the word before (« la homme » → « l’homme »): what is erased is what the
		-- text reads, so the letters typed are taken from it.
		if correction then
			return { typed = correction.word, output = correction.text, erase = correction.erase, category = ledger.category,
				section = ledger.correction_section, accept_label_key = ledger.accept_label_key }
		end
	end
	if not settings.completion then return nil end
	local own = LearnedTyping.ending(word, constants)
	if own then return own end
	local best = wanted_word(words.best_ending(word, before, settings.words_bold))
	return best and LearnedTyping.completion(word, best, ledger) or nil
end

return M

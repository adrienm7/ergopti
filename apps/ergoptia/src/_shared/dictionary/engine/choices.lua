--- _shared/dictionary/engine/choices.lua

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
--- ==============================================================================

local ConfigKeys = require("settings.engine.keys")

local M = {}

--- The configuration path of each setting of the group.
M.PATH = {
	correct = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_CORRECT,
	correct_send = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_CORRECT_SEND,
	grammar = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_GRAMMAR,
	completion = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_COMPLETION,
	learn_times = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_TIMES,
	learn_next = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LEARN_NEXT,
	words_bold = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_WORDS_BOLD,
	words_mild = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_WORDS_MILD,
	languages = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_LANGUAGES,
	disabled_apps = ConfigKeys.KEY.HOTSTRINGS_DICTIONARY_DISABLED_APPS,
}

--- The ends of a word that leave the line or send it.
M.SENDING = { ["\n"] = true, ["\r"] = true, ["\t"] = true }

--- The characters that never end a word to correct: an apostrophe joins an elision to the next word (« jusqu' »).
local JOINING = { ["'"] = true, ["’"] = true }

local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

--- Counts code points.
local function codepoints(text)
	local count = 0
	for _ in text:gmatch(CODEPOINT) do count = count + 1 end
	return count
end

--- Whether the words are needed at all.
--- @param settings table The leaves of `hotstrings.dictionary`.
--- @return boolean
function M.needs_words(settings)
	return settings.correct ~= "off" or settings.completion == true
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
	return { grammar = settings.grammar, words_mild = settings.words_mild, learn_times = settings.learn_times }
end

--- The text whose last word is judged at an end of word: the dots and colons that waited there are left out, since the
--- word before them is judged only now (service.lua correct()).
--- @param before string The text before the cursor, without that end of word.
--- @return string
function M.judged(before)
	return (before:gsub("([^%s.:])[.:]+$", "%1"))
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
--- @param ledger table The [ledger] of constants.toml.
--- @return table|nil offer { output, erase, suffix = the letters to add when the ones typed are its start,
---   typed, category, section, accept_label_key }
function M.offer(words, settings, word, before, ledger)
	local function made(typed, output, section)
		return { typed = typed, output = output, erase = codepoints(typed),
			suffix = output:sub(1, #typed) == typed and output:sub(#typed + 1) or nil,
			category = ledger.category, section = section, accept_label_key = ledger.accept_label_key }
	end
	if word == nil then
		if not (settings.completion and settings.learn_next) then return nil end
		local following = words.next_word(before)
		return following and made("", following, ledger.completion_section) or nil
	end
	if settings.correct == "offer" then
		local correction = words.offer(before, settings.words_bold)
		-- A correction may reach back over the word before (« la homme » → « l’homme »): what is erased is what the
		-- text reads, so the letters typed are taken from it.
		if correction then
			local offer = made(correction.word, correction.text, ledger.correction_section)
			offer.erase, offer.suffix = correction.erase, nil
			return offer
		end
	end
	if not settings.completion then return nil end
	local best = words.best_ending(word, before, settings.words_bold)
	return best and made(word, best, ledger.completion_section) or nil
end

return M

--- _shared/hotstrings/engine/matcher/sentence_language.lua

--- ==============================================================================
--- MODULE: Language Of The Sentence Being Typed
--- DESCRIPTION:
--- « Je tape aussi en anglais » keeps an entry out when an English word fires it
--- (language_conflicts.lua), which costs a French writer « même », « plaît » and
--- about seventy other corrections. The words already typed say which language the
--- sentence is in, so such an entry fires again where they rule its languages out.
---
--- THE RULE, on the last `context_words` words of the sentence before the trigger:
---   - a word none of the entry's languages uses (« dans », for an entry tagged
---     English) speaks for every language that has it;
---   - a word one of them uses (« with ») rules out every language that lacks it,
---     and a word both have (« on ») says nothing;
---   - the entry is released when `evidence_words` different words speak for one
---     language that nothing ruled out, or a single one right before the trigger
---     (« le meme », never « Las Vegas hotel »);
---   - a word in capitals speaks for no language: « UN » is no French article.
--- A sentence start has no such words, so the entry stays out there: a missing
--- correction is a smaller harm than a wrong one.
---
--- FEATURES & RATIONALE:
--- 1. Asked only of an entry that matched and that a typed language keeps out:
---    an ordinary key never reaches this module.
--- 2. A quotation opens a sentence of its own, whose language may differ.
--- 3. Windows runs its twin, expander/sentence_language.ahk; both replay
---    _shared/tests/corpus/hotstrings/language_conflicts_vectors.json.
--- ==============================================================================

local Data = require("hotstrings.engine.matcher.function_words_data")
local TextUtils = require("core.text.engine.utils_core")

local M = {}

-- Bytes read before the trigger: more than `context_words` long words take.
local TAIL_BYTES = 400

-- Where a sentence, or a quotation of another language, starts.
local BREAKS = {}
for _, char in ipairs({ ".", "!", "?", "…", ":", ";", "(", ")", "«", "»", "“", "”", "\"", "\n", "\r", "\t" }) do
	BREAKS[char] = true
end

-- word -> language -> true
local OWNERS = {}
for language, words in pairs(Data.languages) do
	for word in words:gmatch("%S+") do
		OWNERS[word] = OWNERS[word] or {}
		OWNERS[word][language] = true
	end
end

--- Whether a character is a letter: ASCII, or U+00C0 to U+07FF but for × and ÷.
--- @param char string One UTF-8 character.
--- @return boolean
local function is_letter(char)
	if #char == 1 then return char:match("%a") ~= nil end
	return #char == 2 and char:byte() >= 0xC3 and char ~= "×" and char ~= "÷"
end

--- The whole words of the sentence before the trigger, the last ones.
--- @param before string The text before the trigger.
--- @return table words { text = lowercase, capitals = boolean }, in order, `context_words` at most.
local function context(before)
	local words, letters, small = {}, {}, false
	local clipped = #before > TAIL_BYTES
	for char in before:sub(-TAIL_BYTES):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		if is_letter(char) then
			local lower = TextUtils.trig_lower(char)
			small = small or lower == char
			letters[#letters + 1] = lower
		else
			-- The first word of a clipped text may lack its start.
			if #letters > 0 and not clipped then
				words[#words + 1] = { text = table.concat(letters), capitals = #letters > 1 and not small }
			end
			if BREAKS[char] then words = {} end
			letters, small, clipped = {}, false, false
		end
	end
	-- Letters left over belong to the word the trigger ends.
	local first = math.max(1, #words - Data.context_words + 1)
	return { (table.unpack or unpack)(words, first) }
end

--- Whether one of the entry's languages uses a word.
--- @param owners table language -> true
--- @param conflicts table The entry's checked tag.
--- @return boolean
local function shares_language(owners, conflicts)
	for _, language in ipairs(conflicts) do
		if owners[language] then return true end
	end
	return false
end

--- What the words of a sentence say about its language.
--- @param words table context's result.
--- @param conflicts table The entry's checked tag.
--- @return table evidence language -> how many different words speak for it.
--- @return table ruled_out language -> true
--- @return table beside The owners of the last word, when it speaks for a language.
local function weigh(words, conflicts)
	local evidence, ruled_out, seen, beside = {}, {}, {}, {}
	for index, word in ipairs(words) do
		local owners = OWNERS[word.text] or {}
		if shares_language(owners, conflicts) then
			for language in pairs(Data.languages) do ruled_out[language] = ruled_out[language] or not owners[language] end
		elseif not word.capitals then
			if index == #words then beside = owners end
			local weight = seen[word.text] and 0 or 1
			for language in pairs(owners) do evidence[language] = (evidence[language] or 0) + weight end
			seen[word.text] = true
		end
	end
	return evidence, ruled_out, beside
end

--- Whether the sentence is in a language where no word fires the entry.
--- @param before string The text before the trigger.
--- @param conflicts table The entry's checked tag: the languages with a word that fires it.
--- @return boolean
function M.releases(before, conflicts)
	local evidence, ruled_out, beside = weigh(context(before), conflicts)
	for language, count in pairs(evidence) do
		if not ruled_out[language] and (count >= Data.evidence_words or beside[language]) then return true end
	end
	return false
end

return M

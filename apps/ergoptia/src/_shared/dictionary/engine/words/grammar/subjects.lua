--- _shared/dictionary/engine/words/grammar/subjects.lua

--- ==============================================================================
--- MODULE: Words In Context, A Noun As A Subject (Shared)
--- DESCRIPTION:
--- The noun that is the subject of what follows it, read as the pronoun that
--- stands for it (Subjects.java): after « la voiture » the rules of « elle »
--- apply, after « les enfants » those of a plural. The rules are the
--- noun_subjects lines of a language in context.toml; a language without them
--- has pronouns alone.
--- ==============================================================================

local Rules = require("dictionary.engine.words.data.rules")
local Context = require("dictionary.engine.words.context")
local Text = require("dictionary.engine.words.text")
local U = require("dictionary.engine.words.util")

local M = {}
local Subjects = {}
Subjects.__index = Subjects

--- Joins the words that tell something together: « elle_est ».
M.JOINED = "_"
--- After an article that tells something only before a consonant.
local CONSONANT = "+"
--- Before what is an ending in noun_genders: « -tion ».
local ENDING = "-"
--- What noun_subjects calls a noun whose article tells no gender, alone and in the plural.
local GENDERLESS, GENDERLESS_PLURAL = "@", "@s"
--- The most words one of these names holds.
local LONGEST = 4
local PLURALS = { "s", "x" }
M.PLURALS = PLURALS

local ends_with_any = U.ends_with_any




-- ===================================
-- ===================================
-- ======= 1/ Reading ================
-- ===================================
-- ===================================

local function set_of(rules, key)
	local set = {}
	for _, word in ipairs(rules:texts(key)) do set[word] = true end
	return set
end

--- The pronouns, alone then in the plural, of a noun or of an ending that tells its gender by itself; and the bytes of
--- the longest ending.
local function genders_of(rules, prefix)
	local genders, longest = {}, 0
	for _, line in ipairs(rules:texts(prefix .. "noun_genders")) do
		local words = Rules.split(line, " ")
		local both = { words[1], words[2] }
		for i = 3, #words do
			genders[words[i]] = both
			if words[i]:sub(1, 1) == ENDING then longest = math.max(longest, #words[i] - 1) end
		end
	end
	return genders, longest
end

--- What a language says of its nouns: the pronoun each article makes of its noun, before any letter then before a
--- consonant only (« mon père » is « il », « mon amie » is not), and the words that leave a noun out.
local function language_of(rules, prefix)
	local language = { pronouns = {}, before_consonant = {}, has_nouns = false }
	for _, line in ipairs(rules:texts(prefix .. "noun_subjects")) do
		local words = Rules.split(line, " ")
		language.has_nouns = true
		for i = 2, #words do
			if words[i]:sub(-1) == CONSONANT then language.before_consonant[words[i]:sub(1, -2)] = words[1]
			else language.pronouns[words[i]] = words[1] end
		end
	end
	language.genders, language.longest_ending = genders_of(rules, prefix)
	language.vowels = set_of(rules, prefix .. "conjugation_vowels")
	-- What may stand before the article: elsewhere the noun may be no subject (« la mère des enfants est »).
	language.after = set_of(rules, prefix .. "noun_subjects_after")
	-- The small words that may stand between a noun and its verb.
	language.between = set_of(rules, prefix .. "noun_subjects_between")
	-- Nouns that tell no number: « la plupart sont ».
	language.never = set_of(rules, prefix .. "noun_subjects_not")
	-- What parts a subject from its verb and tells nothing: « elle n’est ».
	language.negations = set_of(rules, prefix .. "negations")
	return language
end

--- @param rules table Rules.
--- @param vocabularies table The vocabularies words are offered in.
--- @param letters table Letters.
--- @return table
function M.new(rules, vocabularies, letters)
	local self = setmetatable({ languages = {}, letters = letters }, Subjects)
	for _, vocabulary in ipairs(vocabularies) do
		self.languages[vocabulary.language] = language_of(rules, "languages." .. vocabulary.language .. ".")
	end
	return self
end




-- ===================================
-- ===================================
-- ======= 2/ Questions ==============
-- ===================================
-- ===================================

--- Whether a word may be a noun: « ce que » holds none.
local function is_noun(language, word)
	return word ~= "" and word:sub(-#U.APOSTROPHE) ~= U.APOSTROPHE and not language.never[word]
		and not language.after[word] and language.pronouns[word] == nil
end

local function is_plural(word) return ends_with_any(word, PLURALS) end

--- The pronoun of a noun whose article tells no gender: what the noun tells by itself, or the same.
local function gendered(language, pronoun, noun)
	local is_in_plural = pronoun == GENDERLESS_PLURAL
	if not is_in_plural and pronoun ~= GENDERLESS then return pronoun end
	local one = is_in_plural and is_plural(noun) and noun:sub(1, -2) or noun
	-- « les cours » are no « cour ».
	local both = language.genders[noun] or language.genders[one]
	local size = math.min(language.longest_ending, #one - 1)
	while both == nil and size > 0 do
		both = language.genders[ENDING .. one:sub(-size)]
		size = size - 1
	end
	return both and both[is_in_plural and 2 or 1] or pronoun
end

--- The pronoun that stands for a noun and its article, or nil when these words are no subject.
--- @param at integer How many words before the typed one the noun is, 0 for the previous one.
--- @return string|nil
function Subjects:pronoun_of(vocabulary, context, at)
	local language = self.languages[vocabulary.language]
	if not language.has_nouns then return nil end
	local noun = context:back(at)
	if not is_noun(language, noun) then return nil end
	local article = context:back(at + 1)
	local pronoun = language.pronouns[article]
	local apart = language.before_consonant[article]
	if apart ~= nil and not language.vowels[self.letters:fold(Text.chars(noun)[1])] then pronoun = apart end
	local before = at + 2
	-- « les petites voitures »: what stands between them agrees with the noun.
	if pronoun == nil and is_plural(noun) and is_plural(article) then
		pronoun = language.pronouns[context:back(at + 2)]
		before = at + 3
	end
	local opening = context:back(before)
	if opening == Context.START or language.after[opening] then return gendered(language, pronoun, noun) end
	return nil
end

--- Whether the two words before are an article and its noun, in the plural: « des voitures ».
function Subjects:is_plural_group(vocabulary, context)
	local language = self.languages[vocabulary.language]
	return is_noun(language, context.second) and is_plural(context.second) and is_plural(context.first)
		and language.pronouns[context.first] ~= nil
end

--- Whether a small word may stand between a noun and its verb: « les gens se parlent ».
function Subjects:is_between(vocabulary, word)
	return self.languages[vocabulary.language].between[word] == true
end

--- The words that end at a place as names of context.toml, the longest last: « est », « elle_est ». A noun is its
--- pronoun, and a negation is left out.
--- @return table
function Subjects:names(vocabulary, context, at)
	local negations = self.languages[vocabulary.language].negations
	local name = context:back(at)
	local names = { name }
	local i = at + 1
	while #names < LONGEST do
		local word = context:back(i)
		if word == "" then break end
		if not negations[word] then
			local pronoun = self:pronoun_of(vocabulary, context, i)
			name = (pronoun or word) .. M.JOINED .. name
			names[#names + 1] = name
			if pronoun ~= nil or word == Context.START or word == Context.BREAK then break end
		end
		i = i + 1
	end
	return names
end

return M

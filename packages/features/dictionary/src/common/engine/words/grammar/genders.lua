--- common/dictionary/engine/words/grammar/genders.lua

--- ==============================================================================
--- MODULE: Words In Context, The Gender Of A Noun (Shared)
--- DESCRIPTION:
--- The form a noun asks of the word before it, by its gender and number
--- (Genders.java): « die schönen Frau » is « die schöne Frau », « ein schönes
--- Tag » is « ein schöner Tag », « de huis » is « het huis ». The classes of the
--- nouns are the @nouns section of context.txt (word-nouns.cjs), the rules the
--- noun_endings and noun_articles lines of context.toml; a noun of no class, or
--- of two that ask for different forms, leaves the word as it is.
--- ==============================================================================

local Rules = require("dictionary.engine.words.data.rules")
local Context = require("dictionary.engine.words.context")

local M = {}
local Genders = {}
Genders.__index = Genders

--- The reason of what these rules change, the name of its margin in context.toml.
M.REASON = "gender"

--- A rule: after « die », before a noun of class f, an adjective ends in « e ».
local function rules_of(rules, key)
	local found = {}
	for _, line in ipairs(rules:texts(key)) do
		local parts = Rules.split(line, " ")
		if #parts ~= 3 then error("a noun rule is three words: " .. line, 3) end
		found[#found + 1] = { word = parts[1], class = parts[2], result = parts[3] }
	end
	return found
end

--- Reads the rules of the languages that have some.
function M.new(rules, vocabularies)
	local self = setmetatable({ languages = {}, stem = rules:number("correction.min_stem") }, Genders)
	for _, vocabulary in ipairs(vocabularies) do
		local prefix = "languages." .. vocabulary.language .. "."
		local language = {
			endings = rules_of(rules, prefix .. "noun_endings"),
			articles = rules_of(rules, prefix .. "noun_articles"),
			-- The endings an adjective takes: a word whose stem lacks one is no adjective (« die haben »).
			forms = rules:texts(prefix .. "noun_forms"),
			-- The words that take their own ending, whatever the noun: « die deine Freunde » is a question.
			left = {},
		}
		for _, word in ipairs(rules:texts(prefix .. "noun_left")) do language.left[word] = true end
		-- A rule of a class its nouns lack would never apply: the data and the rules are of two versions.
		for _, list in ipairs({ language.endings, language.articles }) do
			for _, rule in ipairs(list) do
				if not vocabulary:has_noun_class(rule.class) then
					error(vocabulary.language .. ": no noun of class « " .. rule.class .. " »", 2)
				end
			end
		end
		if #language.endings > 0 or #language.articles > 0 then self.languages[vocabulary.language] = language end
	end
	return self
end

local function is_noun(vocabulary, word)
	local place = vocabulary:place_of(word)
	return place >= 0 and vocabulary:is_noun(place)
end

local function agreement(vocabulary, form)
	if vocabulary:place_of(form) < 0 then return nil end
	return { form = form, reason = M.REASON, is_sure = false }
end

--- The longest ending of the typed word that a rule of the article gives, or nil.
local function typed_ending(language, article, typed)
	local ending = nil
	for _, rule in ipairs(language.endings) do
		local is_longer = ending == nil or #rule.result > #ending
		if rule.word == article and typed:sub(-#rule.result) == rule.result and is_longer then ending = rule.result end
	end
	return ending
end

--- The one ending the article and the noun ask for, or nil when they ask none or two.
local function asked_ending(language, vocabulary, article, noun)
	local asked = nil
	for _, rule in ipairs(language.endings) do
		if rule.word == article and vocabulary:is_noun(noun, rule.class) then
			if asked ~= nil and asked ~= rule.result then return nil end
			asked = rule.result
		end
	end
	return asked
end

--- Whether a stem takes every ending of an adjective: « hab » lacks « habes », so « die haben » is no adjective.
local function takes_every_form(language, vocabulary, start)
	for _, form in ipairs(language.forms) do
		if vocabulary:place_of(start .. form) < 0 then return false end
	end
	return true
end

--- The ending the noun asks of an adjective between it and its article.
function Genders:adjective(language, vocabulary, context, typed, noun)
	-- « Studenten, die schriftliche Aufgaben mögen »: after a comma or a noun, « die » starts what tells of it.
	if context.first == Context.BREAK or is_noun(vocabulary, context.first) then return nil end
	if language.left[typed] or is_noun(vocabulary, typed) then return nil end
	local ending = typed_ending(language, context.second, typed)
	if ending == nil or #typed - #ending < self.stem then return nil end
	local start = typed:sub(1, #typed - #ending)
	if not takes_every_form(language, vocabulary, start) then return nil end
	local asked = asked_ending(language, vocabulary, context.second, noun)
	if asked == nil or asked == ending then return nil end
	return agreement(vocabulary, start .. asked)
end

--- The form the next word asks of the typed one, or nil when it agrees, nothing is known or two forms could be meant.
--- @param typed string The word, in lower case.
--- @param next_word string The word after it, in lower case.
--- @return table|nil { form, reason, is_sure }, as Conjugations:agreeing() answers.
function Genders:agreeing(vocabulary, context, typed, next_word)
	local language = self.languages[vocabulary.language]
	local noun = vocabulary:place_of(next_word)
	if language == nil or noun < 0 or not vocabulary:is_noun(noun) then return nil end
	for _, rule in ipairs(language.articles) do
		if rule.word == typed and vocabulary:is_noun(noun, rule.class) then return agreement(vocabulary, rule.result) end
	end
	return self:adjective(language, vocabulary, context, typed, noun)
end

return M

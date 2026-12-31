--- common/dictionary/engine/words/grammar/agree.lua

--- ==============================================================================
--- MODULE: Words In Context, A Verb That Agrees (Shared)
--- DESCRIPTION:
--- Whether the words are made to agree with each other, and the form of a
--- verb that agrees with its subject once the next word is known: « tu a
--- fait » is « tu as fait » (WordEngine.java's agreeing()). The rules are
--- those of grammar/conjugations.lua; the words around must find that form likelier.
--- Methods of the engine.
--- ==============================================================================

local Homophones = require("dictionary.engine.words.homophones")
local Letters = require("dictionary.engine.words.data.letters")
local Place = require("dictionary.engine.words.place")
local U = require("dictionary.engine.words.util")

local M = {}

local NEVER = U.NEVER

--- Turns on or off what makes the words agree with each other: the verb with its subject, and the endings that the
--- word before allows alone (« vous avez mangé », « des voitures »).
--- @param on boolean
function M:set_grammar(on)
	if type(on) ~= "boolean" then error("grammar is on or off: " .. tostring(on), 2) end
	self.grammar = on
end

--- Whether the language names words that are mixed up with this one, or the words before allow another ending of it.
local function has_alike(self, vocabulary, context, typed)
	local homophones = self.homophones
	if #homophones:mixed(vocabulary, typed).list > 0 then return true end
	for _, group in ipairs(Homophones.RULES) do
		if #homophones:after(context, group, vocabulary, typed).list > 0 then return true end
	end
	return false
end

--- Whether a word may disagree with the words around it, before they are weighed: a question a computer asks of the
--- word before the last one at each end of word, which must cost next to nothing.
--- @param context table The context of that word.
--- @param next_word string The word after it, in lower case.
--- @return boolean
function M:could_agree(context, next_word)
	local typed = self.letters:to_lower(context.typed)
	if not self.grammar or typed == nil then return false end
	for _, vocabulary in ipairs(self.languages) do
		if vocabulary:place_of(typed) >= 0 and (has_alike(self, vocabulary, context, typed)
			or self.conjugations:agreeing(vocabulary, context, typed, next_word)) then
			return true
		end
	end
	return false
end

--- Whether the language names two words as mixed up: « a » and « à » tell nothing of a person.
local function is_mixed(self, typed, other)
	local letters = self.letters
	local lower, given = letters:to_lower(typed), letters:to_lower(other)
	for _, vocabulary in ipairs(self.languages) do
		if given ~= nil and self.homophones:mixed(vocabulary, lower).has[given] then return true end
	end
	return false
end

--- Whether a word may stand between a subject and its verb.
local function is_between(self, word)
	local lower = self.letters:to_lower(word)
	for _, vocabulary in ipairs(self.languages) do
		if lower ~= nil and self.conjugations:is_between(vocabulary, lower) then return true end
	end
	return false
end

--- Whether the form that agrees is what a word becomes, and not what the words around alone say of it.
--- @param typed string The word, as typed.
--- @param alone table|nil What the words around say.
--- @param agreed table|nil What agreeing() answers.
--- @return boolean
function M:is_agreed(typed, alone, agreed)
	if agreed == nil then return false end
	if alone == nil then return true end
	-- « on es voit » is « les », that stands before the verb.
	if is_between(self, alone.text) then return false end
	if agreed.is_sure then return true end
	-- « il ai » is « il a »: a verb after its pronoun tells more than a slip that wrote « ait ».
	local tells_more = agreed.is_firm
	if alone.kind == U.ACCENT then tells_more = not is_mixed(self, typed, alone.text) end
	return tells_more or agreed.text == self.letters:to_lower(alone.text)
end

--- The form that agrees, of the word as typed or as its accents make it: « yo esta », « tu etait » are verbs once the words
--- around gave the accent back.
--- @param alone table|nil What the words around say.
function M:agreeing_accented(context, alone, next_word, beyond, strength)
	local typed = self.letters:to_lower(context.typed)
	if typed == nil or self.user:is_kept(typed) then return nil end
	local accented = alone ~= nil and alone.kind == U.ACCENT and self.letters:to_lower(alone.text) or typed
	local agreed = self:agreeing(context, accented, next_word, beyond, strength)
	if agreed ~= nil or accented == typed then return agreed end
	return self:agreeing(context, typed, next_word, beyond, strength)
end

--- The form of a verb that agrees with its subject (« tu a » is « tu as »), when it is likelier there.
--- @param typed string The verb, in lower case: the word of the context, or that word with its accents.
function M:agreeing(context, typed, next_word, beyond, strength)
	-- Only the next word tells that the subject was no question's: « tu as… », « as-tu ».
	if not self.grammar or next_word == nil or self.letters:shape(context.typed) ~= Letters.LOWER then return nil end
	local best, most = nil, NEVER
	for _, vocabulary in ipairs(self.languages) do
		local own = vocabulary:place_of(typed)
		local agreement = nil
		if own >= 0 then
			agreement = self.conjugations:agreeing(vocabulary, context, typed, next_word)
				or self.genders:agreeing(vocabulary, context, typed, next_word)
		end
		if agreement ~= nil then
			local place = Place.judged(self, vocabulary, context, self.user:after(context.second), next_word)
			if beyond ~= nil then place:reaching(beyond) end
			if self:is_listed(typed) then place:for_anyone() end
			local word = vocabulary:place_of(agreement.form)
			local gained = place:score(word) - place:score(own)
			if gained >= self:margin(vocabulary, agreement.reason, strength) and gained > most then
				most = gained
				best = { text = vocabulary:shown_of(word), kind = U.GRAMMAR, is_sure = agreement.is_sure,
					is_firm = agreement.is_firm }
			end
		end
	end
	return best
end

return M

--- _shared/dictionary/engine/words/grammar/agree.lua

--- ==============================================================================
--- MODULE: Words In Context, A Verb That Agrees (Shared)
--- DESCRIPTION:
--- Whether the words are made to agree with each other, and the form of a
--- verb that agrees with its subject once the next word is known: « tu a
--- fait » is « tu as fait » (WordEngine.java's agreeing()). The rules are
--- those of grammar/conjugations.lua; the words around must find that form likelier.
--- Methods of the engine.
--- ==============================================================================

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

--- Whether a word may be a verb that disagrees with its subject, before the words around are weighed: a question a
--- computer asks of the word before the last one at each end of word, which must cost next to nothing.
--- @param context table The context of that word.
--- @param next_word string The word after it, in lower case.
--- @return boolean
function M:could_agree(context, next_word)
	local typed = self.letters:to_lower(context.typed)
	if not self.grammar or typed == nil then return false end
	for _, vocabulary in ipairs(self.languages) do
		if vocabulary:place_of(typed) >= 0 and self.conjugations:agreeing(vocabulary, context, typed, next_word) then
			return true
		end
	end
	return false
end

--- The form of a verb that agrees with its subject (« tu a » is « tu as »), when it is likelier there.
function M:agreeing(context, next_word, beyond, strength)
	local letters = self.letters
	local typed = letters:to_lower(context.typed)
	-- Only the next word tells that the subject was no question's: « tu as… », « as-tu ».
	if not self.grammar or next_word == nil or typed == nil or letters:shape(context.typed) ~= Letters.LOWER
		or self.user:is_kept(typed) then
		return nil
	end
	local best, most = nil, NEVER
	for _, vocabulary in ipairs(self.languages) do
		local own = vocabulary:place_of(typed)
		local form = nil
		if own >= 0 then form = self.conjugations:agreeing(vocabulary, context, typed, next_word) end
		if form ~= nil then
			local place = Place.judged(self, vocabulary, context, self.user:after(context.second), next_word)
			if beyond ~= nil then place:reaching(beyond) end
			if self:is_listed(typed) then place:for_anyone() end
			local word = vocabulary:place_of(form)
			local gained = place:score(word) - place:score(own)
			if gained >= self:margin(vocabulary, "conjugated", strength) and gained > most then
				most = gained
				best = { text = vocabulary:shown_of(word), kind = U.GRAMMAR }
			end
		end
	end
	return best
end

return M

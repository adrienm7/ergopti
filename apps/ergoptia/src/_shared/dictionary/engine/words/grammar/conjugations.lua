--- _shared/dictionary/engine/words/grammar/conjugations.lua

--- ==============================================================================
--- MODULE: Words In Context, A Verb And Its Subject (Shared)
--- DESCRIPTION:
--- The verb right after its subject takes the person of that subject
--- (Conjugations.java): « tu a fait » is « tu as fait », « he go » is « he
--- goes ». The rules are the conjugation_ lines of a language in
--- context.toml; a language without them is left alone. Only a sure answer is
--- given: no subject, two forms that could be meant, or a question that puts
--- the subject after its verb, and there is none.
--- ==============================================================================

local Rules = require("dictionary.engine.words.data.rules")
local Context = require("dictionary.engine.words.context")
local Text = require("dictionary.engine.words.text")
local U = require("dictionary.engine.words.util")

local M = {}
local Conjugations = {}
Conjugations.__index = Conjugations

--- A person a line of forms leaves alone.
local NONE = "*"
--- No ending at all.
local BARE = "-"
--- Before a form that is told only: it is never written for another one.
local TOLD = "?"
--- Before what the stem of a line of endings must end with: « ~s|sh ».
local STEM = "~"
--- Between the forms that are all right for one person, the first one written for a wrong one.
local EITHER = "|"

local length = Text.length
local contains, ends_with, ends_with_any = U.contains, U.ends_with, U.ends_with_any




-- ===================================
-- ===================================
-- ======= 1/ Endings ================
-- ===================================
-- ===================================

--- The letters of an ending, « » for BARE.
local function letters_of(form)
	if form == BARE then return "" end
	return form
end




-- ===================================
-- ===================================
-- ======= 2/ Reading ================
-- ===================================
-- ===================================

--- The forms one person may take, as a line of context.toml writes them.
local function slot_of(text)
	if text == NONE then return { forms = {}, written = false, none = true } end
	local written = text:sub(1, 1) ~= TOLD
	local forms = text
	if not written then forms = text:sub(2) end
	return { forms = Rules.split(forms, EITHER), written = written, none = false }
end

--- One verb, or the endings of many: what the verb itself ends with (nil for any) or what its stem ends with, then a
--- slot per person.
local function line_of(text, is_endings, persons)
	local parts = Rules.split(text, " ")
	local first = 1
	local line = { slots = {} }
	if is_endings then
		first = 2
		if parts[1]:sub(1, 1) == STEM then
			line.stems = Rules.split(parts[1]:sub(2), EITHER)
		elseif parts[1] ~= NONE then
			line.lemma = parts[1]
		end
	end
	for i = first, #parts do line.slots[#line.slots + 1] = slot_of(parts[i]) end
	if #line.slots ~= persons then
		error("conjugation « " .. text .. " »: one form for each of " .. persons .. " persons", 3)
	end
	return line
end

--- What a language says of its verbs.
local function language_of(rules, prefix)
	local language = { persons = {}, elided = {}, elided_forms = {}, verbs = {}, endings = {} }
	for _, line in ipairs(rules:texts(prefix .. "persons")) do language.persons[#language.persons + 1] = Rules.split(line, " ") end
	for _, name in ipairs({ "openers", "not_after", "between", "kept", "vowels", "inverted" }) do
		language[name] = rules:texts(prefix .. name)
	end
	language.moods = rules:texts(prefix .. "moods_after")
	for _, pair in ipairs(rules:texts(prefix .. "elided")) do
		local two = Rules.split(pair, " ")
		language.elided[two[1]] = two[2]
		language.elided_forms[two[2]] = true
	end
	local persons = #language.persons
	for _, line in ipairs(rules:texts(prefix .. "verbs")) do language.verbs[#language.verbs + 1] = line_of(line, false, persons) end
	for _, line in ipairs(rules:texts(prefix .. "endings")) do
		language.endings[#language.endings + 1] = line_of(line, true, persons)
	end
	return language
end

local function person_of(language, word)
	for i, subjects in ipairs(language.persons) do
		if contains(subjects, word) then return i end
	end
	return nil
end

--- @param rules table Rules.
--- @param vocabularies table The vocabularies words are offered in.
--- @param letters table Letters.
--- @return table
function M.new(rules, vocabularies, letters)
	local self = setmetatable({ languages = {}, letters = letters, stem = rules:number("correction.min_stem") }, Conjugations)
	for _, vocabulary in ipairs(vocabularies) do
		local prefix = "languages." .. vocabulary.language .. ".conjugation_"
		if #rules:texts(prefix .. "persons") > 0 then self.languages[vocabulary.language] = language_of(rules, prefix) end
	end
	return self
end




-- ===================================
-- ===================================
-- ======= 3/ Questions ==============
-- ===================================
-- ===================================

--- Adds the form of a line for a person when the typed one is another person's.
--- @param typed string The form, or the ending, the user wrote.
--- @param start string What stands before the ending: « » for a whole verb.
--- @param state table { found = ordered set, agrees = boolean }: agrees is set when the typed form is right.
--- @return boolean Whether the line holds the typed form.
local function forms_of(line, person, typed, start, state)
	local bare = typed
	if typed == "" then bare = BARE end
	local is_held = false
	for _, slot in ipairs(line.slots) do
		if contains(slot.forms, bare) then is_held = true end
	end
	local own = line.slots[person]
	if not is_held or own.none then return is_held end
	if contains(own.forms, bare) then
		state.agrees = true
	elseif own.written then
		local form = start .. letters_of(own.forms[1])
		if not state.found[form] then
			state.found[form] = true
			state.list[#state.list + 1] = form
		end
	end
	return true
end

--- Calls found(ending, start) for each ending of a line the word ends with, its stem long enough, until it answers
--- true; whether one did.
function Conjugations:each_ending(line, word, found)
	local word_length = length(word)
	for _, slot in ipairs(line.slots) do
		for _, form in ipairs(slot.forms) do
			local stop = letters_of(form)
			if ends_with(word, stop) and word_length - length(stop) >= self.stem
				and found(stop, word:sub(1, #word - #stop)) then
				return true
			end
		end
	end
	return false
end

--- Whether a word is a form of a verb the lines know: « vas » in « vas-tu », « parles » in « parles-tu ».
function Conjugations:is_verb(language, vocabulary, word)
	for _, line in ipairs(language.verbs) do
		for _, slot in ipairs(line.slots) do
			if contains(slot.forms, word) then return true end
		end
	end
	for _, line in ipairs(language.endings) do
		if line.lemma ~= nil
			and self:each_ending(line, word, function(_, start) return vocabulary:place_of(start .. line.lemma) >= 0 end) then
			return true
		end
	end
	return false
end

--- Whether a word is the subject of what follows it, after this word (START at the start, nil when unknown).
function Conjugations:is_subject(language, vocabulary, word, before)
	if contains(language.openers, word) then return before == Context.START end
	return before == nil or (not contains(language.not_after, before) and not self:is_verb(language, vocabulary, before))
end

--- « je » and « ne » stand before no vowel, « j’ » and « n’ » before nothing else.
function Conjugations:is_elided_right(language, word, form)
	local is_vowel = contains(language.vowels, self.letters:fold(Text.chars(form)[1]))
	if language.elided[word] ~= nil then return not is_vowel end
	return not language.elided_forms[word] or is_vowel
end

--- The person of the subject of the word after these, and the word before that subject; nil when there is none.
function Conjugations:subject_of(language, vocabulary, context)
	local back = { context.second, context.first, context.third }
	for at = 1, #back do
		local word = back[at]
		local found = person_of(language, word)
		-- At the start of the text the word before is « », as at the start of a sentence; beyond the third, unknown.
		local before = nil
		if at < #back then
			before = back[at + 1]
			if before == "" then before = Context.START end
		end
		if found ~= nil and self:is_subject(language, vocabulary, word, before) then return found, before end
		if not contains(language.between, word) then return nil end
	end
	return nil
end

--- The forms the lines give for a person, the typed one being another person's: the whole verbs, unless another mood
--- may stand there, else the endings.
function Conjugations:forms_for(language, vocabulary, person, before, typed)
	local state = { found = {}, list = {}, agrees = false }
	local is_verb = false
	-- « qu’elle ait »: the lines of verbs hold one mood only.
	if before == nil or not contains(language.moods, before) then
		for _, line in ipairs(language.verbs) do
			if forms_of(line, person, typed, "", state) then is_verb = true end
		end
	end
	if is_verb then return state end
	for _, line in ipairs(language.endings) do
		self:each_ending(line, typed, function(stop, start)
			if (line.lemma == nil or vocabulary:place_of(start .. line.lemma) >= 0)
				and (line.stems == nil or ends_with_any(start, line.stems)) then
				forms_of(line, person, stop, start, state)
			end
			return false
		end)
	end
	return state
end

--- The form of the typed verb that agrees with its subject, or nil when it agrees already or nothing is sure.
--- @param typed string The word, in lower case.
--- @param next_word string|nil The word after it, as Engine:correct() is told it.
--- @return string|nil
function Conjugations:agreeing(vocabulary, context, typed, next_word)
	local language = self.languages[vocabulary.language]
	if language == nil or contains(language.kept, typed) or contains(language.between, typed) then return nil end
	-- « a-t-il », « as-tu »: the subject comes after its verb.
	if next_word ~= nil and contains(language.inverted, next_word) then return nil end
	local person, before = self:subject_of(language, vocabulary, context)
	if person == nil then return nil end
	local state = self:forms_for(language, vocabulary, person, before, typed)
	if state.agrees then return nil end
	local known = {}
	for _, form in ipairs(state.list) do
		if vocabulary:place_of(form) >= 0 then known[#known + 1] = form end
	end
	if #known ~= 1 or not self:is_elided_right(language, context.second, known[1]) then return nil end
	return known[1]
end

return M

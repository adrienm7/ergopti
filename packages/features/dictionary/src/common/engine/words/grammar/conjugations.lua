--- common/dictionary/engine/words/grammar/conjugations.lua

--- ==============================================================================
--- MODULE: Words In Context, A Verb And Its Subject (Shared)
--- DESCRIPTION:
--- The verb right after its subject takes the person of that subject
--- (Conjugations.java): « tu a fait » is « tu as fait », « he go » is « he
--- goes ». The rules are the conjugation_ lines of a language in
--- context.toml; a language without them is left alone. Only a sure answer is
--- given: no subject, two forms that could be meant, or a question that puts
--- the subject after its verb, and there is none. A line may hold a second mood,
--- which some words call for: « il faut que tu fais » is « il faut que tu fasses ».
--- ==============================================================================

local Rules = require("dictionary.engine.words.data.rules")
local Context = require("dictionary.engine.words.context")
local Text = require("dictionary.engine.words.text")
local Subjects = require("dictionary.engine.words.grammar.subjects")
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
--- Between the forms of one mood and those of the other.
local MOODS = " / "
--- Which moods may stand somewhere: whether each one, the first then the second, is asked.
local FIRST, SECOND, EITHER_MOOD = { true, false }, { false, true }, { true, true }
--- How many words back a subject is looked for.
local REACH = 3

--- How sure a form is, from what tells it: the names of the margins in context.toml.
M.CONJUGATED, M.OPENED, M.NOUN, M.CALLED = "conjugated", "opened", "noun", "called"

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
	if text == NONE then return { forms = {}, written = false } end
	local written = text:sub(1, 1) ~= TOLD
	local forms = text
	if not written then forms = text:sub(2) end
	return { forms = Rules.split(forms, EITHER), written = written }
end

local function slots_of(parts, first, text, persons)
	local slots = {}
	for i = first, #parts do slots[#slots + 1] = slot_of(parts[i]) end
	if #slots ~= persons then
		error("conjugation « " .. text .. " »: one form for each of " .. persons .. " persons", 4)
	end
	return slots
end

--- One verb, or the endings of many: what the verb itself ends with (nil for any) or what its stem ends with, then a
--- slot per person, for each mood.
local function line_of(text, is_endings, persons)
	local cut = text:find(MOODS, 1, true)
	local parts = Rules.split(cut and text:sub(1, cut - 1) or text, " ")
	local line = {}
	if is_endings then
		if parts[1]:sub(1, 1) == STEM then
			line.stems = Rules.split(parts[1]:sub(2), EITHER)
		elseif parts[1] ~= NONE then
			line.lemma = parts[1]
		end
	end
	line.moods = { slots_of(parts, is_endings and 2 or 1, text, persons) }
	line.moods[2] = cut and slots_of(Rules.split(text:sub(cut + #MOODS), " "), 1, text, persons) or {}
	return line
end

--- Calls found(form) for each form of a line, in order, until it answers true; whether one did.
local function each_form(line, found)
	for _, slots in ipairs(line.moods) do
		for _, slot in ipairs(slots) do
			for _, form in ipairs(slot.forms) do
				if found(form) then return true end
			end
		end
	end
	return false
end

--- Keeps the line of a whole verb under each of its forms.
local function keep_verb(verbs, line)
	each_form(line, function(form)
		local held = verbs[form]
		if held == nil then
			held = {}
			verbs[form] = held
		end
		if held[#held] ~= line then held[#held + 1] = line end
		return false
	end)
end

--- What a language says of its verbs.
local function language_of(rules, prefix)
	local language = { persons = {}, elided = {}, elided_forms = {}, verbs = {}, endings = {} }
	for _, line in ipairs(rules:texts(prefix .. "persons")) do language.persons[#language.persons + 1] = Rules.split(line, " ") end
	for _, name in ipairs({ "openers", "opens_after", "object_after", "not_after", "between", "kept", "kept_apart", "vowels", "inverted" }) do
		language[name] = rules:texts(prefix .. name)
	end
	language.moods = rules:texts(prefix .. "moods_after")
	language.second = {}
	for _, name in ipairs(rules:texts(prefix .. "second_after")) do language.second[name] = true end
	for _, pair in ipairs(rules:texts(prefix .. "elided")) do
		local two = Rules.split(pair, " ")
		language.elided[two[1]] = two[2]
		language.elided_forms[two[2]] = true
	end
	local persons = #language.persons
	for _, line in ipairs(rules:texts(prefix .. "verbs")) do keep_verb(language.verbs, line_of(line, false, persons)) end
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
--- @param nouns table Subjects: the nouns read as pronouns.
--- @param homophones table Homophones.
--- @return table
function M.new(rules, vocabularies, letters, nouns, homophones)
	local self = setmetatable({ languages = {}, letters = letters, nouns = nouns, homophones = homophones, stem = rules:number("correction.min_stem") }, Conjugations)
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

local function no_forms() return { has = {}, list = {}, agrees = false, is_right = false, is_held = false, is_written = false } end

local function add_form(state, form)
	if state.has[form] then return end
	state.has[form] = true
	state.list[#state.list + 1] = form
end

--- Whether a form stands for a wrong one: where both moods may stand, the typed form tells its own, or starts like the
--- other one (« qu’elle ai »).
function Conjugations:is_meant(slots, mood, typed, slot)
	if mood ~= EITHER_MOOD or (length(typed) >= self.stem and U.starts_with(slot.forms[1], typed)) then return true end
	for _, other in ipairs(slots) do
		if contains(other.forms, typed) then return true end
	end
	return false
end

--- Whether a line holds the typed form in a mood that is asked, or that a hand writes for it; and whether the lines
--- write that form.
local function held_in(line, mood, bare)
	local is_known, is_written = false, false
	for m, slots in ipairs(line.moods) do
		-- The first mood is what a hand writes for the second one, never the other way round.
		if mood[m] or mood == SECOND then
			for _, slot in ipairs(slots) do
				if contains(slot.forms, bare) then is_known, is_written = true, is_written or slot.written end
			end
		end
	end
	return is_known, is_written
end

--- Adds the form of a line for a person when the typed one is another person's.
--- @param typed string The form, or the ending, the user wrote.
--- @param start string What stands before the ending: « » for a whole verb.
--- @param state table What no_forms() makes: agrees is set when the typed form is right and is_right when the lines
---   write it there (« I likes » ends like no other person's verb); is_held when a line holds it, and is_written when
---   they write it for some person (« she id » is a word that any ending fits).
function Conjugations:forms_of(line, person, mood, typed, start, state)
	local bare = typed
	if typed == "" then bare = BARE end
	local is_known, is_written = held_in(line, mood, bare)
	if not is_known then return end
	state.is_held = true
	state.is_written = state.is_written or is_written
	for m, slots in ipairs(line.moods) do
		local own = mood[m] and slots[person] or nil
		if own ~= nil then
			if contains(own.forms, bare) then
				state.agrees = true
				state.is_right = state.is_right or own.written
			elseif own.written and self:is_meant(slots, mood, bare, own) then
				add_form(state, start .. letters_of(own.forms[1]))
			end
		end
	end
end

--- Calls found(ending, start) for each ending of a line the word ends with, its stem long enough, until it answers
--- true; whether one did.
function Conjugations:each_ending(line, word, found)
	local word_length = length(word)
	return each_form(line, function(form)
		local stop = letters_of(form)
		return ends_with(word, stop) and word_length - length(stop) >= self.stem and found(stop, word:sub(1, #word - #stop))
	end)
end

--- Whether a word is a form of a verb the lines know: « vas » in « vas-tu », « parles » in « parles-tu ».
function Conjugations:is_verb(language, vocabulary, word)
	if language.verbs[word] ~= nil then return true end
	for _, line in ipairs(language.endings) do
		if line.lemma ~= nil
			and self:each_ending(line, word, function(_, start) return vocabulary:place_of(start .. line.lemma) >= 0 end) then
			return true
		end
	end
	return false
end

--- Whether a word is the subject of what follows it, after these two words (START at the start, « » when unknown):
--- « tú » is not in « más que tú puede ».
function Conjugations:is_subject(language, vocabulary, word, before, further)
	if contains(language.openers, word) then return before == Context.START or contains(language.opens_after, before) end
	return before == ""
		or (not contains(language.not_after, before)
			and not contains(language.not_after, further .. Subjects.JOINED .. before)
			and not self:is_verb(language, vocabulary, before))
end

--- « je » and « ne » stand before no vowel, « j’ » and « n’ » before nothing else.
function Conjugations:is_elided_right(language, word, form)
	local is_vowel = contains(language.vowels, self.letters:fold(Text.chars(form)[1]))
	if language.elided[word] ~= nil then return not is_vowel end
	return not language.elided_forms[word] or is_vowel
end

--- How many words before the typed one its subject is, 0 for the previous one, and its person; nil when there is none.
function Conjugations:subject_at(language, vocabulary, context)
	-- « les gars en joue » holds no verb, « les gars se joue » does.
	local is_noun_near = true
	for at = 0, REACH - 1 do
		local word = context:back(at)
		local person = person_of(language, word)
		if person ~= nil and self:is_subject(language, vocabulary, word, context:back(at + 1), context:back(at + 2)) then return at, person end
		if contains(language.between, word) then
			is_noun_near = is_noun_near and self.nouns:is_between(vocabulary, word)
		else
			local pronoun = is_noun_near and self.nouns:pronoun_of(vocabulary, context, at) or nil
			person = pronoun and person_of(language, pronoun) or nil
			if person == nil then return nil end
			return at, person
		end
	end
	return nil
end

--- The place of the word before a subject, its article included.
function Conjugations:place_before(language, vocabulary, context, at)
	local before = at + 1
	if person_of(language, context:back(at)) == nil then
		while self.nouns:pronoun_of(vocabulary, context, before - 1) ~= nil do before = before + 1 end
	end
	return before
end

--- Which moods may follow the words that end at a place: « il faut que » calls for the second one.
function Conjugations:mood_after(language, vocabulary, context, at)
	local word = context:back(at)
	if word == "" then return FIRST end
	if next(language.second) ~= nil then
		for _, name in ipairs(self.nouns:names(vocabulary, context, at)) do
			if language.second[name] then return SECOND end
		end
	end
	return contains(language.moods, word) and EITHER_MOOD or FIRST
end

--- The forms the lines give for a person: those of whole verbs, else those of the endings.
function Conjugations:forms_for(language, vocabulary, person, mood, typed)
	local state = no_forms()
	for _, line in ipairs(language.verbs[typed] or {}) do self:forms_of(line, person, mood, typed, "", state) end
	if state.is_held then return state end
	for _, line in ipairs(language.endings) do
		self:each_ending(line, typed, function(stop, start)
			if (line.lemma == nil or vocabulary:place_of(start .. line.lemma) >= 0)
				and (line.stems == nil or ends_with_any(start, line.stems)) then
				self:forms_of(line, person, mood, stop, start, state)
			end
			return false
		end)
	end
	return state
end

--- Whether a word is the form some person other than the openers asks for.
function Conjugations:is_other(language, vocabulary, typed)
	for person, subjects in ipairs(language.persons) do
		local is_opener = true
		for _, subject in ipairs(subjects) do is_opener = is_opener and contains(language.openers, subject) end
		if not is_opener and self:forms_for(language, vocabulary, person, FIRST, typed).agrees then return true end
	end
	return false
end

--- « vous manger », « vous mangé »: no form of a verb, but one that sounds like it is right.
function Conjugations:heard_forms(language, vocabulary, person, mood, typed, state)
	for _, other in ipairs(self.homophones:endings_of(vocabulary, typed).list) do
		if self:forms_for(language, vocabulary, person, mood, other).agrees then add_form(state, other) end
	end
end

--- Whether a verb's own line holds one of these forms: « wir ware » is « waren », that the endings make.
local function is_listed(language, forms)
	for _, form in ipairs(forms) do
		if language.verbs[form] ~= nil then return true end
	end
	return false
end

--- The forms for a person on the lines of the verbs that differ from the typed word by their accents only.
function Conjugations:accented_forms(language, vocabulary, person, mood, typed)
	local found = no_forms()
	vocabulary:each_folded(self.letters:fold(typed), function(place)
		local other = vocabulary:word(place)
		local whole = language.verbs[other]
		-- « ich wüssten » is no « wussten »: an accent typed is meant.
		if other == typed or whole == nil or not U.keeps_accents(self.letters, typed, other) then return end
		local state = no_forms()
		for _, line in ipairs(whole) do self:forms_of(line, person, mood, other, "", state) end
		-- « lui e » is « è », that the accent alone writes.
		if not state.agrees then
			for _, form in ipairs(state.list) do add_form(found, form) end
		end
	end, 0)
	return found.list
end

local function reason_of(mood, is_noun, is_opened)
	if mood == SECOND then return M.CALLED end
	if is_noun then return M.NOUN end
	return is_opened and M.OPENED or M.CONJUGATED
end

--- « je es » is no form for another one: « je les » lost its first letter.
local function is_cut(language, typed)
	for _, word in ipairs(language.between) do
		if ends_with(word, typed) and length(word) == length(typed) + 1 then return true end
	end
	return false
end

--- What the subject of a word is and what it asks for, or nil when nothing tells it.
--- @return table|nil { at, person, mood, is_opened = « nous », « vous », is_noun, older = the word before it }
function Conjugations:asked_by(language, vocabulary, context, typed, next_word)
	if contains(language.kept, typed) or contains(language.between, typed) then return nil end
	-- « a-t-il », « as-tu »: the subject comes after its verb.
	if next_word ~= nil and contains(language.inverted, next_word) then return nil end
	local at, person = self:subject_at(language, vocabulary, context)
	if at == nil or (at > 0 and contains(language.kept_apart, typed)) then return nil end
	local subject = context:back(at)
	return { at = at, person = person, older = context:back(at + 1), is_opened = contains(language.openers, subject),
		is_noun = person_of(language, subject) == nil,
		mood = self:mood_after(language, vocabulary, context, self:place_before(language, vocabulary, context, at)) }
end

--- « ce que nous dit la voisine »: whether « nous » may be no subject, so the form of another person is right.
function Conjugations:is_object(language, vocabulary, asked, typed)
	return asked.mood ~= SECOND and asked.is_opened and contains(language.object_after, asked.older)
		and self:is_other(language, vocabulary, typed)
end

--- Whether only the second mood explains a form that is right.
function Conjugations:is_second(language, vocabulary, asked, typed)
	return asked.mood == SECOND
		or (asked.mood == EITHER_MOOD and not self:forms_for(language, vocabulary, asked.person, FIRST, typed).agrees)
end

--- The one form that is a word and stands there, as agreeing() says it; nil when there are several or none.
function Conjugations:only_form(language, vocabulary, context, asked, state, is_heard)
	local known = {}
	for _, form in ipairs(state.list) do
		if vocabulary:place_of(form) >= 0 then known[#known + 1] = form end
	end
	if #known ~= 1 or not self:is_elided_right(language, context.second, known[1]) then return nil end
	local opens = asked.older == Context.START or contains(language.opens_after, asked.older)
	local is_near = asked.at == 0 and opens and not asked.is_noun
	local is_sure = asked.mood == SECOND or (is_near and not is_heard and state.is_written)
	return { form = known[1], reason = reason_of(asked.mood, asked.is_noun, is_sure or is_heard), is_sure = is_sure }
end

--- What a verb should have been, and whether it is right as it is.
--- @return boolean, table|nil, boolean|nil Whether the typed form is the one its subject asks for; else the form, as
---   agreeing() says; and whether only the second mood explains a right one.
function Conjugations:judge(vocabulary, context, typed, next_word)
	local language = self.languages[vocabulary.language]
	local asked = language and self:asked_by(language, vocabulary, context, typed, next_word)
	if not asked then return false end
	local state = self:forms_for(language, vocabulary, asked.person, asked.mood, typed)
	if not state.agrees and self:is_object(language, vocabulary, asked, typed) then return false end
	local is_heard = asked.is_opened and not state.is_held
	if is_heard then self:heard_forms(language, vocabulary, asked.person, asked.mood, typed, state) end
	-- « yo esta aquí » is « estoy »: the endings read « esta » as « estar », and make it « esto », a word but no form
	-- of that verb; with its accent left out, « esta » is « está », whose own line tells the person.
	local accented = {}
	if not state.agrees and state.is_held and language.verbs[typed] == nil and not is_listed(language, state.list) then
		accented = self:accented_forms(language, vocabulary, asked.person, asked.mood, typed)
	end
	if #accented > 0 then
		state.list, state.has = {}, {}
		for _, form in ipairs(accented) do add_form(state, form) end
	end
	if not self:is_elided_right(language, context.second, typed) and is_cut(language, typed) then return false end
	if state.agrees then
		local is_second = self:is_second(language, vocabulary, asked, typed)
		return is_second or state.is_right, nil, is_second
	end
	return false, self:only_form(language, vocabulary, context, asked, state, is_heard)
end




-- ===================================
-- ===================================
-- ======= 4/ Answers ================
-- ===================================
-- ===================================

--- The form of the typed verb that agrees with its subject, or nil when it agrees already or nothing is sure.
--- @param typed string The word, in lower case.
--- @param next_word string|nil The word after it, as Engine:correct() is told it.
--- @return table|nil { form, reason = the name of its margin, is_sure = whether nothing else can be meant }
function Conjugations:agreeing(vocabulary, context, typed, next_word)
	local _, agreement = self:judge(vocabulary, context, typed, next_word)
	return agreement
end

--- Whether the typed word is the form of a verb its subject asks for: « que je voie ».
function Conjugations:agrees(vocabulary, context, typed, next_word)
	return (self:judge(vocabulary, context, typed, next_word))
end

--- Whether only the second mood explains the typed word, and it is right there: « il faut que je voie » is no « vois ».
function Conjugations:is_settled(vocabulary, context, typed, next_word)
	local _, _, is_settled = self:judge(vocabulary, context, typed, next_word)
	return is_settled == true
end

--- Whether a word may stand between a subject and its verb: « je les mange ».
function Conjugations:is_between(vocabulary, word)
	local language = self.languages[vocabulary.language]
	return language ~= nil and contains(language.between, word)
end

--- The other forms of a verb, of every person and mood the lines know.
--- @return table The words, in order.
function Conjugations:others_of(vocabulary, word)
	local language = self.languages[vocabulary.language]
	if language == nil then return {} end
	local state = no_forms()
	local function add_line(line, start)
		each_form(line, function(form)
			add_form(state, start .. letters_of(form))
			return false
		end)
	end
	local whole = language.verbs[word]
	for _, line in ipairs(whole or {}) do add_line(line, "") end
	for _, line in ipairs(whole and {} or language.endings) do
		if line.lemma ~= nil then
			self:each_ending(line, word, function(_, start)
				if vocabulary:place_of(start .. line.lemma) >= 0 then
					add_form(state, start .. line.lemma)
					add_line(line, start)
				end
				return false
			end)
		end
	end
	local others = {}
	for _, form in ipairs(state.list) do
		if form ~= word and vocabulary:place_of(form) >= 0 then others[#others + 1] = form end
	end
	return others
end

return M

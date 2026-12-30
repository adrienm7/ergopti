--- _shared/dictionary/engine/words/judge.lua

--- ==============================================================================
--- MODULE: Words In Context, Whether To Change A Word (Shared)
--- DESCRIPTION:
--- The decisions of a correction: the accents left out, a word that exists but
--- that its neighbors deny (« sa va », « il a manger »), a word that does not
--- exist and what it could have been, and how much proof each needs, by
--- language and by strength (context.toml), then the coarse words, never offered
--- nor written by a correction. Methods of the engine.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")
local Context = require("dictionary.engine.words.context")
local Homophones = require("dictionary.engine.words.homophones")
local Contest = require("dictionary.engine.words.contest")
local Place = require("dictionary.engine.words.place")
local U = require("dictionary.engine.words.util")

local M = {}

local CERTAIN_SCORE = U.CERTAIN_SCORE
local NEVER = U.NEVER
local MAX_INT = Text.MAX_INT
local APOSTROPHE = U.APOSTROPHE
local START, BREAK = Context.START, Context.BREAK
local COMMA = ","
--- The words a hand writes one for the other, by how much proof they need: the names of the margins in context.toml.
local MIXED_GROUP = "mixed"
local ELIDED = "elided"
local HOMOPHONE = "homophone"
local CHOSEN = "chosen"
local length, idiv, wrap32 = Text.length, Text.idiv, Text.wrap32
local min, max, index_of, slice, contains = U.min, U.max, U.index_of, U.slice, U.contains
local chars = Text.chars




-- ===================================
-- ===================================
-- ======= 1/ Margins ================
-- ===================================
-- ===================================

local function number_of(self, vocabulary, name, strength)
	local own = "languages." .. vocabulary.language .. "." .. name
	local rules = self.rules
	if rules:has(own, strength) then return rules:number(own, strength) end
	return rules:number("correction." .. name, strength)
end

--- How much likelier another word must be here than one that exists: what its language says, else all of them.
function M:margin(vocabulary, group, strength)
	return number_of(self, vocabulary, "margin_" .. group, strength)
end

--- What a word left alone so far needs besides, once two words stand after it.
local function late(self, vocabulary, is_late, strength)
	return is_late and self:margin(vocabulary, "beyond", strength) or 0
end

local function alone_of(vocabulary, word)
	local place = vocabulary:place_of(word)
	return place < 0 and 0 or vocabulary:alone_of(place)
end

--- Whether the accents found must be left out in a language the user writes a word of: a word that is right without
--- them, in its own language unless the accented one is much likelier here.
local function keeps_without(self, places, typed, plain, found, common, asked)
	local vocabulary = asked.vocabulary
	local itself = vocabulary:place_of(typed)
	-- A rare word with no known frequency (« anticipe ») cannot be weighed: it is left alone, but beside a usual one
	-- of another language (« derriere » is an English word too).
	if itself < 0 then return not (common >= self.usual and not vocabulary:knows(found.word)) end
	local own = places[asked.at]:score(itself)
	local wanted = CERTAIN_SCORE
	if asked.margins ~= nil then wanted = number_of(self, vocabulary, asked.margins, asked.strength) end
	-- « voila » is written now and then; « voilà » is what is meant nearly every time.
	local least = self.seldom_bare
	if asked.only_seldom then
		least = self.rules:number_if_any("languages." .. vocabulary.language .. ".accent_seldom_brief")
	end
	local seldom = typed == plain and least > 0 and common - vocabulary:alone_of(itself) >= least
	-- « c’est a » is « à » at once when the words before leave no doubt, by far.
	if asked.only_seldom and not seldom then
		wanted = number_of(self, vocabulary, "accent_brief_alone_margin", asked.strength)
	end
	local needed = wanted
	if not vocabulary:knows(found.word) then needed = 0 elseif seldom then needed = idiv(wanted, 2) end
	return found.score - own < needed + late(self, vocabulary, asked.is_late, asked.strength)
end

--- The word typed without its accents, as it is shown, or nil. What the user took back is left as typed, and so is a
--- word that is right without them: in its own language unless the accented one is much likelier here, in another
--- one unless it is as likely.
function M:with_accents(places, typed, margins, strength, only_seldom, is_late)
	if self.names[typed] or self.user:is_kept(typed) then return nil end
	local plain = self.letters:fold(typed)
	local found = Contest.contest()
	for _, place in ipairs(places) do self:compare_accents(place, typed, plain, found) end
	if found.word == nil then return nil end
	local common = NEVER
	for _, vocabulary in ipairs(self.languages) do common = max(common, alone_of(vocabulary, found.word)) end
	for _, vocabulary in ipairs(self.guards) do
		if vocabulary:knows(typed) then
			local at = index_of(self.languages, vocabulary)
			if not at then
				if common < alone_of(vocabulary, typed) - self.foreign_accent then return nil end
			elseif keeps_without(self, places, typed, plain, found, common, { vocabulary = vocabulary, at = at,
				margins = margins, strength = strength, only_seldom = only_seldom, is_late = is_late }) then
				return nil
			end
		end
	end
	return found.shown
end

--- What a word no text shows scores: much less when no dictionary has it either.
function M:stranger_score(word)
	return self:knows(word) and self.min_score or 0
end

function M.joined_score(place, whole)
	local vocabulary = place.vocabulary
	local joined = vocabulary:place_of(whole)
	if joined < 0 or vocabulary:is_only_name(whole) then return idiv(NEVER, 2) end
	return place:score(joined)
end

--- The words one is written for, by the group of the reasons why.
function M:alike(vocabulary, group, context, typed)
	local homophones = self.homophones
	if group == MIXED_GROUP then return homophones:mixed(vocabulary, typed).list end
	if group == HOMOPHONE then return homophones:endings_of(vocabulary, typed).list end
	if group == CHOSEN then return homophones:chosen_of(vocabulary, typed).list end
	if length(typed) < self.min_length_accent or group == ELIDED then return {} end
	return homophones:after(context, group, vocabulary, typed).list
end

--- Adds words to a contest, but one that only lacks the accents of the typed one.
function M:compare_all(place, typed, words, are_forms, contest)
	local plain = self.letters:fold(typed)
	local vocabulary = place.vocabulary
	for _, other in ipairs(words) do
		-- An accent is never typed by mistake: « là » is not « la ».
		if other ~= plain then
			local word = vocabulary:place_of(other)
			contest:add(other, vocabulary:shown_of(word), U.EDIT, are_forms and place:score_as_form(word) or place:score(word))
		end
	end
end

--- The least of a margin among the languages that have a word.
function M:least_margin(places, shown, group, strength)
	local least = MAX_INT
	local word = self.letters:to_lower(shown)
	for _, place in ipairs(places) do
		if word ~= nil and place.vocabulary:place_of(word) >= 0 then
			least = min(least, self:margin(place.vocabulary, group, strength))
		end
	end
	return least
end

--- The best score of a word as a form of another one, in any language; NEVER for two words.
function M:form_score(places, shown)
	local best = NEVER
	local word = self.letters:to_lower(shown)
	for _, place in ipairs(places) do
		local known = word == nil and -1 or place.vocabulary:place_of(word)
		if known >= 0 then best = max(best, place:score_as_form(known)) end
	end
	return best
end

--- The score of the typed word itself, as a word and as a form of another one, and its rivals a mistake away; nil
--- when it is a word as another country writes it.
local function itself_and_rivals(self, places, typed, touches)
	local own, own_form = NEVER, NEVER
	local contest = Contest.contest()
	for _, place in ipairs(places) do
		local itself = place.vocabulary:place_of(typed)
		if itself >= 0 then
			own = max(own, place:score(itself))
			own_form = max(own_form, place:score_as_form(itself))
		end
		self:compare_edits(place, typed, false, touches, contest)
	end
	if own == NEVER then
		for _, vocabulary in ipairs(self.guards) do
			if self:is_other_spelling(vocabulary, typed) then return nil end
		end
		-- A dictionary may list a word no text shows (« je ne dais pas »).
		own = self:stranger_score(typed)
		own_form = own
	end
	return own, own_form, contest
end

--- The best word of one group of words written one for another, where it has the proof its group needs, or nil.
--- @param asked table { strength, is_late, is_kept = whether the rules find the word right, so its other forms need more }
local function alike_answer(self, places, context, typed, group, own, own_form, asked)
	local alike = Contest.contest()
	local are_forms = group ~= MIXED_GROUP and group ~= ELIDED
	local against = own
	if are_forms then against = own_form end
	for _, place in ipairs(places) do
		local found = Contest.contest()
		local vocabulary = place.vocabulary
		if group == ELIDED then self:compare_elided(place, context, typed, found) end
		self:compare_all(place, typed, self:alike(vocabulary, group, context, typed), are_forms, found)
		local needed = self:margin(vocabulary, group, asked.strength) + late(self, vocabulary, asked.is_late, asked.strength)
			+ (are_forms and asked.is_kept and self:margin(vocabulary, "kept", asked.strength) or 0)
		if found.kind ~= nil and found.score - against >= needed then
			local score = found.score
			if are_forms then score = place:score(vocabulary:place_of(found.word)) end
			alike:add(found.word, found.shown, found.kind, score)
		end
	end
	return alike
end

--- The groups of words written one for another, by how much proof they need; then those that grammar leaves out.
local ALIKE_GROUPS = { MIXED_GROUP, ELIDED, Homophones.TOLD, Homophones.BOUND, Homophones.AGREED, Homophones.GROUPED,
	HOMOPHONE, CHOSEN }
local UNBOUND_GROUPS = { MIXED_GROUP, ELIDED, HOMOPHONE, CHOSEN }

--- The word a short one written alone always stands for, with its capital at the start of a sentence: « u » is
--- « you ». Only while the text is in that language: « u » means nothing in French, but it is no « you ».
--- @return table|nil { text, kind }
function M:shorthand(context, typed, shape)
	if shape == Letters.MIXED or self.user:is_kept(typed) then return nil end
	for _, vocabulary in ipairs(self.languages) do
		local whole = self.shorthands[vocabulary.language][typed]
		if whole ~= nil and Place.foreign(self, vocabulary, context) <= 0 then
			if shape ~= Letters.LOWER or context:starts_sentence() then whole = self.letters:write(whole, Letters.TITLE) end
			if whole == context.typed then return nil end
			return { text = whole, kind = U.EDIT }
		end
	end
	return nil
end

--- Whether the rules find a word right where it stands: « que je voie » asks for more proof than « voie » alone.
local function is_kept(self, places, context, typed, next_word)
	if not self.grammar then return false end
	for _, place in ipairs(places) do
		if self.conjugations:agrees(place.vocabulary, context, typed, next_word) then
			return true
		end
	end
	return false
end

--- Whether the rules alone tell that a word is right, however seldom it is written: « il faut que je voie ».
local function is_right_there(self, places, context, typed, next_word)
	if not self.grammar then return false end
	for _, place in ipairs(places) do
		if self.conjugations:is_settled(place.vocabulary, context, typed, next_word)
			or self.homophones:agrees_with_object(place.vocabulary, context, typed) then
			return true
		end
	end
	return false
end

--- The word the hand writes for this one, of the first group that has its proof, or nil.
local function alike_for(self, places, context, typed, own, own_form, least, asked)
	-- « elle a continue » lacks an accent: it is not « continu ».
	local accented = Contest.contest()
	for _, place in ipairs(places) do self:compare_accents(place, typed, self.letters:fold(typed), accented) end
	-- Without grammar, no word before tells which ending is the only one allowed.
	for _, group in ipairs(self.grammar and ALIKE_GROUPS or UNBOUND_GROUPS) do
		local alike = alike_answer(self, places, context, typed, group, own, own_form, asked)
		-- What a subject and its verb leave alone need not be likelier than the word typed: « elle est parti ».
		local is_likely = alike.score >= least
		if group == Homophones.TOLD then is_likely = accented.word == nil end
		if alike.kind ~= nil and is_likely then return { text = alike.shown, kind = alike.kind, is_alike = true } end
	end
	return nil
end

--- A word that exists, but that both its neighbors deny: « je pense que sa va » is « ça va ».
function M:out_of_place(places, context, typed, next_word, is_late, touches, strength)
	if is_right_there(self, places, context, typed, next_word) then return nil end
	local own, own_form, contest = itself_and_rivals(self, places, typed, touches)
	if own == nil then return nil end
	local least = own
	if contest.score ~= NEVER then least = max(own, contest.score - self.homophone_ahead) end
	local asked = { strength = strength, is_late = is_late,
		is_kept = is_kept(self, places, context, typed, next_word) }
	local alike = alike_for(self, places, context, typed, own, own_form, least, asked)
	if alike ~= nil then return alike end
	-- « tu es à » is a sentence cut short more often than « tu es là ».
	if length(typed) == 1 and next_word == START then return nil end
	if contest.kind == nil then return nil end
	local needed = self:least_margin(places, contest.word, "real", strength)
	if is_late then needed = wrap32(needed + self:least_margin(places, contest.word, "beyond", strength)) end
	if contest.score - own < needed then return nil end
	if contest.second ~= NEVER and contest.score - contest.second < self.rules:number("correction.margin", strength) then
		return nil
	end
	return { text = contest.shown, kind = contest.kind }
end

--- Which margin a word that does not exist needs, by its length and while neither the next word nor the fingers
--- tell more.
function M:margin_of(typed, is_far, is_alone, is_blind)
	local n = length(typed)
	if n < self.min_length_accent then return is_alone and "_brief_alone" or "_brief" end
	if not is_alone then return "" end
	if is_far then return "_far" end
	return (is_blind and n == self.min_length_accent) and "_short_alone" or ""
end

--- What a word that does not exist could be: a mistake away, then two words, then two mistakes away.
--- @param is_alone boolean Whether it is short and no next word tells more yet.
function M:mistaken(places, context, typed, shape, touches, strays, is_alone)
	local plain = self.letters:fold(typed)
	local is_brief = length(typed) < self.min_length_accent
	local contest = Contest.contest()
	for _, place in ipairs(places) do
		if is_alone then contest.refused = plain else self:compare_same_letters(place, plain, contest) end
		self:compare_edits(place, typed, shape ~= Letters.LOWER, touches, contest)
		for _, stray in ipairs(strays) do self:compare_stray(place, context, typed, stray, contest) end
		if not is_brief then self:compare_sounds(place, plain, shape ~= Letters.LOWER, contest) end
		self:compare_splits(place, context, typed, false, contest)
		if not is_brief or is_alone then self:compare_unfinished(place, typed, contest) end
	end
	if contest.score >= self.min_score or is_brief then return contest end
	contest = Contest.contest()
	contest.is_far = true
	for _, place in ipairs(places) do
		self:compare_splits(place, context, typed, true, contest)
		self:compare_unfinished(place, typed, contest)
		-- A capital may be that of a name nobody listed: one mistake explains it, two do not.
		self:compare_distant(place, typed, touches,
			(shape == Letters.LOWER and length(typed) >= self.min_length_two) and 2 or 1, contest)
	end
	return contest
end

--- A word whose apostrophe joins no two words: « aujourd’hiu ».
function M:joined(places, typed, shape, strength)
	if shape == Letters.UPPER then return nil end
	local contest = Contest.contest()
	for _, place in ipairs(places) do self:compare_distant(place, typed, nil, 2, contest) end
	local word = contest.word
	local apostrophe_at = word and word:find(APOSTROPHE, 1, true)
	local is_it = contest.kind ~= nil and apostrophe_at ~= nil and apostrophe_at > 1 and contest.score >= self.min_score
		and (contest.second == NEVER or contest.score - contest.second >= self.rules:number("correction.margin_far", strength))
	if not is_it then return nil end
	return { text = self.letters:write(contest.shown, shape), kind = contest.kind }
end


--- Whether a word typed with a capital could be this name; where every noun has one, a capital tells nothing.
function M:is_name(vocabulary, word, capital)
	return capital and self.capital_nouns == 0 and self.letters:shape(vocabulary:shown_of(word)) == Letters.TITLE
end

--- Whether a word is a known one with the « s » of « Berlins ».
function M:is_possessive(lower)
	return lower:sub(-1) == "s" and self:is_right(lower:sub(1, -2), Letters.TITLE)
end

--- Whether an answer has a capital of its own, which one inside a sentence needs: a name is no noun mistyped.
function M:is_capital(shown, needed)
	return not needed or self.letters:shape(shown) == Letters.TITLE
end

--- The comma a finger missed for the last letter: « ouik je » is « oui, je » where « k » is beside « , ». A letter
--- beside the one before it was only brushed, and before another sign no comma was meant.
function M:lost_comma(typed, word, next_word)
	local list = chars(typed)
	local last = #list
	if next_word == START or next_word == BREAK or slice(list, 1, last - 1) ~= word then return "" end
	local hit, before = list[last], list[last - 1]
	local near = self.neighbors
	if hit ~= before and not near:touching(hit, before) and near:touching(hit, COMMA) then return COMMA end
	return ""
end





-- ===================================
-- ===================================
-- ======= 2/ Words held back ========
-- ===================================
-- ===================================

--- The language the last words are in, or nil when they do not tell one from the others.
--- @param context table Context.
--- @return string|nil
function M:language_of(context)
	if #context.earlier == 0 then return nil end
	local found = nil
	for _, vocabulary in ipairs(self.languages) do
		if Place.foreign(self, vocabulary, context) <= 0 then
			if found ~= nil then return nil end
			found = vocabulary.language
		end
	end
	return found
end

--- Whether another language of the user has a coarse word too, uses it more, and does not hold it for coarse.
local function is_usual_elsewhere(self, word, language, coarser)
	local own, elsewhere = NEVER, NEVER
	for _, vocabulary in ipairs(self.languages) do
		local place = vocabulary:place_of(word)
		if place >= 0 then
			if vocabulary.language == language then
				own = vocabulary:alone_of(place)
			elseif not contains(coarser[vocabulary.language] or {}, word) then
				elsewhere = max(elsewhere, vocabulary:alone_of(place))
			end
		end
	end
	return elsewhere > own
end

--- The words that are never offered nor the result of a correction: those of never_suggested.txt, unless the user wants
--- them like any other (then an empty table). Typed as they are, they stay: they are words. One that another language of
--- the user has too, and uses more, is an everyday word there: « con » is « with » in Spanish.
--- @param words table language → its words, in lower case.
function M:set_coarse(words)
	local held = {}
	for language, list in pairs(words) do
		for _, word in ipairs(list) do
			if not is_usual_elsewhere(self, word, language, words) then held[word] = true end
		end
	end
	self.coarse = held
end

--- Whether what was typed is this word with a letter held too long: nobody else's word, the user wrote it.
local function is_repeating(typed, word)
	local given, meant = chars(typed), chars(word)
	if #given <= #meant then return false end
	local at = 0
	for i = 1, #given do
		if given[i] == meant[at + 1] then
			at = at + 1
		elseif at == 0 or given[i] ~= meant[at] then
			return false
		end
	end
	return at == #meant
end

--- Whether a word may be offered or written by a correction of what was typed.
function M:is_offered(shown, typed)
	if next(self.coarse) == nil then return true end
	local lower = self.letters:to_lower(shown)
	if lower == nil or not self.coarse[lower] then return true end
	local written = self.letters:to_lower(typed)
	return written ~= nil and is_repeating(written, lower)
end

--- A correction, or nil when it writes a word that is never offered.
--- @param made table|nil { text, kind }
--- @param typed string What it corrects.
function M:unless_held(made, typed)
	if made == nil or not self:is_offered(made.text, typed) then return nil end
	return made
end

--- Whether a word is one more to offer in place of what was typed.
--- @param chosen table The words offered already.
function M:is_one_more(chosen, text, typed)
	return text ~= typed and not contains(chosen, text) and self:is_offered(text, typed)
end

return M

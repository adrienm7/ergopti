--- _shared/dictionary/engine/words/engine.lua

--- ==============================================================================
--- MODULE: Words In Context, The Engine (Shared)
--- DESCRIPTION:
--- Predicts, completes and corrects words from the ones before them, as the
--- phone does: WordEngine.java in Lua, held to the same shared cases
--- (tests/android/unit/context.cases.json) and to every answer of the Java
--- engine on the drawn questions, on Lua 5.4 (macOS) and LuaJIT (Linux). One
--- ranking serves the three: the score of a word in its context, minus what
--- the mistakes between it and the typed letters cost. Places of words count
--- from 0, as in Java. Its parts are methods of one engine: suggest.lua,
--- edits.lua, splits.lua, judge.lua, mend.lua and grammar/agree.lua.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")
local Context = require("dictionary.engine.words.context")
local Homophones = require("dictionary.engine.words.homophones")
local Conjugations = require("dictionary.engine.words.grammar.conjugations")
local Rules = require("dictionary.engine.words.data.rules")
local Contest = require("dictionary.engine.words.contest")
local Place = require("dictionary.engine.words.place")
local U = require("dictionary.engine.words.util")

local M = {}
local Engine = {}
Engine.__index = Engine

--- Why a word was corrected.
M.ACCENT = U.ACCENT
M.EDIT = U.EDIT
M.SPLIT = U.SPLIT
M.JOIN = U.JOIN
M.GRAMMAR = U.GRAMMAR

-- The parts of the engine, each a set of its methods; no two give one name.
for _, part in ipairs({ "suggest", "edits", "splits", "judge", "mend", "grammar.agree" }) do
	for name, method in pairs(require("dictionary.engine.words." .. part)) do
		assert(Engine[name] == nil, "two parts of the word engine name " .. name)
		Engine[name] = method
	end
end

local CERTAIN_SCORE = U.CERTAIN_SCORE
local NEVER = U.NEVER
local START, BREAK = Context.START, Context.BREAK
local length, idiv, wrap32 = Text.length, Text.idiv, Text.wrap32
local max, has_apostrophe, contains = U.max, U.has_apostrophe, U.contains




-- ===================================
-- ===================================
-- ======= 1/ Construction ===========
-- ===================================
-- ===================================

local function pairs_of(rules, key)
	local out = {}
	for _, pair in ipairs(rules:texts(key)) do out[#out + 1] = Rules.split(pair, " ") end
	return out
end

--- @param letters table Letters.
--- @param rules table Rules.
--- @param languages table The vocabularies words are offered in.
--- @param guards table Every language typed: a word of one of them is never corrected.
--- @param neighbors table Keys of the keyboard in use.
--- @param user table UserWords.
--- @return table
function M.new(letters, rules, languages, guards, neighbors, user)
	local self = setmetatable({
		letters = letters, rules = rules, languages = languages, guards = guards, neighbors = neighbors,
		user = user, names = {}, spellings = {}, sounds = {}, likelihood = {}, after_start = {}, grammar = true,
		coarse = {},
	}, Engine)
	local heads, cut = {}, {}
	for _, vocabulary in ipairs(languages) do
		for _, head in ipairs(rules:elisions(vocabulary.language)) do heads[#heads + 1] = head end
		for _, text in ipairs(rules:shortened(vocabulary.language)) do cut[#cut + 1] = text end
	end
	self.elisions, self.shortened = heads, cut
	for _, vocabulary in ipairs(guards) do
		local prefix = "languages." .. vocabulary.language
		self.spellings[vocabulary] = pairs_of(rules, prefix .. ".spellings")
		self.sounds[vocabulary] = pairs_of(rules, prefix .. ".sounds")
		for _, name in ipairs(rules:list(prefix .. ".stock_names")) do self.names[name] = true end
		for _, name in ipairs(rules:texts(prefix .. ".abbreviations")) do self.names[name] = true end
	end
	for _, name in ipairs(rules:list("correction.abbreviations")) do self.names[name] = true end
	self.homophones = Homophones.new(rules, languages, length)
	self.conjugations = Conjugations.new(rules, languages, letters)
	self.shorthands = {}
	for _, vocabulary in ipairs(languages) do
		local whole = {}
		for _, pair in ipairs(pairs_of(rules, "languages." .. vocabulary.language .. ".shorthands")) do whole[pair[1]] = pair[2] end
		self.shorthands[vocabulary.language] = whole
	end
	for i = 0, CERTAIN_SCORE do self.likelihood[i] = 10 ^ ((i - CERTAIN_SCORE) / 10.0) end
	local nouns = 0
	for _, vocabulary in ipairs(languages) do
		nouns = max(nouns, rules:number_if_any("languages." .. vocabulary.language .. ".capital_nouns"))
	end
	self.capital_nouns = nouns
	local function n(key) return rules:number(key) end
	local function shares(group)
		return { before = n("shares." .. group .. ".before"), next = n("shares." .. group .. ".next"),
			grammar = n("shares." .. group .. ".grammar"), beyond = n("shares." .. group .. ".beyond") }
	end
	self.step = n("ranking.fallback_cost")
	self.sentence, self.form, self.ending = shares("sentence"), shares("form"), shares("ending")
	self.compared = n("suggestion.compared")
	self.detected = n("detection.words")
	self.max_foreign = n("detection.max_cost")
	self.unknown = n("detection.unknown")
	self.offered = n("suggestion.count")
	self.min_length_mistake = n("suggestion.min_length_mistake")
	self.gain = n("learning.gain")
	self.new_word_score = n("learning.new_word_score")
	self.pair_score = n("learning.pair_score")
	self.cost_neighbour = n("correction.cost_neighbour")
	self.cost_brushed = n("correction.cost_brushed")
	self.cost_doubled = n("correction.cost_doubled")
	self.cost_swapped = n("correction.cost_swapped")
	self.gain_stray = n("correction.gain_stray")
	self.cost_space_hit = n("correction.cost_space_hit")
	self.cost_missing = n("correction.cost_missing")
	self.cost_other = n("correction.cost_other")
	self.cost_sound = n("correction.cost_sound")
	self.cost_name = n("correction.cost_name")
	self.cost_unfinished = n("correction.cost_unfinished")
	self.cost_apostrophe = n("correction.cost_apostrophe")
	self.cost_touch_square = n("correction.cost_touch_square")
	self.min_part_length = n("correction.min_part_length")
	self.cost_added = n("correction.cost_added")
	self.cost_second = n("correction.cost_second")
	self.cost_second_before = n("correction.cost_second_before")
	self.min_length_two = n("correction.min_length_two")
	self.min_word_length = n("correction.min_word_length")
	self.max_beyond = n("shares.max_beyond")
	self.homophone_ahead = n("correction.homophone_ahead")
	self.min_length_joined = n("correction.min_length_joined")
	self.min_length_accent = n("correction.min_length_accent")
	self.foreign_accent = n("correction.accent_foreign")
	self.seldom_bare = n("correction.accent_seldom")
	self.usual = n("correction.accent_usual")
	self.min_score_far = n("correction.min_score_far")
	self.min_score_far_before = n("correction.min_score_far_before")
	self.min_score = n("correction.min_score")
	return self
end

--- The layout or its shape changed.
function Engine:set_neighbors(changed)
	self.neighbors = changed
end



-- ===================================
-- ===================================
-- ======= 2/ What a word is =========
-- ===================================
-- ===================================


--- The words a language has although nobody may want them offered: no suggestion nor correction writes one, but a word
--- the user writes stays as it is typed. One of two languages is held back only when it is coarse in the one where it
--- is usual: « bite » in French, not in an English sentence of who writes both.
--- @param lists table Language → its coarse words, in lower case; empty to hold none back.
function Engine:set_coarse(lists)
	local held, by_language = {}, {}
	for language, words in pairs(lists) do
		by_language[language] = {}
		for _, word in ipairs(words) do by_language[language][word] = true end
	end
	for language, words in pairs(by_language) do
		for word in pairs(words) do
			if not self:is_usual_elsewhere(word, language, by_language) then held[word] = true end
		end
	end
	self.coarse = held
end

--- Whether a word is more usual in another language offered, where it is not coarse.
function Engine:is_usual_elsewhere(word, language, coarse)
	local own, elsewhere = NEVER, NEVER
	for _, vocabulary in ipairs(self.languages) do
		local place = vocabulary:place_of(word)
		if place >= 0 then
			local code = vocabulary.language
			if code == language then
				own = vocabulary:alone_of(place)
			elseif not (coarse[code] and coarse[code][word]) then
				elsewhere = max(elsewhere, vocabulary:alone_of(place))
			end
		end
	end
	return elsewhere > own
end

--- Whether letters are a word some of whose letters were held too long: « puttain ».
local function is_repeating(typed, word)
	if typed == nil then return false end
	local letters, wanted = Text.chars(typed), Text.chars(word)
	if #letters <= #wanted then return false end
	local at = 0
	for _, letter in ipairs(letters) do
		if letter == wanted[at + 1] then
			at = at + 1
		elseif at == 0 or letter ~= wanted[at] then
			return false
		end
	end
	return at == #wanted
end

--- Whether a word may be written for the user: a coarse one never is, unless they wrote it.
--- @param shown string The word as it would be written.
--- @param typed string What the user wrote.
function Engine:is_offered(shown, typed)
	local lower = self.letters:to_lower(shown)
	return lower == nil or not self.coarse[lower] or is_repeating(self.letters:to_lower(typed), lower)
end

--- A correction, or nil when it would write a coarse word nobody wrote.
function Engine:admitted(made, typed)
	if made == nil or self:is_offered(made.text, typed) then return made end
	return nil
end

--- Whether a language has a lower-case word, whatever the user typed: such a word may still be the wrong one.
function Engine:is_listed(word)
	-- The word lists write « coeur »: « cœur » is the same word, better written.
	local apart = word:gsub("œ", "oe"):gsub("æ", "ae")
	for _, vocabulary in ipairs(self.guards) do
		if vocabulary:knows(word) or vocabulary:knows(apart) or self:is_other_spelling(vocabulary, word) then
			return true
		end
	end
	return false
end

--- Whether a word is a known one as another country writes it: « realised », « colour ».
function Engine:is_other_spelling(vocabulary, word)
	for _, pair in ipairs(self.spellings[vocabulary]) do
		local from, to = nil, nil
		local search = 1
		while true do
			local a, b = word:find(pair[1], search, true)
			if not a then break end
			from, to = a, b
			search = a + 1
		end
		if from and length(word:sub(1, from - 1)) >= self.min_length_accent
			and vocabulary:knows(word:sub(1, from - 1) .. pair[2] .. word:sub(to + 1)) then
			return true
		end
	end
	return false
end

--- Whether a lower-case word exists for this user.
function Engine:knows(word)
	return self.user:knows(word) or self.names[word] == true or self:is_listed(word)
end

--- A lower-case word as the languages write it: « paris » is « Paris ».
function Engine:shown(word)
	for _, vocabulary in ipairs(self.languages) do
		local place = vocabulary:place_of(word)
		if place >= 0 then return vocabulary:shown_of(place) end
	end
	return word
end

--- Whether the user alone writes a lower-case word, often enough to be one.
function Engine:is_own(word)
	return self.user:knows(word) and not self:is_listed(word)
end

--- Whether a word is right as it is typed: « Etat » may be a name, « etat » is « état ».
function Engine:is_right(word, shape)
	if not self:knows(word) then return false end
	if shape ~= Letters.LOWER or self.user:knows(word) or self.names[word] then return true end
	local hides_accent = false
	for _, vocabulary in ipairs(self.guards) do
		if vocabulary:knows(word) and not vocabulary:is_only_name(word) then return true end
		hides_accent = hides_accent or vocabulary:accented(word) ~= nil
	end
	return not hides_accent
end




-- ===================================
-- ===================================
-- ======= 3/ Correction =============
-- ===================================
-- ===================================

--- The typed word as a correction reads it, or nil when it is left alone whatever it is.
local function read_typed(self, context, next_word, beyond, touches)
	if beyond ~= nil and next_word == nil then error("a second word after no next one: " .. beyond, 3) end
	local letters = self.letters
	local typed = letters:to_lower(context.typed)
	local shape = letters:shape(context.typed)
	if typed == nil or typed == "" then return nil end
	local typed_length = length(typed)
	if touches ~= nil and #touches ~= 2 * typed_length then
		error(math.floor(#touches / 2) .. " touches for " .. typed_length .. " letters", 3)
	end
	local whole = self:shorthand(context, typed, shape)
	if whole ~= nil then return nil, whole end
	-- « A » alone starts a sentence more often than it is an initial.
	if typed_length == 1 and next_word == nil then return nil end
	-- A capital inside a sentence is a name, but in a language that writes every noun with one.
	local inside = shape == Letters.TITLE and not context:starts_sentence()
	if shape == Letters.MIXED or (inside and self.capital_nouns == 0) then return nil end
	return { typed = typed, shape = shape, length = typed_length, inside = inside, next = next_word, beyond = beyond,
		touches = touches }
end

--- The places of the word in each language, and whether a language lists it.
local function places_of(self, context, asked)
	local places = {}
	local learned_after = self.user:after(context.second)
	local is_listed = self:is_listed(asked.typed)
	for _, vocabulary in ipairs(self.languages) do
		local place = Place.judged(self, vocabulary, context, learned_after, asked.next)
		if asked.beyond ~= nil then place:reaching(asked.beyond) end
		if is_listed then place:for_anyone() end
		places[#places + 1] = place
	end
	return places, is_listed
end

--- The word with the accents left out, when it is the one meant and has the capital it needs, or nil.
local function accented_of(self, places, asked, strength)
	if asked.is_brief and not asked.known then return nil end
	local margins = "accent_margin"
	if asked.is_brief then margins = "accent_before_margin" elseif asked.next == nil then margins = "accent_alone_margin" end
	local accented = self:with_accents(places, asked.typed, margins, strength, asked.is_brief and asked.next == nil,
		asked.beyond ~= nil)
	if accented ~= nil and not self:is_capital(accented, asked.inside) then return nil end
	return accented
end

--- Whether a word is left alone but where its neighbors deny it: too short, right, a name, initials.
local function is_rest(self, asked)
	if asked.length < self.min_word_length or (asked.known and self:is_right(asked.typed, asked.shape)) then return true end
	if asked.inside and (asked.length < self.capital_nouns or self:is_possessive(asked.typed)) then return true end
	-- Short capitals are initials more often than a mistake.
	return asked.shape == Letters.UPPER
end

--- « tu mange » is « tu manges » rather than « mangé »: the accents are not the only ending left out.
local function better_form(self, places, context, asked, strength)
	local accented = asked.accented
	if not (accented ~= nil and asked.known and asked.length > 1 and asked.next ~= nil and asked.shape == Letters.LOWER) then
		return nil
	end
	local form = self:out_of_place(places, context, asked.typed, asked.next, asked.beyond ~= nil, asked.touches, strength)
	if form == nil then return nil end
	local bar = wrap32(self:form_score(places, self.letters:to_lower(accented))
		+ self:least_margin(places, form.text, "form", strength))
	if self:form_score(places, form.text) > bar then return form end
	return nil
end

--- Whether the best guess for a word that does not exist has the proof it needs: a score high enough, and a lead on
--- the second one, unless the guess is sure.
local function is_proven(self, contest, asked, strength)
	local typed, next_word = asked.typed, asked.next
	local is_far = contest.is_far and contest.kind == U.EDIT
	local least = self.min_score
	if is_far then least = self:far_least(next_word) end
	if contest.kind == nil or contest.score < least then return false end
	local wanted = self.rules:number("correction.margin" .. self:margin_of(typed, is_far, next_word == nil,
		asked.touches == nil), strength)
	if asked.length > self.min_length_accent + 1 and contest.word == asked.once then wanted = idiv(wanted, 2) end
	if contest.second == NEVER or contest.score - contest.second >= wanted then return true end
	-- The accents alone, or two words that an apostrophe joins, are no guess between two.
	if asked.is_brief then return false end
	return (contest.kind == U.ACCENT and asked.accented ~= nil) or (contest.kind == U.SPLIT and has_apostrophe(contest.word))
end

--- What a word that does not exist should have been, once none of its letters repeated thrice explains it: the
--- contest when its best answer is proven, else the answer that stands for it, or nil.
local function guessed(self, places, context, asked, strength, strays)
	local letters, typed, shape = self.letters, asked.typed, asked.shape
	local contest = self:mistaken(places, context, typed, shape, asked.touches, strays, asked.is_brief and asked.next == nil)
	asked.once = nil
	if not (asked.inside or asked.is_brief) then asked.once = self:without_repeat(typed) end
	if is_proven(self, contest, asked, strength) then return contest, nil end
	if asked.accented ~= nil and not asked.is_brief then
		return nil, { text = letters:write(asked.accented, shape), kind = U.ACCENT }
	end
	local is_found = contest.kind ~= nil and contest.score >= self.min_score
	if contest.is_far and contest.kind == U.EDIT then is_found = contest.score >= self:far_least(asked.next) end
	if is_found or asked.once == nil then return nil, nil end
	return nil, { text = letters:write(asked.once, shape), kind = U.EDIT }
end

--- The least score of an answer two mistakes away.
function Engine:far_least(next_word)
	if next_word == nil then return self.min_score_far end
	return self.min_score_far_before
end

--- A word that exists is changed only where its neighbors deny it.
local function doubted(self, places, context, asked, is_listed, strength)
	local typed, next_word = asked.typed, asked.next
	local is_doubtful = asked.known and next_word ~= nil and asked.shape == Letters.LOWER and not self.names[typed]
		and (is_listed or not self.user:knows(typed))
	if not is_doubtful then return nil end
	return self:out_of_place(places, context, typed, next_word, asked.beyond ~= nil, asked.touches, strength)
end

--- A word whose apostrophe joins no two words: « aujourd’hiu »; nil for one that exists or a name.
local function joined_unless_known(self, places, asked, strength)
	if asked.known or asked.inside then return nil end
	return self:joined(places, asked.typed, asked.shape, strength)
end

--- What a finished word should have been, or nil to leave it alone.
--- @param context table Context.
--- @param next_word string|nil The word after it, in lower case; START when the sentence ends there, BREAK before a
---   comma, a quote or a number; nil while it is not known.
--- @param beyond string|nil The word after the next one, in lower case, or a mark of Context; nil while it is not known.
--- @param strength string quiet, normal or eager.
--- @param touches table|nil Where the finger fell for each typed letter, x then y, in the unit of the keys; nil when
---   it is not known (a physical keyboard).
--- @param strays table|nil The touches that wrote no letter: { at, x, y, erased }.
--- @return table|nil { text, kind }
function Engine:correct(context, next_word, beyond, strength, touches, strays)
	local alone = self:judged_alone(context, next_word, beyond, strength, touches, strays)
	local agreed = self:agreeing(context, next_word, beyond, strength)
	-- « s’il vois plaît » is « vous »: a slip that wrote another word tells more than the verb it happens to be.
	if agreed == nil or (alone ~= nil and agreed.text ~= self.letters:to_lower(alone.text)) then
		return self:admitted(alone, context.typed)
	end
	return self:admitted(agreed, context.typed)
end

--- What the words around say of a word, before its verb is made to agree with its subject.
function Engine:judged_alone(context, next_word, beyond, strength, touches, strays)
	local asked, whole = read_typed(self, context, next_word, beyond, touches)
	if asked == nil then return whole end
	local letters, typed, shape = self.letters, asked.typed, asked.shape
	local places, is_listed = places_of(self, context, asked)
	asked.known = self:knows(typed)
	if has_apostrophe(typed) then return joined_unless_known(self, places, asked, strength) end
	asked.is_brief = asked.length < self.min_length_accent
	asked.accented = accented_of(self, places, asked, strength)
	local rest = is_rest(self, asked)
	local form = better_form(self, places, context, asked, strength)
	if form ~= nil then return form end
	if asked.accented ~= nil and (asked.known or rest) then
		return { text = letters:write(asked.accented, shape), kind = U.ACCENT }
	end
	if self.user:is_kept(typed) then return nil end
	if rest then return doubted(self, places, context, asked, is_listed, strength) end
	if self:is_sound(typed) then return nil end
	local contest = self:repeated(places, typed, shape, touches)
	if contest.kind == nil then
		local answer
		contest, answer = guessed(self, places, context, asked, strength, strays or {})
		if contest == nil then return answer end
	end
	if not self:is_capital(contest.shown, asked.inside) then return nil end
	return { text = letters:write(contest.shown, shape) .. self:lost_comma(typed, contest.word, next_word),
		kind = contest.kind }
end

--- What a word already written could have been, best first: its other accents, then the words a mistake away.
--- Unlike a correction, it answers for a right word too: the user asked.
--- @return table The texts.
function Engine:alternatives(context, count)
	if count < 1 then error("alternatives wanted: " .. count, 2) end
	local letters = self.letters
	local chosen = {}
	local typed = letters:to_lower(context.typed)
	local shape = letters:shape(context.typed)
	if typed == nil or typed == "" or shape == Letters.MIXED then return chosen end
	local plain = letters:fold(typed)
	local learned_after = self.user:after(context.second)
	local accents, mistakes = Contest.listing(), Contest.listing()
	for _, vocabulary in ipairs(self.languages) do
		local place = Place.at(self, vocabulary, context, learned_after)
		self:compare_same_letters(place, plain, accents)
		self:compare_accents(place, typed, plain, accents)
		if length(typed) >= self.min_word_length then
			self:compare_edits(place, typed, shape ~= Letters.LOWER, nil, mistakes)
			if not self:is_right(typed, shape) then self:compare_splits(place, context, typed, true, mistakes) end
		end
	end
	for _, listing in ipairs({ accents, mistakes }) do
		for _, entry in ipairs(Contest.ranked(listing.offers)) do
			local text = letters:write(entry.text, shape)
			if #chosen == count or (listing == mistakes and entry.score < self.min_score) then break end
			if text ~= context.typed and not contains(chosen, text) and self:is_offered(text, context.typed) then
				chosen[#chosen + 1] = text
			end
		end
	end
	return chosen
end

--- Whether two words may be one that a space cut in two: lower-case words without apostrophe, long enough.
local function may_join(self, context, start, stop)
	local letters = self.letters
	local first_unit = Text.units(start)[1]
	local is_word = stop ~= nil and stop ~= "" and letters:shape(context.typed) == Letters.LOWER
		and not has_apostrophe(stop) and first_unit ~= nil and Context.is_letter(first_unit) and not has_apostrophe(start)
	if not is_word or length(start) + length(stop) < self.min_length_joined then return false end
	if self.user:is_kept(stop) or self.user:is_kept(start) or self.names[start] or self.names[stop] then return false end
	return not (self:is_own(stop) or self:is_own(start))
end

--- How likely the two words are apart, in the likeliest language.
local function apart_score(self, before, learned_after, start, stop, next_word)
	local apart = NEVER
	for _, other in ipairs(self.languages) do
		local first = other:place_of(start)
		local second = other:place_of(stop)
		local there = Place.judged(self, other, before, learned_after, next_word):for_anyone()
		local one = self:stranger_score(start)
		if first >= 0 then one = there:followed_by(stop):score(first) end
		local two = self:stranger_score(stop)
		if second >= 0 then two = there:after(before, start):score(second) end
		apart = max(apart, one + two - CERTAIN_SCORE)
	end
	return apart
end

--- The one word that a space cut in two (« bon jour », « impor tant »), or nil: it takes the place of the word typed
--- and of the one before it. To ask only when a space alone parts them: a dash is there on purpose.
--- @param context table The word just typed, after the one it may belong to.
--- @param next_word string|nil As correct() is told it.
--- @return table|nil { text, kind }
function Engine:join(context, next_word, strength)
	local stop = self.letters:to_lower(context.typed)
	local start = context.second
	if not may_join(self, context, start, stop) then return nil end
	local before = context:of_previous()
	local learned_after = self.user:after(before.second)
	local apart = apart_score(self, before, learned_after, start, stop, next_word)
	local best = nil
	local most = 0
	for _, vocabulary in ipairs(self.languages) do
		local place = Place.judged(self, vocabulary, before, learned_after, next_word):for_anyone()
		local least = self:margin(vocabulary, "joined", strength)
		local joined = self.joined_score(place, start .. stop) - apart
		if joined >= least and joined > most then
			most = joined
			best = { text = vocabulary:shown_of(vocabulary:place_of(start .. stop)), kind = U.JOIN }
		end
		if joined < least then
			-- « bo jour »: the finger hit the space bar for a letter just above it.
			local cost = self.cost_neighbour
			if self:is_listed(start) then cost = self.cost_space_hit end
			for _, missed in ipairs(self.neighbors:around(" ")) do
				local whole = start .. missed .. stop
				local gained = self.joined_score(place, whole) - cost - apart
				if gained >= least and gained > most then
					most = gained
					best = { text = vocabulary:shown_of(vocabulary:place_of(whole)), kind = U.JOIN }
				end
			end
		end
	end
	return self:admitted(best, context.typed)
end

return M

--- common/dictionary/engine/words/suggest.lua

--- ==============================================================================
--- MODULE: Words In Context, Words To Offer (Shared)
--- DESCRIPTION:
--- The words to offer while a word is typed or after a space, best first, and
--- how likely each letter is to come next (WordEngine.java's suggest(),
--- rank() and nextLetters()). Methods of the engine.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.data.letters")
local Contest = require("dictionary.engine.words.contest")
local Place = require("dictionary.engine.words.place")
local Context = require("dictionary.engine.words.context")
local U = require("dictionary.engine.words.util")
local NextWord = require("dictionary.engine.words.data.next_word")

local M = {}

local CERTAIN_SCORE = U.CERTAIN_SCORE
local TOP_WORDS = 30
local BASE_LETTERS = Text.chars("abcdefghijklmnopqrstuvwxyz")
--- The longest start whose next letters are kept once counted.
local KEPT_START = 2
local chars, length, fround = Text.chars, Text.length, Text.fround
local min, max, starts_with = U.min, U.max, U.starts_with




-- ===================================
-- ===================================
-- ======= 1/ Suggestions ============
-- ===================================
-- ===================================


local function offer(place, word, cost, offers)
	local vocabulary = place.vocabulary
	Contest.add(offers, vocabulary:word(word), vocabulary:shown_of(word), place:score(word) - cost)
end

local function offer_next(place, offers)
	if place.triple ~= nil then for _, word in ipairs(place.triple.words) do offer(place, word, 0, offers) end end
	if place.pair ~= nil then for _, word in ipairs(place.pair.words) do offer(place, word, 0, offers) end end
	local top = min(TOP_WORDS, place.vocabulary.predicted)
	for word = 0, top - 1 do offer(place, word, 0, offers) end
end

local function comes_before(vocabulary, alone, word, other)
	local against = vocabulary:alone_of(other)
	return alone > against or (alone == against and vocabulary:compare_words(word, other) < 0)
end

--- The first of the most frequent words that start with these letters, or -1.
local function likeliest(vocabulary, prefix)
	local first = vocabulary:first_fold(prefix)
	if not vocabulary:fold_starts(first, prefix) then return -1 end
	local stop = vocabulary:end_of_folds(first, prefix)
	local best = first
	local i = vocabulary:next_reaching(first + 1, vocabulary:alone_at_fold(best) + 1)
	while i < stop do
		if vocabulary:alone_at_fold(i) > vocabulary:alone_at_fold(best) then best = i end
		i = vocabulary:next_reaching(i + 1, vocabulary:alone_at_fold(best) + 1)
	end
	return vocabulary:place_at_fold(best)
end

local function base_letters() return BASE_LETTERS end

--- For each spelling a mistake away, the one word most likely to start so.
local function keep_mistaken(self, vocabulary, named, plain, keep)
	self:collect_edits(chars(plain), base_letters, nil, function(word, cost)
		if word == "" or word == plain then return end
		local best = likeliest(vocabulary, word)
		if best >= 0 then keep(best, cost) end
		Place.named_keep(named, word, cost, keep)
	end)
end

--- The most frequent words that start with these letters, best first, an accent typed on purpose kept.
local function frequent_ends(self, vocabulary, typed, plain, asks_accents, size)
	local best = {}
	local found = 0
	local first = vocabulary:first_fold(plain)
	local stop = vocabulary:end_of_folds(first, plain)
	local i = first
	while i < stop do
		if found == size then
			i = vocabulary:next_reaching(i, vocabulary:alone_of(best[found]))
			if i >= stop then break end
		end
		local alone = vocabulary:alone_at_fold(i)
		local word = vocabulary:place_at_fold(i)
		local takes = found < size or comes_before(vocabulary, alone, word, best[found])
		if takes and (not asks_accents or U.keeps_accents(self.letters, typed, vocabulary:word(word))) then
			if found < size then found = found + 1 end
			local at = found
			while at > 1 and comes_before(vocabulary, alone, word, best[at - 1]) do
				best[at] = best[at - 1]
				at = at - 1
			end
			best[at] = word
		end
		i = i + 1
	end
	return best, found
end

local function offer_endings(self, place, typed, count, offers)
	local letters = self.letters
	local plain = letters:fold(typed)
	if plain == "" then return end
	local vocabulary = place.vocabulary
	local named = Place.named_of(self, place.before, vocabulary)
	local asks_accents = letters:has_accent(typed)
	local starting = {}
	local keep = U.costs_keeper(starting)
	for i, word in ipairs(named.words) do
		if starts_with(named.folds[i], plain)
			and (not asks_accents or U.keeps_accents(letters, typed, vocabulary:word(word))) then
			keep(word, 0)
		end
	end
	-- One more than wanted, since the typed word itself is not offered; and more than that, since the most frequent
	-- ones are not always the kind of word that stands here.
	local best, found = frequent_ends(self, vocabulary, typed, plain, asks_accents, max(count + 1, self.compared))
	for k = 1, found do keep(best[k], 0) end
	if length(typed) >= self.min_length_mistake then keep_mistaken(self, vocabulary, named, plain, keep) end
	for word, cost in pairs(starting) do offer(place, word, cost, offers) end
end

local function offer_learned(self, places, learned_after, typed, offers)
	local letters, user = self.letters, self.user
	local found = {}
	for word, extra in pairs(learned_after) do found[word] = extra end
	local plain = letters:fold(typed)
	if typed ~= "" then
		found = user:starting_with(plain)
		for word, extra in pairs(learned_after) do
			if starts_with(letters:fold(word), plain) then found[word] = extra end
		end
	end
	for word in pairs(found) do
		local listed = false
		for _, place in ipairs(places) do
			local known = place.vocabulary:place_of(word)
			if known >= 0 then
				listed = true
				offer(place, known, 0, offers)
			end
		end
		local extra = user:extra_of(word)
		if not listed and extra >= 0 then
			Contest.add(offers, word, word, Place.with_pair(self, learned_after[word], self.new_word_score + extra))
		end
	end
end

--- Weighs the words to offer again by a next-word model (next_word.lua), or by the counts alone.
--- @param model table|nil A model read for the first language offered, nil for none.
function M:set_next_word(model)
	self.next_word = model
end

--- Reads the sentence before the cursor with the next-word model, so that the words offered next weigh it without a
--- wait: to call after a word, off the key press.
--- @return boolean Whether a step was needed.
function M:prepare_next(context)
	local model = self.next_word
	if model == nil then return false end
	local tokens = context:stretch()
	if model:is_ready(tokens) then return false end
	model:prepare(tokens)
	return true
end

--- The words that may be offered, weighed again by the next-word model when it read the sentence already: a key
--- press never waits for a step of the model (Engine:prepare_next). The order of those below the least score stays.
local function weighed_again(self, context, ranked, least)
	local model = self.next_word
	if model == nil then return ranked end
	local tokens = context:stretch()
	if not model:is_ready(tokens) then return ranked end
	local most = self.rules:number("next_word.candidates")
	local candidates, entries = {}, {}
	for _, entry in ipairs(ranked) do
		if #candidates == most or entry.score < least then break end
		local share = self.likelihood[max(0, min(CERTAIN_SCORE, entry.score))]
		candidates[#candidates + 1] = { entry.text, share }
		entries[entry.text] = entry
	end
	local out = {}
	for i, weighed in ipairs(NextWord.weigh(model, tokens, candidates)) do out[i] = entries[weighed[1]] end
	for i = #candidates + 1, #ranked do out[#out + 1] = ranked[i] end
	return out
end

--- Whether a word no language lists is likely a mistake: the statistics count what the keys wrote.
local function is_likely_mistake(self, word)
	local known = self.mistakes[word]
	if known == nil then
		known = #self:alternatives(Context.new("", Context.START, Context.START, word), 1) > 0
		self.mistakes[word] = known
	end
	return known
end

--- Adds the endings the statistics counted. What the typing taught since the start is counted there too: only the
--- greater of the two gains is given.
--- @return table The words that only the statistics know.
local function offer_counted(self, places, typed, offers)
	local unlisted = {}
	if self.counted == nil or typed == "" then return unlisted end
	for _, entry in ipairs(self.counted:starting_with(self.letters:fold(typed), self.user.min_times)) do
		local learned = self.user:extra_of(entry.word)
		local gain = learned < 0 and self.gain + entry.extra or max(0, entry.extra - learned)
		local listed = false
		for _, place in ipairs(places) do
			local known = place.vocabulary:place_of(entry.word)
			if known >= 0 then
				listed = true
				Contest.add(offers, entry.word, place.vocabulary:shown_of(known), place:score(known) + gain)
			end
		end
		if not listed then
			if learned < 0 then unlisted[entry.word] = true end
			Contest.add(offers, entry.word, entry.shown, self.new_word_score + entry.extra)
		end
	end
	return unlisted
end

--- Whether an offer keeps its place. A coarse word leaves it to the next one, and so does a mistake the statistics
--- counted: it is judged here, once, since a word of the statistics seldom comes this far.
local function may_be_shown(self, entry, typed, unlisted)
	if not self:is_offered(entry.text, typed) then return false end
	return not (unlisted[entry.word] and is_likely_mistake(self, entry.word))
end

--- The words to offer, best first: the next word after a space, else the endings of the typed letters, a mistake
--- among them forgiven.
--- @param context table Context.
--- @param strength string quiet, normal or eager.
--- @param count integer|nil The most words wanted; those of a bar by default.
--- @return table { { text, score }, ... }
function M:suggest(context, strength, count)
	count = count or self.offered
	if count < 1 then error("suggestions wanted: " .. count, 2) end
	local letters = self.letters
	local chosen = {}
	local typed = letters:to_lower(context.typed)
	local shape = letters:shape(context.typed)
	if typed == nil or shape == Letters.MIXED then return chosen end
	local offers = Contest.offers()
	local learned_after = self.user:after(context.second)
	local places = {}
	for _, vocabulary in ipairs(self.languages) do
		local place = typed == "" and Place.at(self, vocabulary, context, learned_after)
			or Place.typed(self, vocabulary, context, learned_after, self.ending)
		places[#places + 1] = place
		if typed == "" then offer_next(place, offers) else offer_endings(self, place, typed, count, offers) end
	end
	offer_learned(self, places, learned_after, typed, offers)
	local unlisted = offer_counted(self, places, typed, offers)
	offers.best[typed] = nil
	if typed == "" and context:takes_capital() then shape = Letters.TITLE end
	local least = self.rules:number("suggestion.min_score", strength)
	for _, entry in ipairs(weighed_again(self, context, Contest.ranked(offers), least)) do
		if #chosen == count or entry.score < least then break end
		if may_be_shown(self, entry, context.typed, unlisted) then
			chosen[#chosen + 1] = { text = letters:write(entry.text, shape), score = entry.score }
		end
	end
	return chosen
end



-- ===================================
-- ===================================
-- ======= 2/ Next letter ============
-- ===================================
-- ===================================

local function likelihood_of(self, score)
	return self.likelihood[max(0, min(CERTAIN_SCORE, score))]
end

local function add_next(self, by_letter, vocabulary, word, typed, typed_length, asks_accents, score)
	local next_letter = vocabulary:letter(word, typed_length)
	if next_letter == nil or (asks_accents and not U.keeps_accents(self.letters, typed, vocabulary:word(word))) then return end
	local letter = self.letters:index_of(next_letter)
	if letter >= 0 then by_letter[letter + 1] = by_letter[letter + 1] + likelihood_of(self, score) end
end

--- The letters that follow a start, whatever stands before; kept for the short starts, which thousands of words share.
local function letters_after(self, vocabulary, typed, plain, asks_accents)
	local typed_length = length(typed)
	local kept = typed_length <= KEPT_START
	local key = vocabulary.language .. typed
	local known = kept and self.after_start[key] or nil
	if known then return known end
	local by_letter = {}
	for i = 1, #self.letters.list do by_letter[i] = 0 end
	local first = vocabulary:first_fold(plain)
	local stop = vocabulary:end_of_folds(first, plain)
	for i = first, stop - 1 do
		add_next(self, by_letter, vocabulary, vocabulary:place_at_fold(i), typed, typed_length, asks_accents,
			vocabulary:alone_at_fold(i))
	end
	if kept then self.after_start[key] = by_letter end
	return by_letter
end

--- How likely each letter is to come next, for key areas that follow it: the shares add up to one. Empty when the
--- typed letters start no word.
--- @return table letter → its share, a 32-bit float
function M:next_letters(context)
	local letters = self.letters
	local shares = {}
	local typed = letters:to_lower(context.typed)
	if typed == nil then return shares end
	local plain = letters:fold(typed)
	local all = letters.list
	local asks_accents = letters:has_accent(typed)
	local typed_length = length(typed)
	local by_letter = {}
	for i = 1, #all do by_letter[i] = 0 end
	local learned_after = self.user:after(context.second)
	for _, vocabulary in ipairs(self.languages) do
		local place = Place.at(self, vocabulary, context, learned_after)
		local anywhere = letters_after(self, vocabulary, typed, plain, asks_accents)
		local lost = likelihood_of(self, CERTAIN_SCORE + place:without_context(0))
		for i = 1, #by_letter do by_letter[i] = by_letter[i] + anywhere[i] * lost end
		local named = Place.named_of(self, place.before, vocabulary)
		for i, word in ipairs(named.words) do
			if starts_with(named.folds[i], plain) then
				add_next(self, by_letter, vocabulary, word, typed, typed_length, asks_accents, place:score(word))
			end
		end
	end
	local total = 0
	for i = 1, #by_letter do total = total + by_letter[i] end
	for i = 1, #by_letter do
		if by_letter[i] > 0 then shares[all[i]] = fround(by_letter[i] / total) end
	end
	return shares
end

--- A lower-case word as the languages write it: « paris » is « Paris ».
function M:shown(word)
	for _, vocabulary in ipairs(self.languages) do
		local place = vocabulary:place_of(word)
		if place >= 0 then return vocabulary:shown_of(place) end
	end
	return word
end




-- ===================================
-- ===================================
-- ======= 3/ Alternatives ===========
-- ===================================
-- ===================================

--- Compares the other accents, the other forms and the mistakes of a word in one language.
local function compare_others(self, place, context, typed, shape, found)
	local vocabulary, plain = place.vocabulary, self.letters:fold(typed)
	self:compare_same_letters(place, plain, found.accents)
	self:compare_accents(place, typed, plain, found.accents)
	if vocabulary:place_of(typed) >= 0 then
		self:compare_all(place, typed, self.homophones:others_of(vocabulary, typed).list, false, found.forms)
		self:compare_all(place, typed, self.conjugations:others_of(vocabulary, typed), false, found.forms)
	end
	if length(typed) < self.min_word_length then return end
	self:compare_edits(place, typed, shape ~= Letters.LOWER, nil, found.mistakes)
	if not self:is_right(typed, shape) then self:compare_splits(place, context, typed, true, found.mistakes) end
end

--- What a word already written could have been, best first: its other accents, then its other forms (« voiture »
--- and « voitures », « mange » and « mangent »), then the words a mistake away.
--- Unlike a correction, it answers for a right word too: the user asked.
--- @return table The texts.
function M:alternatives(context, count)
	if count < 1 then error("alternatives wanted: " .. count, 2) end
	local letters = self.letters
	local chosen = {}
	local typed = letters:to_lower(context.typed)
	local shape = letters:shape(context.typed)
	if typed == nil or typed == "" or shape == Letters.MIXED then return chosen end
	local learned_after = self.user:after(context.second)
	local found = { accents = Contest.listing(), forms = Contest.listing(), mistakes = Contest.listing() }
	for _, vocabulary in ipairs(self.languages) do
		compare_others(self, Place.at(self, vocabulary, context, learned_after), context, typed, shape, found)
	end
	for _, listing in ipairs({ found.accents, found.forms, found.mistakes }) do
		for _, entry in ipairs(Contest.ranked(listing.offers)) do
			local text = letters:write(entry.text, shape)
			if #chosen == count or (listing == found.mistakes and entry.score < self.min_score) then break end
			if self:is_one_more(chosen, text, context.typed) then chosen[#chosen + 1] = text end
		end
	end
	return chosen
end

return M

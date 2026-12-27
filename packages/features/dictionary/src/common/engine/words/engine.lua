--- _shared/dictionary/engine/words/engine.lua

--- ==============================================================================
--- MODULE: Words In Context, The Engine (Shared)
--- DESCRIPTION:
--- Predicts, completes and corrects words from the ones before them, as the
--- phone does: WordEngine.java in Lua, held to the same shared cases
--- (tests/android/unit/context.cases.json) and to every answer of the Java
--- engine on the drawn questions. One ranking serves the three: the score of a
--- word in its context, minus what the mistakes between it and the typed
--- letters cost. Places of words count from 0, as in Java.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Letters = require("dictionary.engine.words.letters")
local Context = require("dictionary.engine.words.context")
local Vocabulary = require("dictionary.engine.words.vocabulary")
local Homophones = require("dictionary.engine.words.homophones")
local Distant = require("dictionary.engine.words.distant")
local Rules = require("dictionary.engine.words.rules")

local M = {}
local Engine = {}
Engine.__index = Engine

--- Why a word was corrected.
M.ACCENT = "accent"
M.EDIT = "edit"
M.SPLIT = "split"
M.JOIN = "join"

local CERTAIN_SCORE = 90
local TOP_WORDS = 30
local BASE_LETTERS = Text.chars("abcdefghijklmnopqrstuvwxyz")
--- The longest start whose next letters are kept once counted.
local KEPT_START = 2
--- How far from a letter a touch may fall for it, squared, in key widths.
local STRAY_REACH = 1
local NEVER = Text.MIN_INT
local MAX_INT = Text.MAX_INT
local PERCENT = 100
--- Which of the words around stands after the one judged.
local AFTER = Vocabulary.POSITIONS
local APOSTROPHE = Letters.APOSTROPHE
local STRAIGHT = "'"
local COMMA = ","
--- The signs that end a word, which is then seldom cut short.
local ENDS = { ["."] = true, [","] = true, [";"] = true, [":"] = true, ["!"] = true, ["?"] = true,
	["…"] = true, [")"] = true, ["»"] = true, ['"'] = true }
local VOWELS = { a = true, e = true, i = true, o = true, u = true, y = true }
--- The words a hand writes one for the other, by how much proof they need: the names of the margins in context.toml.
local MIXED_GROUP = "mixed"
local ELIDED = "elided"
local HOMOPHONE = "homophone"
local CHOSEN = "chosen"

local chars, length, less = Text.chars, Text.length, Text.less
local fround, round, idiv, wrap32 = Text.fround, Text.round, Text.idiv, Text.wrap32
local floor = math.floor
local START, BREAK = Context.START, Context.BREAK

local function min(a, b) return a < b and a or b end
local function max(a, b) return a > b and a or b end

local function contains(list, value)
	for i = 1, #list do
		if list[i] == value then return true end
	end
	return false
end

local function index_of(list, value)
	for i = 1, #list do
		if list[i] == value then return i end
	end
	return nil
end

--- The characters from..to (1-based, both included) of a list of characters.
local function slice(list, from, to)
	return table.concat(list, "", from, to)
end

local function has_apostrophe(word)
	return word:find(APOSTROPHE, 1, true) ~= nil
end

local function starts_with(text, prefix)
	return text:sub(1, #prefix) == prefix
end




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
		user = user, names = {}, spellings = {}, sounds = {}, likelihood = {}, after_start = {},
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
-- ======= 2/ Ranking ================
-- ===================================
-- ===================================

--- How much less the last words look like this language than like the likeliest one.
local function behind(self, vocabulary, context)
	local best, own = NEVER, 0
	local words = context.earlier
	local from = max(1, #words - self.detected + 1)
	for _, other in ipairs(self.languages) do
		local total = 0
		for i = from, #words do
			local place = other:place_of(words[i])
			total = total + (place >= 0 and max(self.unknown, other:alone_of(place)) or self.unknown)
		end
		best = max(best, total)
		if other == vocabulary then own = total end
	end
	return min(self.max_foreign, best - own)
end

--- The words the context names, with their folded spelling, and their order by it.
local function new_named(self, vocabulary, pair, triple)
	local words, folds = {}, {}
	if pair then for _, word in ipairs(pair.words) do words[#words + 1] = word end end
	if triple then for _, word in ipairs(triple.words) do words[#words + 1] = word end end
	local order = {}
	for i = 1, #words do
		folds[i] = self.letters:fold(vocabulary:word(words[i]))
		order[i] = i
	end
	-- Folds hold a to z alone; those alike keep their order, as Java's sort does.
	table.sort(order, function(a, b)
		if folds[a] ~= folds[b] then return folds[a] < folds[b] end
		return a < b
	end)
	return { words = words, folds = folds, order = order }
end

--- Keeps the cost of every word the context names that starts with these letters.
local function named_keep(named, prefix, cost, keep)
	local folds, order = named.folds, named.order
	local low, high = 1, #order + 1
	while low < high do
		local middle = floor((low + high) / 2)
		if less(folds[order[middle]], prefix) then
			low = middle + 1
		else
			high = middle
		end
	end
	while low <= #order and starts_with(folds[order[low]], prefix) do
		keep(named.words[order[low]], cost)
		low = low + 1
	end
end

--- What one language says of the words before, which are the same for every letter of a word.
local function new_before(self, vocabulary, context)
	return {
		pair = vocabulary:after(context.second),
		triple = vocabulary:after_two(context.first, context.second),
		foreign = #self.languages < 2 and 0 or behind(self, vocabulary, context),
		named = nil,
	}
end

local function named_of(self, before, vocabulary)
	if not before.named then before.named = new_named(self, vocabulary, before.pair, before.triple) end
	return before.named
end

--- The answers of every language about the words before one context, kept for the next letters of the word.
local function before_of(self, vocabulary, context)
	local is_alone = context.second == BREAK and #context.earlier == 0
	local slot = is_alone and "kept_alone" or "kept_typing"
	local kept = self[slot]
	local key = context:key()
	if not kept or kept.key ~= key then
		kept = { key = key, languages = {} }
		for i, language in ipairs(self.languages) do kept.languages[i] = new_before(self, language, context) end
		self[slot] = kept
	end
	return kept.languages[index_of(self.languages, vocabulary)]
end

local Place = {}
Place.__index = Place

--- The words before, in one language, with what the user's own typing adds.
local function place_from(self, vocabulary, before, learned_after)
	return setmetatable({
		engine = self, vocabulary = vocabulary, before = before, learned_after = learned_after,
		pair = before.pair, triple = before.triple, lost = before.triple and self.step or 0,
		foreign = before.foreign, next = -1, next_anywhere = 0, beyond = -1, beyond_usual = 0,
		around = nil, shares = self.sentence, counts_use = true, previous = "",
	}, Place)
end

local function place_at(self, vocabulary, context, learned_after)
	return place_from(self, vocabulary, before_of(self, vocabulary, context), learned_after)
end

--- The place of a word to correct, where the grammar speaks too.
local function place_judged(self, vocabulary, context, learned_after, following)
	local place = place_at(self, vocabulary, context, learned_after)
	place.around = { vocabulary:class_of(context.third), vocabulary:class_of(context.first),
		vocabulary:class_of(context.second), following == nil and -1 or vocabulary:class_of(following) }
	place.previous = context.second
	if following == nil then return place end
	place.next = vocabulary:place_of(following)
	if place.next >= 0 then place.next_anywhere = vocabulary:alone_of(place.next) - self.step end
	return place
end

--- The place of a word being typed, which nothing follows yet. The start of a sentence says too little of its kind.
local function place_typed(self, vocabulary, context, learned_after, shares)
	local place = place_judged(self, vocabulary, context, learned_after, nil)
	place.shares = shares
	if context:starts_sentence() then place.around = nil end
	return place
end

--- The same place for whoever types: often typed is not right (« j’ai manger », « bon jour »).
function Place:for_anyone()
	self.counts_use = false
	return self
end

--- The same place once the word after the next one is known too.
function Place:reaching(second)
	local vocabulary = self.vocabulary
	local step = self.engine.step
	self.beyond = self.next < 0 and -1 or vocabulary:place_of(second)
	if self.beyond < 0 then return self end
	local after = vocabulary:after(vocabulary:word(self.next))
	self.beyond_usual = max(vocabulary:alone_of(self.beyond) - step,
		after == nil and 0 or Vocabulary.score_of(after, self.beyond)) - step
	return self
end

--- How much likelier the second word after is behind this one than behind the next one alone.
function Place:reaches_on(word)
	if self.beyond < 0 then return 0 end
	local vocabulary = self.vocabulary
	local both = vocabulary:after_two(word, vocabulary:word(self.next))
	if both == nil then return 0 end
	return max(0, min(self.engine.max_beyond, Vocabulary.score_of(both, self.beyond) - self.beyond_usual))
end

--- How much likelier the next word is after this one than anywhere.
function Place:leads_on(word)
	if self.next < 0 then return 0 end
	local vocabulary = self.vocabulary
	local after = vocabulary:after(word)
	if after == nil then return 0 end
	local best = Vocabulary.score_of(after, self.next)
	local both = vocabulary:after_two(self.previous, word)
	if both ~= nil then best = max(best, Vocabulary.score_of(both, self.next)) end
	return max(0, best - self.next_anywhere)
end

--- Whether what stands after the word is known.
function Place:is_followed()
	return self.around[AFTER] >= 0
end

--- The same place when another word follows.
function Place:followed_by(following)
	local place = place_from(self.engine, self.vocabulary, self.before, self.learned_after)
	place.counts_use = self.counts_use
	if self.around == nil then return place end
	local around = self.around
	place.around = { around[1], around[2], around[3], self.vocabulary:class_of(following) }
	return place
end

--- The place that follows this one once a word stands there.
function Place:after(context, word)
	local engine = self.engine
	local vocabulary = self.vocabulary
	local place = place_from(engine, vocabulary, new_before(engine, vocabulary, Context.new("", context.second, word, "")),
		engine.user:after(word))
	place.counts_use = self.counts_use
	place.next = self.next
	place.next_anywhere = self.next_anywhere
	place.previous = word
	if self.around == nil then return place end
	local is_first = context.second == START or context.second == BREAK
	local around = self.around
	place.around = { is_first and vocabulary:class_of("") or around[2], around[3], vocabulary:class_of(word),
		around[AFTER] }
	return place
end

--- What the words around say of a word by their kinds.
function Place:agreement(place)
	local total = 0
	local around = self.around
	local vocabulary = self.vocabulary
	for i = 1, #around do
		if around[i] >= 0 then total = total + vocabulary:agreement(i - 1, around[i], place) end
	end
	return total
end

function Place:without_context(alone)
	return alone - self.engine.step - self.lost - self.foreign
end

--- A pair the user types often is likely, whatever the word data say.
local function with_pair(self, paired, score)
	if paired == nil then return score end
	return max(score, self.pair_score + paired)
end

function Place:known(place, word)
	local best = self:without_context(self.vocabulary:alone_of(place))
	if self.triple ~= nil then best = max(best, Vocabulary.score_of(self.triple, place) - self.foreign) end
	if self.pair ~= nil then best = max(best, Vocabulary.score_of(self.pair, place) - self.lost - self.foreign) end
	if not self.counts_use then return best end
	local engine = self.engine
	local extra = engine.user:extra_of(word)
	return with_pair(engine, self.learned_after[word], extra < 0 and best or best + engine.gain + extra)
end

--- What each witness says of a word to correct, each for its share: the words around seen with it, and its kind.
function Place:weighed(place, shares)
	local word = self.vocabulary:word(place)
	local anywhere = self:without_context(self.vocabulary:alone_of(place))
	local seen = max(0, self:known(place, word) - anywhere)
	local total = seen * shares.before + self:leads_on(word) * shares.next + self:reaches_on(word) * shares.beyond
		+ self:agreement(place) * shares.grammar
	return anywhere + round(fround(total / PERCENT))
end

function Place:score(place)
	if self.around == nil then return self:known(place, self.vocabulary:word(place)) end
	return self:weighed(place, self.shares)
end

--- The score of a word against another form of it.
function Place:score_as_form(place)
	return self:weighed(place, self.engine.form)
end




-- ===================================
-- ===================================
-- ======= 3/ Suggestions ============
-- ===================================
-- ===================================

local function new_offers()
	return { best = {} }
end

local function offers_add(offers, word, shown, score)
	local known = offers.best[word]
	if known == nil or known.score < score then offers.best[word] = { text = shown, score = score } end
end

local function offers_ranked(offers)
	local out = {}
	for word, offer in pairs(offers.best) do out[#out + 1] = { word = word, text = offer.text, score = offer.score } end
	table.sort(out, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return less(a.word, b.word)
	end)
	return out
end

--- An accent typed on purpose is kept; one left out is forgiven.
local function keeps_accents(self, typed, word)
	local letters = self.letters
	local asked_list, given_list = chars(typed), chars(word)
	for i = 1, min(#asked_list, #given_list) do
		local asked, given = asked_list[i], given_list[i]
		if asked ~= given then
			if letters:is_accented(asked) then return false end
			if not letters:same_base(asked, given) then return true end
		end
	end
	return true
end

local function offer(place, word, cost, offers)
	local vocabulary = place.vocabulary
	offers_add(offers, vocabulary:word(word), vocabulary:shown_of(word), place:score(word) - cost)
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

--- Every spelling one mistake away, with what the mistake costs, as Java tries them.
--- @param typed table The characters of the word.
--- @param alphabet table The letters to try.
--- @param found function found(spelling, cost)
local function collect_edits(self, typed, alphabet, touches, found)
	local near = self.neighbors
	local n = #typed
	local heads, tails = { [0] = "" }, { [n + 1] = "" }
	for i = 1, n do heads[i] = heads[i - 1] .. typed[i] end
	for i = n, 1, -1 do tails[i] = typed[i] .. tails[i + 1] end
	for i = 1, n do
		local c = typed[i]
		local before = i > 1 and typed[i - 1] or ""
		local after = i < n and typed[i + 1] or ""
		local cost
		if c == before or c == after then cost = self.cost_doubled
		else cost = min(self:brushed(near, c, before, touches, i - 1), self:brushed(near, c, after, touches, i - 1)) end
		found(heads[i - 1] .. tails[i + 1], cost)
		if after ~= "" and c ~= after then found(heads[i - 1] .. after .. c .. tails[i + 2], self.cost_swapped) end
		for k = 1, #alphabet do
			local letter = alphabet[k]
			if letter ~= c then found(heads[i - 1] .. letter .. tails[i + 1], self:cost_of(near, c, letter, touches, i - 1)) end
		end
	end
	for i = 0, n do
		local before = i > 0 and typed[i] or ""
		local after = i < n and typed[i + 1] or ""
		for k = 1, #alphabet do
			local letter = alphabet[k]
			found(heads[i] .. letter .. tails[i + 1],
				(letter == before or letter == after) and self.cost_doubled or self.cost_missing)
		end
	end
end

--- For each spelling a mistake away, the one word most likely to start so.
local function keep_mistaken(self, vocabulary, named, plain, keep)
	collect_edits(self, chars(plain), BASE_LETTERS, nil, function(word, cost)
		if word == "" or word == plain then return end
		local best = likeliest(vocabulary, word)
		if best >= 0 then keep(best, cost) end
		named_keep(named, word, cost, keep)
	end)
end

local function costs_keeper(found)
	return function(place, cost)
		local known = found[place]
		if known == nil or cost < known then found[place] = cost end
	end
end

local function offer_endings(self, place, typed, count, offers)
	local letters = self.letters
	local plain = letters:fold(typed)
	if plain == "" then return end
	local vocabulary = place.vocabulary
	local named = named_of(self, place.before, vocabulary)
	local asks_accents = letters:has_accent(typed)
	local starting = {}
	local keep = costs_keeper(starting)
	for i, word in ipairs(named.words) do
		if starts_with(named.folds[i], plain) and (not asks_accents or keeps_accents(self, typed, vocabulary:word(word))) then
			keep(word, 0)
		end
	end
	-- One more than wanted, since the typed word itself is not offered; and more than that, since the most frequent
	-- ones are not always the kind of word that stands here.
	local size = max(count + 1, self.compared)
	local best = {}
	local found = 0
	local first = vocabulary:first_fold(plain)
	local stop = vocabulary:end_of_folds(first, plain)
	local i = first
	while i < stop do
		local skip = false
		if found == size then
			i = vocabulary:next_reaching(i, vocabulary:alone_of(best[found]))
			if i >= stop then break end
		end
		local alone = vocabulary:alone_at_fold(i)
		local word = vocabulary:place_at_fold(i)
		if found == size and not comes_before(vocabulary, alone, word, best[found]) then skip = true end
		if not skip and asks_accents and not keeps_accents(self, typed, vocabulary:word(word)) then skip = true end
		if not skip then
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
			offers_add(offers, word, word, with_pair(self, learned_after[word], self.new_word_score + extra))
		end
	end
end

--- The words to offer, best first: the next word after a space, else the endings of the typed letters, a mistake
--- among them forgiven.
--- @param context table Context.
--- @param strength string quiet, normal or eager.
--- @param count integer|nil The most words wanted; those of a bar by default.
--- @return table { { text, score }, ... }
function Engine:suggest(context, strength, count)
	count = count or self.offered
	if count < 1 then error("suggestions wanted: " .. count, 2) end
	local letters = self.letters
	local chosen = {}
	local typed = letters:to_lower(context.typed)
	local shape = letters:shape(context.typed)
	if typed == nil or shape == Letters.MIXED then return chosen end
	local offers = new_offers()
	local learned_after = self.user:after(context.second)
	local places = {}
	for _, vocabulary in ipairs(self.languages) do
		local place = typed == "" and place_at(self, vocabulary, context, learned_after)
			or place_typed(self, vocabulary, context, learned_after, self.ending)
		places[#places + 1] = place
		if typed == "" then offer_next(place, offers) else offer_endings(self, place, typed, count, offers) end
	end
	offer_learned(self, places, learned_after, typed, offers)
	offers.best[typed] = nil
	if typed == "" and context:starts_sentence() then shape = Letters.TITLE end
	local least = self.rules:number("suggestion.min_score", strength)
	for _, entry in ipairs(offers_ranked(offers)) do
		if #chosen == count or entry.score < least then break end
		chosen[#chosen + 1] = { text = letters:write(entry.text, shape), score = entry.score }
	end
	return chosen
end

--- Some words from the likeliest to the least here, for keys that each write several letters.
--- @param candidates table In lower case; those no language offers are left out.
function Engine:rank(context, candidates, count)
	local offers = new_offers()
	local learned_after = self.user:after(context.second)
	for _, vocabulary in ipairs(self.languages) do
		local place = place_at(self, vocabulary, context, learned_after)
		for _, word in ipairs(candidates) do
			local known = vocabulary:place_of(word)
			if known >= 0 then offers_add(offers, word, vocabulary:shown_of(known), place:score(known)) end
		end
	end
	local found = {}
	for _, entry in ipairs(offers_ranked(offers)) do
		if #found < count then found[#found + 1] = { text = entry.text, score = entry.score } end
	end
	return found
end




-- ===================================
-- ===================================
-- ======= 4/ Next letter ============
-- ===================================
-- ===================================

local function likelihood_of(self, score)
	return self.likelihood[max(0, min(CERTAIN_SCORE, score))]
end

local function add_next(self, by_letter, vocabulary, word, typed, typed_length, asks_accents, score)
	local next_letter = vocabulary:letter(word, typed_length)
	if next_letter == nil or (asks_accents and not keeps_accents(self, typed, vocabulary:word(word))) then return end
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
function Engine:next_letters(context)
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
		local place = place_at(self, vocabulary, context, learned_after)
		local anywhere = letters_after(self, vocabulary, typed, plain, asks_accents)
		local lost = likelihood_of(self, CERTAIN_SCORE + place:without_context(0))
		for i = 1, #by_letter do by_letter[i] = by_letter[i] + anywhere[i] * lost end
		local named = named_of(self, place.before, vocabulary)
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




-- ===================================
-- ===================================
-- ======= 5/ Correction =============
-- ===================================
-- ===================================

--- What typing one letter for another costs, from where the finger fell when it is known.
function Engine:cost_of(near, typed, meant, touches, index)
	if self.letters:same_base(typed, meant) then return self.cost_neighbour end
	if touches ~= nil then
		local x, y = touches[2 * index + 1], touches[2 * index + 2]
		local to_meant = near:square_from(meant, x, y)
		local to_typed = near:square_from(typed, x, y)
		if to_meant >= 0 and to_typed >= 0 then
			local product = fround(fround(to_meant - to_typed) * self.cost_touch_square)
			return max(0, min(self.cost_other, round(product)))
		end
	end
	return near:touching(typed, meant) and self.cost_neighbour or self.cost_other
end

--- What a letter too many costs when the finger aimed at the one beside it: nobody brushes a key in its middle.
function Engine:brushed(near, typed, aimed, touches, index)
	if not near:touching(typed, aimed) then return self.cost_other end
	if touches == nil then return self.cost_brushed end
	return max(self.cost_neighbour, self:cost_of(near, typed, aimed, touches, index))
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

--- The best and second-best answers, to refuse a guess between two.
local Contest = {}
Contest.__index = Contest

local function new_contest()
	return setmetatable({ is_far = false, refused = nil, word = nil, shown = nil, kind = nil, score = NEVER,
		second = NEVER }, Contest)
end

local function last_char_is_apostrophe(word)
	return word:sub(-#APOSTROPHE) == APOSTROPHE
end

function Contest:add(candidate, display, reason, value)
	-- « d’ » leads to a word: it never stands before a space.
	if not last_char_is_apostrophe(candidate) then self:take(candidate, display, reason, value) end
end

function Contest:take(candidate, display, reason, value)
	if candidate == self.word then
		if value <= self.score then return end
		-- Two languages may write it otherwise (« Cloud », « cloud »): the likelier one says how.
		self.shown, self.kind, self.score = display, reason, value
	elseif value > self.score or (value == self.score and less(candidate, self.word)) then
		self.second = self.score
		self.word, self.shown, self.kind, self.score = candidate, display, reason, value
	else
		self.second = max(self.second, value)
	end
end

--- Every answer of a contest, not its winner alone.
local Listing = setmetatable({}, { __index = Contest })
Listing.__index = Listing

local function new_listing()
	local listing = new_contest()
	listing.offers = new_offers()
	return setmetatable(listing, Listing)
end

function Listing:take(candidate, display, reason, value)
	if reason ~= nil then offers_add(self.offers, candidate, display, value) end
end

--- Whether a word typed with a capital could be this name; where every noun has one, a capital tells nothing.
function Engine:is_name(vocabulary, word, capital)
	return capital and self.capital_nouns == 0 and self.letters:shape(vocabulary:shown_of(word)) == Letters.TITLE
end

--- Whether these letters are only the start of another word most of the time: « qu » is « qu’ ».
local function is_bare_head(vocabulary, word)
	local head = vocabulary:place_of(vocabulary:word(word) .. APOSTROPHE)
	return head >= 0 and vocabulary:alone_of(head) > vocabulary:alone_of(word)
end

function Engine:compare_edits(place, typed, capital, touches, contest)
	local vocabulary = place.vocabulary
	local costs = {}
	local keep = costs_keeper(costs)
	local index = vocabulary.index
	collect_edits(self, chars(typed), vocabulary.alphabet, touches, function(word, cost)
		local known = index[word]
		if known then keep(known, cost) end
	end)
	local letters = self.letters
	for word, cost in pairs(costs) do
		-- A name is written with its capital: a word without one is no mistake for it. One with a capital may be
		-- another name, which no list has.
		local text = vocabulary:word(word)
		if capital or not vocabulary:is_only_name(text) then
			if is_bare_head(vocabulary, word) then
				-- No answer, but a doubt: « ll » may be « l’ » as well as « il ».
				contest:add(typed, typed, nil, place:score(word) - cost)
			elseif letters:fold(text) ~= contest.refused then
				contest:add(text, vocabulary:shown_of(word), M.EDIT,
					place:score(word) - cost - (self:is_name(vocabulary, word, capital) and self.cost_name or 0))
			end
		end
	end
end

--- The words that differ from the typed one by the accents left out.
function Engine:compare_accents(place, typed, plain, contest)
	local vocabulary = place.vocabulary
	local typed_length = length(typed)
	local i = vocabulary:first_fold(plain)
	while vocabulary:fold_is(i, plain) do
		local word = vocabulary:place_at_fold(i)
		local accented = vocabulary:word(word)
		if accented ~= typed and length(accented) == typed_length and keeps_accents(self, typed, accented) then
			contest:add(accented, vocabulary:shown_of(word), M.ACCENT, place:score(word))
		end
		i = i + 1
	end
	local listed = vocabulary:accented(plain)
	if listed == nil or listed == typed or vocabulary:place_of(listed) >= 0 or not keeps_accents(self, typed, listed) then
		return
	end
	contest:add(listed, listed, M.ACCENT, 0)
end

--- The words that differ by accents or an apostrophe alone.
function Engine:compare_same_letters(place, plain, contest)
	local vocabulary = place.vocabulary
	local i = vocabulary:first_fold(plain)
	while vocabulary:fold_is(i, plain) do
		local word = vocabulary:place_at_fold(i)
		contest:add(vocabulary:word(word), vocabulary:shown_of(word), M.ACCENT, place:score(word))
		i = i + 1
	end
end

--- The user may have stopped before the end of a longer word: that answer competes, and changes nothing.
function Engine:compare_unfinished(place, typed, contest)
	local vocabulary = place.vocabulary
	local start = self.letters:fold(typed)
	local at = vocabulary:first_fold(start)
	local stop = vocabulary:end_of_folds(at, start)
	while vocabulary:fold_is(at, start) do at = at + 1 end
	local best = -1
	while at < stop do
		if best < 0 or vocabulary:alone_at_fold(at) > vocabulary:alone_of(best) then best = vocabulary:place_at_fold(at) end
		at = vocabulary:next_reaching(at + 1, vocabulary:alone_of(best) + 1)
	end
	if best >= 0 then contest:add(typed, typed, nil, place:score(best) - self.cost_unfinished) end
end

--- The words that sound like these letters: « restorant », « farmacie ».
function Engine:compare_sounds(place, plain, capital, contest)
	local vocabulary = place.vocabulary
	-- « daß » is « dass », not « das »: these letters are a word already but for its accents.
	if vocabulary:fold_is(vocabulary:first_fold(plain), plain) then return end
	for _, pair in ipairs(self.sounds[vocabulary]) do
		for way = 1, 2 do
			local heard = pair[way]
			local other = pair[3 - way]
			local at = plain:find(heard, 1, true)
			while at do
				local meant = plain:sub(1, at - 1) .. other .. plain:sub(at + #heard)
				local i = vocabulary:first_fold(meant)
				while vocabulary:fold_is(i, meant) do
					local word = vocabulary:place_at_fold(i)
					if not (self:is_name(vocabulary, word, capital)
						or (not capital and vocabulary:is_only_name(vocabulary:word(word)))) then
						contest:add(vocabulary:word(word), vocabulary:shown_of(word), M.EDIT, place:score(word) - self.cost_sound)
					end
					i = i + 1
				end
				at = plain:find(heard, at + 1, true)
			end
		end
	end
end

function Engine:split_at(place, context, first, second, between, glued, contest)
	local vocabulary = place.vocabulary
	local head = vocabulary:word(first)
	local tail = vocabulary:word(second)
	local spaced = between ~= ""
	-- « desue » is not « des UE »: initials are typed with their capitals.
	if self.letters:shape(vocabulary:shown_of(second)) == Letters.UPPER and length(tail) > 1 then return end
	local group = glued and ("languages." .. vocabulary.language .. ".glued") or "correction"
	local rules = self.rules
	if spaced and min(vocabulary:alone_of(first), vocabulary:alone_of(second)) < rules:number(group .. ".min_part_score") then
		return
	end
	local start = place:followed_by(tail)
	local after = place:after(context, head):score(second)
	-- Both scores are per billion: together they count that twice.
	local score = start:score(first) + after - CERTAIN_SCORE
		- (spaced and rules:number(group .. ".cost_space") or self.cost_apostrophe)
	contest:add(head .. between .. tail, vocabulary:shown_of(first) .. between .. vocabulary:shown_of(second), M.SPLIT,
		score)
end

function Engine:split(place, context, head, tail, between, glued, contest)
	local vocabulary = place.vocabulary
	local first = vocabulary:place_of(head)
	if first < 0 then return end
	local spaced = between ~= ""
	local second = vocabulary:place_of(tail)
	if second >= 0 and (spaced or not vocabulary:is_only_name(tail)) then
		self:split_at(place, context, first, second, between, glued, contest)
		return
	end
	if spaced then return end
	-- « cetait », « lecole »: who leaves the apostrophe out leaves the accents out too, and « Ecole » is no word.
	local plain = self.letters:fold(tail)
	local i = vocabulary:first_fold(plain)
	while vocabulary:fold_is(i, plain) do
		local word = vocabulary:place_at_fold(i)
		if keeps_accents(self, tail, vocabulary:word(word)) then
			self:split_at(place, context, first, word, between, glued, contest)
		end
		i = i + 1
	end
end

--- Two words typed without their space, or with a key beside the space bar.
--- @param glued boolean Whether nothing else explains the letters, which makes two words of them likelier.
function Engine:compare_splits(place, context, typed, glued, contest)
	local near = self.neighbors
	local list = chars(typed)
	local n = #list
	for cut = 1, n - 1 do
		local head = slice(list, 1, cut)
		local tail = slice(list, cut + 1, n)
		self:split(place, context, head .. APOSTROPHE, tail, "", glued, contest)
		-- « qu » never stands alone: « quil » is « qu’il ».
		if cut >= self.min_part_length and place.vocabulary:place_of(head .. APOSTROPHE) < 0 then
			if n - cut >= self.min_part_length then self:split(place, context, head, tail, " ", glued, contest) end
			if n - cut - 1 >= self.min_part_length and near:beside_space(list[cut + 1]) then
				self:split(place, context, head, slice(list, cut + 2, n), " ", glued, contest)
			end
		end
	end
end

--- What these letters write with an apostrophe: two words it joins, or one that holds it (« theres »).
function Engine:compare_elided(place, context, typed, contest)
	local vocabulary = place.vocabulary
	local plain = self.letters:fold(typed)
	local i = vocabulary:first_fold(plain)
	while vocabulary:fold_is(i, plain) do
		local word = vocabulary:place_at_fold(i)
		local held = vocabulary:word(word)
		if has_apostrophe(held) then contest:add(held, vocabulary:shown_of(word), M.ACCENT, place:score(word)) end
		i = i + 1
	end
	local list = chars(typed)
	for cut = 1, #list - 1 do
		self:split(place, context, slice(list, 1, cut) .. APOSTROPHE, slice(list, cut + 1, #list), "", false, contest)
	end
end

function Engine:compare_distant(place, typed, touches, mistakes, contest)
	local vocabulary = place.vocabulary
	local plain = self.letters:fold(typed)
	local near = self.neighbors
	-- A letter that folds into two has no touch of its own.
	local fell = (touches ~= nil and #touches == 2 * #plain) and touches or nil
	local slip = {
		cost = function(hit, meant, index) return self:cost_of(near, hit, meant, fell, index) end,
		brushed = function(hit, aimed, index) return self:brushed(near, hit, aimed, fell, index) end,
	}
	local costs = {}
	Distant.find(near, slip, { doubled = self.cost_doubled, swapped = self.cost_swapped, missing = self.cost_missing,
		added = self.cost_added }, vocabulary, plain, mistakes, costs_keeper(costs))
	for word, cost in pairs(costs) do
		local text = vocabulary:word(word)
		if not vocabulary:is_only_name(text) then
			local score = place:score(word) - cost - (place:is_followed() and self.cost_second_before or self.cost_second)
			contest:add(text, vocabulary:shown_of(word), M.EDIT, score)
		end
	end
end

--- The words with one more letter where a finger touched a key that writes none.
function Engine:compare_stray(place, typed, stray, contest)
	local list = chars(typed)
	if stray.at > #list then return end
	local vocabulary = place.vocabulary
	local letters = self.letters
	local near = self.neighbors
	local lower = letters:to_lower(stray.erased) or "null"
	local head, tail = slice(list, 1, stray.at), slice(list, stray.at + 1, #list)
	for _, letter in ipairs(vocabulary.alphabet) do
		-- An accented letter without a key of its own is held on the plain one.
		local plain = letters:fold(letter):match("^[^\128-\191][\128-\191]*")
		local square = math.max(near:square_from(letter, stray.x, stray.y), near:square_from(plain, stray.x, stray.y))
		if square >= 0 and square <= STRAY_REACH then
			local word = vocabulary:place_of(head .. lower .. letter .. tail)
			if word >= 0 and not vocabulary:is_only_name(vocabulary:word(word)) then
				contest:add(vocabulary:word(word), vocabulary:shown_of(word), M.EDIT,
					place:score(word) + self.gain_stray - round(fround(square * self.cost_touch_square)))
			end
		end
	end
end

local function end_of_run(list, start)
	local stop = start + 1
	while stop <= #list and list[stop] == list[start] do stop = stop + 1 end
	return stop
end

--- No word has three times the same letter: the likeliest one with two or one of them.
function Engine:repeated(places, typed, shape, touches)
	local contest = new_contest()
	local list = chars(typed)
	local start = 1
	while start <= #list do
		local stop = end_of_run(list, start)
		if stop - start >= 3 then
			for _, place in ipairs(places) do self:compare_edits(place, typed, shape ~= Letters.LOWER, touches, contest) end
			for kept = 1, 2 do
				local shorter = slice(list, 1, start - 1 + kept) .. slice(list, stop, #list)
				for _, place in ipairs(places) do
					local vocabulary = place.vocabulary
					local word = vocabulary:place_of(shorter)
					if word >= 0 then
						contest:add(shorter, vocabulary:shown_of(word), M.EDIT,
							place:score(word) - (stop - start - kept) * self.cost_doubled)
					elseif vocabulary:knows(shorter) then
						contest:add(shorter, shorter, M.EDIT, 0)
					else
						self:compare_accents(place, shorter, self.letters:fold(shorter), contest)
					end
				end
			end
		end
		start = stop
	end
	return contest
end

--- « Brrr », « pfff »: a sound held, without a vowel.
function Engine:is_sound(typed)
	local list = chars(typed)
	local is_held = false
	for i = 1, #list do
		local first = self.letters:fold(list[i]):sub(1, 1)
		if VOWELS[first] then return false end
		is_held = is_held or end_of_run(list, i) - i >= 3
	end
	return is_held
end

--- The only known word with a doubled letter written once. It may be a word that is never offered: the user is
--- writing it.
function Engine:without_repeat(typed)
	local list = chars(typed)
	local found = nil
	local start = 1
	while start <= #list do
		local stop = end_of_run(list, start)
		if stop - start >= 2 then
			local shorter = slice(list, 1, start) .. slice(list, stop, #list)
			local known = false
			for _, vocabulary in ipairs(self.languages) do
				local place = vocabulary:place_of(shorter)
				if place < 0 then
					known = known or (length(shorter) >= self.min_length_two and vocabulary:knows(shorter))
				else
					known = known or vocabulary:alone_of(place) >= self.usual
				end
			end
			if known then
				if found ~= nil then return nil end
				found = shorter
			end
		end
		start = stop
	end
	return found
end

--- Whether a word is a known one with the « s » of « Berlins ».
function Engine:is_possessive(lower)
	return lower:sub(-1) == "s" and self:is_right(lower:sub(1, -2), Letters.TITLE)
end

--- Whether an answer has a capital of its own, which one inside a sentence needs: a name is no noun mistyped.
function Engine:is_capital(shown, needed)
	return not needed or self.letters:shape(shown) == Letters.TITLE
end

local function number_of(self, vocabulary, name, strength)
	local own = "languages." .. vocabulary.language .. "." .. name
	local rules = self.rules
	if rules:has(own, strength) then return rules:number(own, strength) end
	return rules:number("correction." .. name, strength)
end

--- How much likelier another word must be here than one that exists: what its language says, else all of them.
local function margin(self, vocabulary, group, strength)
	return number_of(self, vocabulary, "margin_" .. group, strength)
end

--- What a word left alone so far needs besides, once two words stand after it.
local function late(self, vocabulary, is_late, strength)
	return is_late and margin(self, vocabulary, "beyond", strength) or 0
end

local function alone_of(vocabulary, word)
	local place = vocabulary:place_of(word)
	return place < 0 and 0 or vocabulary:alone_of(place)
end

--- The word typed without its accents, as it is shown, or nil. What the user took back is left as typed, and so is a
--- word that is right without them: in its own language unless the accented one is much likelier here, in another
--- one unless it is as likely.
function Engine:with_accents(places, typed, margins, strength, only_seldom, is_late)
	if self.names[typed] or self.user:is_kept(typed) then return nil end
	local plain = self.letters:fold(typed)
	local contest = new_contest()
	for _, place in ipairs(places) do self:compare_accents(place, typed, plain, contest) end
	if contest.word == nil then return nil end
	local common = NEVER
	for _, vocabulary in ipairs(self.languages) do common = max(common, alone_of(vocabulary, contest.word)) end
	for _, vocabulary in ipairs(self.guards) do
		if vocabulary:knows(typed) then
			local language_at = index_of(self.languages, vocabulary)
			if not language_at then
				if common < alone_of(vocabulary, typed) - self.foreign_accent then return nil end
			else
				local itself = vocabulary:place_of(typed)
				-- A rare word with no known frequency (« anticipe ») cannot be weighed: it is left alone, but beside a
				-- usual one of another language (« derriere » is an English word too).
				if itself < 0 then
					if not (common >= self.usual and not vocabulary:knows(contest.word)) then return nil end
				else
					local own = places[language_at]:score(itself)
					local wanted = margins == nil and CERTAIN_SCORE or number_of(self, vocabulary, margins, strength)
					-- « voila » is written now and then; « voilà » is what is meant nearly every time.
					local least = only_seldom
						and self.rules:number_if_any("languages." .. vocabulary.language .. ".accent_seldom_brief")
						or self.seldom_bare
					local seldom = typed == plain and least > 0 and common - vocabulary:alone_of(itself) >= least
					if only_seldom and not seldom then return nil end
					local needed = (not vocabulary:knows(contest.word)) and 0 or (seldom and idiv(wanted, 2) or wanted)
					if contest.score - own < needed + late(self, vocabulary, is_late, strength) then return nil end
				end
			end
		end
	end
	return contest.shown
end

--- Whether a spelling is a word without its accents, and no word by itself in a language the user writes.
function Engine:lacks_accents(lower)
	local places = {}
	local alone = Context.new("", "", BREAK, "")
	for _, vocabulary in ipairs(self.languages) do places[#places + 1] = place_at(self, vocabulary, alone, {}) end
	return self:with_accents(places, lower, nil, nil, false, false) ~= nil
end

--- What a word no text shows scores: much less when no dictionary has it either.
function Engine:stranger_score(word)
	return self:knows(word) and self.min_score or 0
end

local function joined_score(place, whole)
	local vocabulary = place.vocabulary
	local joined = vocabulary:place_of(whole)
	if joined < 0 or vocabulary:is_only_name(whole) then return idiv(NEVER, 2) end
	return place:score(joined)
end

--- The words one is written for, by the group of the reasons why.
function Engine:alike(vocabulary, group, context, typed)
	local homophones = self.homophones
	if group == MIXED_GROUP then return homophones:mixed(vocabulary, typed).list end
	if group == HOMOPHONE then return homophones:endings_of(vocabulary, typed).list end
	if group == CHOSEN then return homophones:chosen_of(vocabulary, typed).list end
	if length(typed) < self.min_length_accent or group == ELIDED then return {} end
	return homophones:after(context, group, vocabulary, typed).list
end

function Engine:compare_all(place, typed, words, are_forms, contest)
	local plain = self.letters:fold(typed)
	local vocabulary = place.vocabulary
	for _, other in ipairs(words) do
		-- An accent is never typed by mistake: « là » is not « la ».
		if other ~= plain then
			local word = vocabulary:place_of(other)
			contest:add(other, vocabulary:shown_of(word), M.EDIT, are_forms and place:score_as_form(word) or place:score(word))
		end
	end
end

--- The least of a margin among the languages that have a word.
local function least_margin(self, places, shown, group, strength)
	local least = MAX_INT
	local word = self.letters:to_lower(shown)
	for _, place in ipairs(places) do
		if word ~= nil and place.vocabulary:place_of(word) >= 0 then
			least = min(least, margin(self, place.vocabulary, group, strength))
		end
	end
	return least
end

--- The best score of a word as a form of another one, in any language; NEVER for two words.
local function form_score(self, places, shown)
	local best = NEVER
	local word = self.letters:to_lower(shown)
	for _, place in ipairs(places) do
		local known = word == nil and -1 or place.vocabulary:place_of(word)
		if known >= 0 then best = max(best, place:score_as_form(known)) end
	end
	return best
end

--- A word that exists, but that both its neighbors deny: « je pense que sa va » is « ça va ».
function Engine:out_of_place(places, context, typed, next_word, is_late, touches, strength)
	local own, own_form = NEVER, NEVER
	local contest = new_contest()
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
	local least = max(own, contest.score == NEVER and NEVER or contest.score - self.homophone_ahead)
	for _, group in ipairs({ MIXED_GROUP, ELIDED, Homophones.BOUND, Homophones.AGREED, HOMOPHONE, CHOSEN }) do
		local alike = new_contest()
		for _, place in ipairs(places) do
			local found = new_contest()
			local vocabulary = place.vocabulary
			if group == ELIDED then self:compare_elided(place, context, typed, found) end
			local are_forms = group ~= MIXED_GROUP and group ~= ELIDED
			self:compare_all(place, typed, self:alike(vocabulary, group, context, typed), are_forms, found)
			if found.kind ~= nil and found.score - (are_forms and own_form or own)
				>= margin(self, vocabulary, group, strength) + late(self, vocabulary, is_late, strength) then
				alike:add(found.word, found.shown, found.kind,
					are_forms and place:score(vocabulary:place_of(found.word)) or found.score)
			end
		end
		if alike.kind ~= nil and alike.score >= least then return { text = alike.shown, kind = alike.kind } end
	end
	-- « tu es à » is a sentence cut short more often than « tu es là ».
	if length(typed) == 1 and next_word == START then return nil end
	if contest.kind == nil then return nil end
	local needed = wrap32(least_margin(self, places, contest.word, "real", strength)
		+ (is_late and least_margin(self, places, contest.word, "beyond", strength) or 0))
	if contest.score - own < needed then return nil end
	if contest.second ~= NEVER and contest.score - contest.second < self.rules:number("correction.margin", strength) then
		return nil
	end
	return { text = contest.shown, kind = contest.kind }
end

--- Which margin a word that does not exist needs, by its length and while neither the next word nor the fingers
--- tell more.
function Engine:margin_of(typed, is_far, is_alone, is_blind)
	local n = length(typed)
	if n < self.min_length_accent then return is_alone and "_brief_alone" or "_brief" end
	if not is_alone then return "" end
	if is_far then return "_far" end
	return (is_blind and n == self.min_length_accent) and "_short_alone" or ""
end

--- What a word that does not exist could be: a mistake away, then two words, then two mistakes away.
--- @param is_alone boolean Whether it is short and no next word tells more yet.
function Engine:mistaken(places, context, typed, shape, touches, strays, is_alone)
	local plain = self.letters:fold(typed)
	local is_brief = length(typed) < self.min_length_accent
	local contest = new_contest()
	for _, place in ipairs(places) do
		if is_alone then contest.refused = plain else self:compare_same_letters(place, plain, contest) end
		self:compare_edits(place, typed, shape ~= Letters.LOWER, touches, contest)
		for _, stray in ipairs(strays) do self:compare_stray(place, typed, stray, contest) end
		if not is_brief then self:compare_sounds(place, plain, shape ~= Letters.LOWER, contest) end
		self:compare_splits(place, context, typed, false, contest)
		if not is_brief or is_alone then self:compare_unfinished(place, typed, contest) end
	end
	if contest.score >= self.min_score or is_brief then return contest end
	contest = new_contest()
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
function Engine:joined(places, typed, shape, strength)
	if shape == Letters.UPPER then return nil end
	local contest = new_contest()
	for _, place in ipairs(places) do self:compare_distant(place, typed, nil, 2, contest) end
	local word = contest.word
	local apostrophe_at = word and word:find(APOSTROPHE, 1, true)
	local is_it = contest.kind ~= nil and apostrophe_at ~= nil and apostrophe_at > 1 and contest.score >= self.min_score
		and (contest.second == NEVER or contest.score - contest.second >= self.rules:number("correction.margin_far", strength))
	if not is_it then return nil end
	return { text = self.letters:write(contest.shown, shape), kind = contest.kind }
end

--- The comma a finger missed for the last letter: « ouik je » is « oui, je » where « k » is beside « , ». A letter
--- beside the one before it was only brushed, and before another sign no comma was meant.
function Engine:lost_comma(typed, word, next_word)
	local list = chars(typed)
	local last = #list
	if next_word == START or next_word == BREAK or slice(list, 1, last - 1) ~= word then return "" end
	local hit, before = list[last], list[last - 1]
	local near = self.neighbors
	if hit ~= before and not near:touching(hit, before) and near:touching(hit, COMMA) then return COMMA end
	return ""
end

--- What a finished word should have been, or nil to leave it alone.
--- @param context table Context.
--- @param next_word string|nil The word after it, in lower case; START when the sentence ends there, BREAK before a
---   comma, a quote or a number; nil while it is not known.
--- @param beyond string|nil The word after the next one, in lower case, or a mark of Context; nil while it is not known.
--- @param strength string
--- @param touches table|nil Where the finger fell for each typed letter, x then y, in the unit of the keys; nil when
---   it is not known (a physical keyboard).
--- @param strays table|nil The touches that wrote no letter: { at, x, y, erased }.
--- @return table|nil { text, kind }
function Engine:correct(context, next_word, beyond, strength, touches, strays)
	strays = strays or {}
	if beyond ~= nil and next_word == nil then error("a second word after no next one: " .. beyond, 2) end
	local letters = self.letters
	local typed = letters:to_lower(context.typed)
	local shape = letters:shape(context.typed)
	if typed == nil or typed == "" then return nil end
	local typed_length = length(typed)
	if touches ~= nil and #touches ~= 2 * typed_length then
		error(floor(#touches / 2) .. " touches for " .. typed_length .. " letters", 2)
	end
	-- « A » alone starts a sentence more often than it is an initial.
	if typed_length == 1 and next_word == nil then return nil end
	-- A capital inside a sentence is a name, but in a language that writes every noun with one.
	local inside = shape == Letters.TITLE and not context:starts_sentence()
	if shape == Letters.MIXED or (inside and self.capital_nouns == 0) then return nil end
	local places = {}
	local learned_after = self.user:after(context.second)
	local is_listed = self:is_listed(typed)
	for _, vocabulary in ipairs(self.languages) do
		local place = place_judged(self, vocabulary, context, learned_after, next_word)
		if beyond ~= nil then place:reaching(beyond) end
		places[#places + 1] = is_listed and place:for_anyone() or place
	end

	local known = self:knows(typed)
	if has_apostrophe(typed) then
		if known or inside then return nil end
		return self:joined(places, typed, shape, strength)
	end
	local is_brief = typed_length < self.min_length_accent
	local accented = nil
	if not is_brief or known then
		local margins = is_brief and "accent_before_margin" or (next_word == nil and "accent_alone_margin" or "accent_margin")
		accented = self:with_accents(places, typed, margins, strength, is_brief and next_word == nil, beyond ~= nil)
		if accented ~= nil and not self:is_capital(accented, inside) then accented = nil end
	end
	local rest = typed_length < self.min_word_length or (known and self:is_right(typed, shape))
		or (inside and (typed_length < self.capital_nouns or self:is_possessive(typed)))
		-- Short capitals are initials more often than a mistake.
		or shape == Letters.UPPER
	if accented ~= nil and known and typed_length > 1 and next_word ~= nil and shape == Letters.LOWER then
		-- « tu mange » is « tu manges » rather than « mangé »: the accents are not the only ending left out.
		local form = self:out_of_place(places, context, typed, next_word, beyond ~= nil, touches, strength)
		if form ~= nil and form_score(self, places, form.text)
			> wrap32(form_score(self, places, letters:to_lower(accented))
				+ least_margin(self, places, form.text, "form", strength)) then
			return form
		end
	end
	if accented ~= nil and (known or rest) then return { text = letters:write(accented, shape), kind = M.ACCENT } end
	if self.user:is_kept(typed) then return nil end
	if rest then
		local is_doubtful = known and next_word ~= nil and shape == Letters.LOWER and not self.names[typed]
			and (is_listed or not self.user:knows(typed))
		if not is_doubtful then return nil end
		return self:out_of_place(places, context, typed, next_word, beyond ~= nil, touches, strength)
	end

	if self:is_sound(typed) then return nil end
	local contest = self:repeated(places, typed, shape, touches)
	if contest.kind == nil then
		contest = self:mistaken(places, context, typed, shape, touches, strays, is_brief and next_word == nil)
		local is_far = contest.is_far and contest.kind == M.EDIT
		local least = is_far and (next_word == nil and self.min_score_far or self.min_score_far_before) or self.min_score
		local is_found = contest.kind ~= nil and contest.score >= least
		local once = (inside or is_brief) and nil or self:without_repeat(typed)
		local wanted = self.rules:number("correction.margin" .. self:margin_of(typed, is_far, next_word == nil,
			touches == nil), strength)
		if is_found and typed_length > self.min_length_accent + 1 and contest.word == once then
			wanted = idiv(wanted, 2)
		end
		-- The accents alone, or two words that an apostrophe joins, are no guess between two.
		local is_sure = not is_brief and ((contest.kind == M.ACCENT and accented ~= nil)
			or (contest.kind == M.SPLIT and has_apostrophe(contest.word)))
		local close = contest.second ~= NEVER and contest.score - contest.second < wanted
		if not is_found or (close and not is_sure) then
			if accented ~= nil and not is_brief then return { text = letters:write(accented, shape), kind = M.ACCENT } end
			if is_found or once == nil then return nil end
			return { text = letters:write(once, shape), kind = M.EDIT }
		end
	end
	if not self:is_capital(contest.shown, inside) then return nil end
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
	local accents, mistakes = new_listing(), new_listing()
	for _, vocabulary in ipairs(self.languages) do
		local place = place_at(self, vocabulary, context, learned_after)
		self:compare_same_letters(place, plain, accents)
		self:compare_accents(place, typed, plain, accents)
		if length(typed) >= self.min_word_length then
			self:compare_edits(place, typed, shape ~= Letters.LOWER, nil, mistakes)
			if not self:is_right(typed, shape) then self:compare_splits(place, context, typed, true, mistakes) end
		end
	end
	for _, listing in ipairs({ accents, mistakes }) do
		for _, entry in ipairs(offers_ranked(listing.offers)) do
			local text = letters:write(entry.text, shape)
			if #chosen == count or (listing == mistakes and entry.score < self.min_score) then break end
			if text ~= context.typed and not contains(chosen, text) then chosen[#chosen + 1] = text end
		end
	end
	return chosen
end

--- The one word that a space cut in two (« bon jour », « impor tant »), or nil: it takes the place of the word typed
--- and of the one before it. To ask only when a space alone parts them: a dash is there on purpose.
--- @param context table The word just typed, after the one it may belong to.
--- @param next_word string|nil As correct() is told it.
--- @return table|nil { text, kind }
function Engine:join(context, next_word, strength)
	local letters, user = self.letters, self.user
	local stop = letters:to_lower(context.typed)
	local start = context.second
	local first_unit = Text.units(start)[1]
	local is_word = stop ~= nil and stop ~= "" and letters:shape(context.typed) == Letters.LOWER
		and not has_apostrophe(stop) and first_unit ~= nil and Context.is_letter(first_unit) and not has_apostrophe(start)
	if not is_word or length(start) + length(stop) < self.min_length_joined or user:is_kept(stop) or user:is_kept(start) then
		return nil
	end
	if self.names[start] or self.names[stop] or self:is_own(stop) or self:is_own(start) then return nil end
	local before = context:of_previous()
	local learned_after = user:after(before.second)
	local apart = NEVER
	for _, other in ipairs(self.languages) do
		local first = other:place_of(start)
		local second = other:place_of(stop)
		local there = place_judged(self, other, before, learned_after, next_word):for_anyone()
		local one = first < 0 and self:stranger_score(start) or there:followed_by(stop):score(first)
		local two = second < 0 and self:stranger_score(stop) or there:after(before, start):score(second)
		apart = max(apart, one + two - CERTAIN_SCORE)
	end
	local best = nil
	local most = 0
	for _, vocabulary in ipairs(self.languages) do
		local place = place_judged(self, vocabulary, before, learned_after, next_word):for_anyone()
		local least = margin(self, vocabulary, "joined", strength)
		local joined = joined_score(place, start .. stop)
		if joined - apart >= least and joined - apart > most then
			most = joined - apart
			best = { text = vocabulary:shown_of(vocabulary:place_of(start .. stop)), kind = M.JOIN }
		end
		if joined - apart < least then
			-- « bo jour »: the finger hit the space bar for a letter just above it.
			for _, missed in ipairs(self.neighbors:around(" ")) do
				local whole = start .. missed .. stop
				local gained = joined_score(place, whole) - (self:is_listed(start) and self.cost_space_hit
					or self.cost_neighbour) - apart
				if gained >= least and gained > most then
					most = gained
					best = { text = vocabulary:shown_of(vocabulary:place_of(whole)), kind = M.JOIN }
				end
			end
		end
	end
	return best
end




-- ===================================
-- ===================================
-- ======= 6/ A sign for a letter ====
-- ===================================
-- ===================================

local APOSTROPHE_UNIT, STRAIGHT_UNIT = 0x2019, 0x27

local function is_apostrophe_unit(unit)
	return unit == STRAIGHT_UNIT or unit == APOSTROPHE_UNIT
end

--- Whether a code unit is a part of a word.
local function is_written(unit)
	return Context.is_letter(unit) or is_apostrophe_unit(unit)
end

--- Where the only code unit of a word that is no letter stands (from 0), or -1 when there is none, or several.
local function lone_sign(token)
	local found = -1
	for i = 1, #token do
		if not is_written(token[i]) then
			if found >= 0 then return -1 end
			found = i - 1
		end
	end
	return found
end

local function lone_apostrophe(token)
	local first_straight, first_curly, last_straight, last_curly = -1, -1, -1, -1
	for i = 1, #token do
		if token[i] == STRAIGHT_UNIT then
			if first_straight < 0 then first_straight = i - 1 end
			last_straight = i - 1
		elseif token[i] == APOSTROPHE_UNIT then
			if first_curly < 0 then first_curly = i - 1 end
			last_curly = i - 1
		end
	end
	local at = max(first_straight, first_curly)
	return at == max(last_straight, last_curly) and at or -1
end

--- How likely the sign was meant, both sides of it being words: « fin,il ».
function Engine:apart(units, at, next_word)
	local letters = self.letters
	local start = at
	while start > 0 and Context.is_letter(units[start]) do start = start - 1 end
	local left = letters:to_lower(Text.from_units(units, start + 1, at))
	local after = Context.of(Text.from_units(units, 1, #units), self.elisions, self.shortened, letters)
	local right = letters:to_lower(after.typed)
	if left == nil or right == nil then return CERTAIN_SCORE end
	local best = NEVER
	for _, vocabulary in ipairs(self.languages) do
		local first = vocabulary:place_of(left)
		local second = vocabulary:place_of(right)
		if not ((first < 0 and left ~= "") or (second < 0 and right ~= "")) then
			local one = left == "" and CERTAIN_SCORE or vocabulary:alone_of(first)
			local two = right == "" and CERTAIN_SCORE or place_judged(self, vocabulary, after, {}, next_word):score(second)
			best = max(best, one + two - CERTAIN_SCORE)
		end
	end
	return best
end

--- Adds to a contest the words that a text ends with, once a letter stands where the sign was.
function Engine:compare_mended(units, start, next_word, cost, contest)
	local letters = self.letters
	local text = Text.from_units(units, 1, #units)
	local context = Context.of(text, self.elisions, self.shortened, letters)
	local typed = letters:to_lower(context.typed)
	local shape = letters:shape(context.typed)
	if typed == nil or typed == "" or shape == Letters.MIXED then return end
	-- « m/s » is no « m’s ».
	if length(typed) == 1 and is_apostrophe_unit(units[#units - 1]) then return end
	local typed_units = #Text.units(context.typed)
	local head = Text.from_units(units, start + 1, #units - typed_units)
	local plain = letters:fold(typed)
	local has_mark = has_apostrophe(typed)
	for _, vocabulary in ipairs(self.languages) do
		local place = place_judged(self, vocabulary, context, {}, next_word)
		local i = vocabulary:first_fold(plain)
		while vocabulary:fold_is(i, plain) do
			local word = vocabulary:place_at_fold(i)
			local meant = vocabulary:word(word)
			local fits
			if has_mark then fits = typed == meant else fits = keeps_accents(self, typed, meant) end
			if fits then
				local shown = head .. letters:write(vocabulary:shown_of(word), shape)
				contest:add(shown, shown, M.EDIT, place:score(word) - cost)
			end
			i = i + 1
		end
	end
end

--- What letters and one sign or digit among them should have been when the finger missed a letter for the sign's
--- key: « ;e » is « Je » where « ; » is beside « j »; or nil. To ask before correct(), for what stands since the last
--- space.
--- @param before string The text before the cursor, up to the last character of these.
--- @param next_word string|nil As correct() is told it.
--- @param touches table|nil As correct() is told them, for each code unit since the last space.
--- @return table|nil { text, kind }: all that stands since the last space, written right.
function Engine:mend(before, next_word, strength, touches)
	local letters = self.letters
	local units = Text.units(before)
	local start = #units
	while start > 0 and not Context.is_whitespace(units[start]) do start = start - 1 end
	local token = {}
	for i = start + 1, #units do token[#token + 1] = units[i] end
	if touches ~= nil and #touches ~= 2 * #token then
		error(floor(#touches / 2) .. " touches for « " .. Text.from_units(token, 1, #token) .. " »", 2)
	end
	local of = function(text) return Context.of(text, self.elisions, self.shortened, letters) end
	local at = lone_sign(token)
	if at < 0 and lone_apostrophe(token) >= 0 then
		-- « pou' » is « pour », and « g'and » is « grand »: no word stands on both sides of it.
		local mark = lone_apostrophe(token)
		local whole = letters:to_lower(of(before).typed)
		if mark == 0 or (whole ~= nil and has_apostrophe(whole) and not self:knows(whole)) then at = mark end
	end
	if at < 0 or #token == 1 then return nil end
	local sign_unit = token[at + 1]
	local sign = Text.utf8(sign_unit)
	-- « word, » ends with a sign that was meant, unless what it leaves is no word: « bonjou. ».
	local is_end = at == #token - 1 and ENDS[sign] == true
	local left = letters:to_lower(of(Text.from_units(units, 1, start + at)).typed)
	if is_end and (left == nil or left == "" or self:knows(left)) then return nil end
	-- « M. », « J. »: a letter and its dot are an initial.
	if #token == 2 and token[2] == 0x2E then return nil end
	-- « :s » is a smiley, and « ;e » says nothing before the word after it.
	if #token < self.min_length_accent and (next_word == nil or next_word == START or next_word == BREAK) then return nil end
	local near = self.neighbors
	local contest = new_contest()
	local apart = self:apart(units, start + at, next_word)
	-- « TO.JOURS » wants a capital; the only one of « .N » tells nothing.
	local written = (#token > 2 and letters:shape(Text.from_units(token, 1, #token)) == Letters.UPPER) and Letters.UPPER
		or Letters.LOWER
	local plain_sign = near:plain(sign)
	for _, letter in ipairs(near:around(sign)) do
		local unit = Text.code(letter)
		if is_written(unit) and not (at == 0 and is_apostrophe_unit(unit)) then
			local mended = {}
			for i = 1, start + at do mended[i] = units[i] end
			for _, u in ipairs(Text.units(letters:write(letter, written))) do mended[#mended + 1] = u end
			for i = start + at + 2, #units do mended[#mended + 1] = units[i] end
			self:compare_mended(mended, start, next_word, self:cost_of(near, plain_sign, letter, touches, at), contest)
		end
	end
	if contest.kind == nil or contest.score < self.min_score then return nil end
	if contest.score - max(0, max(apart, contest.second)) < self.rules:number("correction.margin_sign", strength) then
		return nil
	end
	local is_capital = at == 0 and ((plain_sign ~= sign and not is_apostrophe_unit(sign_unit))
		or of(Text.from_units(units, 1, start)):starts_sentence())
	return { text = is_capital and letters:write(contest.shown, Letters.TITLE) or contest.shown, kind = M.EDIT }
end

return M

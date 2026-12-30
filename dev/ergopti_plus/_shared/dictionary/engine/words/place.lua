--- _shared/dictionary/engine/words/place.lua

--- ==============================================================================
--- MODULE: Words In Context, Where A Word Stands (Shared)
--- DESCRIPTION:
--- The ranking of WordEngine.java: what the words before say of a word, in one
--- language, with what the user's own typing adds, the kinds of words around
--- and the word after when it is known. One ranking serves suggestions,
--- next letters and corrections alike: the score of a word in its place.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Context = require("dictionary.engine.words.context")
local Vocabulary = require("dictionary.engine.words.data.vocabulary")
local U = require("dictionary.engine.words.util")

local M = {}

local NEVER = U.NEVER
local PERCENT = 100
--- Which of the words around stands after the one judged.
local AFTER = Vocabulary.POSITIONS
local START, BREAK = Context.START, Context.BREAK
local less, fround, round = Text.less, Text.fround, Text.round
local floor = math.floor
local min, max, index_of, starts_with = U.min, U.max, U.index_of, U.starts_with





-- ===================================
-- ===================================
-- ======= 1/ The words before =======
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

--- How much less the last words look like this language than like the likeliest one; 0 with one language.
--- @param engine table The engine.
function M.foreign(engine, vocabulary, context)
	if #engine.languages < 2 then return 0 end
	return behind(engine, vocabulary, context)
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





-- ===================================
-- ===================================
-- ======= 2/ A place ================
-- ===================================
-- ===================================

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



M.from = place_from
M.at = place_at
M.judged = place_judged
M.typed = place_typed
M.named_of = named_of
M.named_keep = named_keep
M.with_pair = with_pair

return M

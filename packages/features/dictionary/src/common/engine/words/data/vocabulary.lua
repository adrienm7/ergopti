--- common/dictionary/engine/words/data/vocabulary.lua

--- ==============================================================================
--- MODULE: Words In Context, One Language (Shared)
--- DESCRIPTION:
--- One language: its dictionary (build-dictionaries.cjs) and its words in
--- context (build-word-context.cjs), as Vocabulary.java reads them. The files
--- stay as their texts, whose sorted lines are found by halves; the words that
--- may be offered are numbered from 0 as in Java, by their place, and found by
--- a table of their own.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local WordFile = require("dictionary.engine.words.data.word_file")
local Folds = require("dictionary.engine.words.data.folds")
local Triples = require("dictionary.engine.words.data.triples")

local M = {}
local Vocabulary = {}
Vocabulary.__index = Vocabulary

local DICTIONARY_FORMAT = "1"
local CONTEXT_FORMAT = "3"
--- Where the words that speak for another one stand: three, two and one before it, then one after it.
M.POSITIONS = 4
local POSITIONS = M.POSITIONS
--- The classes of what is no word of this language.
local UNKNOWN_CLASS = 0
local START_CLASS = 1
local BREAK_CLASS = 2
local NO_CLASS = 3
--- The best score without context is kept for each block of this many words sorted by fold.
local BLOCK = Folds.BLOCK

local byte, sub, find = string.byte, string.sub, string.find
local floor = math.floor
local less = Text.less




-- ===================================
-- ===================================
-- ======= 1/ Numbers ================
-- ===================================
-- ===================================

local function signed(value)
	return value < 128 and value or value - 256
end

--- How many classes a grammar of this many scores has.
local function side(scores)
	local count = floor(math.sqrt(scores / POSITIONS) + 0.5)
	if count * count * POSITIONS ~= scores then error("a grammar of " .. scores .. " scores", 3) end
	return count
end




-- ===================================
-- ===================================
-- ======= 2/ Loading ================
-- ===================================
-- ===================================

--- Numbers a word, unless it is numbered already.
local function number(self, word, score, display)
	if self.index[word] then return end
	local place = self.count
	self.count = place + 1
	self.words[place + 1] = word
	self.alone[place + 1] = score
	self.index[word] = place
	if display then self.shown[place] = display end
end

local SLICE = Folds.SLICE

--- Numbers the words of the lines « score, separator, words ».
local function place_all(self, file, from, to, separator, step)
	local letters = self.letters
	local at = from
	while at <= to do
		local stop = WordFile.line_end(file, at)
		local mark = find(file, separator, at, true)
		local score = tonumber(sub(file, at, mark - 1))
		if score > 127 then error("a score beyond a byte: " .. score, 3) end
		for word in sub(file, mark + 1, stop):gmatch("[^ ]+") do
			if word:find("^[a-z]+$") then
				number(self, word, score, nil)
			else
				local lower = letters:to_lower(word)
				if not lower then error("no word: « " .. word .. " »", 3) end
				number(self, lower, score, lower ~= word and word or nil)
			end
			if self.count % SLICE == 0 then step() end
		end
		at = stop + 2
	end
end

--- The folded spelling of every word, by place, and the letters the words use, in the order of charset.txt.
local function folds_of(self, step)
	local letters = self.letters
	local used, plain = {}, {}
	for place = 0, self.count - 1 do
		if place % SLICE == 0 then step() end
		local word = self.words[place + 1]
		for c in word:gmatch("[^\128-\191][\128-\191]*") do used[c] = true end
		local fold = letters:fold(word)
		if fold:find("[^a-z]") then error("a fold beyond a to z: « " .. fold .. " »", 4) end
		plain[place + 1] = fold
	end
	local alphabet = {}
	for _, letter in ipairs(letters.list) do
		if used[letter] then alphabet[#alphabet + 1] = letter end
	end
	return plain, alphabet
end

--- The number of the one letter a letter folds into (triples.lua), or false: « ’ » folds into none, « œ » into two.
function Vocabulary:fold_number(letter)
	local fold = self.letters:fold(letter)
	return #fold == 1 and Triples.number_of(byte(fold))
end

--- Sorts the words by their folded spelling, those alike by their place.
local function sort_by_fold(self, step)
	local plain, alphabet = folds_of(self, step)
	self.alphabet = alphabet
	self.alphabet_folds = {}
	for i, letter in ipairs(alphabet) do self.alphabet_folds[i] = Vocabulary.fold_number(self, letter) end
	local order = Folds.order_of(plain, self.count, step)
	local folds, by_fold, highest, positions = {}, {}, {}, {}
	local alone = self.alone
	for i = 1, #order do
		if i % SLICE == 0 then step() end
		local place = order[i]
		folds[i] = plain[place + 1]
		by_fold[i] = place
		-- A fold that is its one word is found by the index of the words.
		if folds[i] == folds[i - 1] then
			positions[folds[i]] = positions[folds[i]] or i - 2
		elseif self.words[place + 1] ~= folds[i] then
			positions[folds[i]] = i - 1
		end
		local block = floor((i - 1) / BLOCK) + 1
		highest[block] = math.max(highest[block] or 0, alone[place + 1])
		if i > 1 and less(folds[i], folds[i - 1]) then error("the folds are out of order", 3) end
	end
	for block = 1, floor(#order / BLOCK) + 1 do highest[block] = highest[block] or 0 end
	self.folds, self.by_fold, self.highest, self.positions = folds, by_fold, highest, positions
	self.shared, self.shared_least = Folds.shared_of(folds, step)
	self.starts = Folds.starts_of(folds, step)
	self.in_a_row = Triples.of(folds, step)
	self.ends = Triples.ends_of(folds, step)
end

--- Reads one language.
--- @param dictionary string The content of <language>.txt.
--- @param context string The content of context.txt.
--- @param letters table Letters.
--- @param step function|nil Called about every millisecond of work, to let the caller pause there (a coroutine's
---   yield): typing goes on while a language loads.
--- @return table
function M.new(dictionary, context, letters, step)
	step = step or function() end
	local self = setmetatable({
		letters = letters, words = {}, alone = {}, index = {}, shown = {}, count = 0, followers = {},
	}, Vocabulary)
	self.language = WordFile.header(dictionary, "language ")
	local named = WordFile.header(context, "language ")
	if self.language ~= named then
		error("the context of " .. named .. " beside the words of " .. self.language, 2)
	end
	if WordFile.header(dictionary, "format ") ~= DICTIONARY_FORMAT or WordFile.header(context, "format ") ~= CONTEXT_FORMAT then
		error("word data of another format", 2)
	end
	local from, to = WordFile.section(context, "words", "pairs")
	place_all(self, context, from, to, ":", step)
	self.predicted = self.count
	from, to = WordFile.section(dictionary, "frequent", "lexicon")
	place_all(self, dictionary, from, to, "\t", step)
	local classes_from, classes_to = WordFile.section(context, "classes", "grammar")
	self.classes = WordFile.hexadecimal(context, classes_from, classes_to, step)
	if #self.classes ~= self.count then
		error(#self.classes .. " classes for " .. self.count .. " words of " .. self.language, 2)
	end
	local grammar_from, grammar_to = WordFile.section(context, "grammar", "nouns")
	local nouns_from, nouns_to = WordFile.section(context, "nouns", "end")
	self.nouns, self.noun_classes = WordFile.nouns(context, nouns_from, nouns_to, self.count)
	self.grammar = WordFile.hexadecimal(context, grammar_from, grammar_to, step)
	self.class_count = side(#self.grammar)
	for _, part in ipairs({ { "pairs", context, "pairs", "triples" }, { "triples", context, "triples", "classes" },
		{ "lexicon", dictionary, "lexicon", "accents" }, { "accents", dictionary, "accents", "completions" } }) do
		local first, last = WordFile.section(part[2], part[3], part[4])
		self[part[1]] = WordFile.lines(part[2], first, last, step)
	end
	sort_by_fold(self, step)
	return self
end




-- ===================================
-- ===================================
-- ======= 3/ Questions ==============
-- ===================================
-- ===================================

--- The words that follow a context, with their score there, best first, or nil.
local function followers(self, found, key)
	local cache = self.followers
	local known = cache[key]
	if known ~= nil then return known or nil end
	local from = WordFile.find_line(found, key)
	if not from then
		cache[key] = false
		return nil
	end
	local text = found.text
	local words, scores, by_word = {}, {}, {}
	local n = 0
	local score = 0
	for token, sign in sub(text, from, WordFile.line_end(text, from)):gmatch("([^ :;]*)([ :;]?)") do
		if token == "" and sign == "" then break end
		if sign == ":" then
			score = tonumber(token)
		else
			local id = tonumber(token, 36)
			n = n + 1
			words[n] = id
			scores[n] = score
			if by_word[id] == nil then by_word[id] = score end
		end
	end
	local out = { words = words, scores = scores, by_word = by_word }
	cache[key] = out
	return out
end

--- The score of a word after a context, or -1.
function M.score_of(followed, word)
	return followed.by_word[word] or -1
end

--- The words after one word, or nil.
function Vocabulary:after(before)
	return followers(self, self.pairs, before)
end

--- The words after two words, or nil.
function Vocabulary:after_two(first, second)
	if first == "" then return nil end
	return followers(self, self.triples, first .. " " .. second)
end

--- The class of a word around another one, or of a mark of Context.
function Vocabulary:class_of(around)
	if around == "" then return NO_CLASS end
	if around == "^" then return START_CLASS end
	if around == "#" then return BREAK_CLASS end
	local place = self.index[around]
	return place and byte(self.classes, place + 1) or UNKNOWN_CLASS
end

--- Whether the nouns have a class, named by its letter.
function Vocabulary:has_noun_class(class)
	return #class == 1 and find(self.noun_classes, class, 1, true) ~= nil
end

--- Whether a word is a noun of a class, named by its letter, or of any class without one.
function Vocabulary:is_noun(place, class)
	local classes = self.nouns[place]
	return classes ~= nil and (class == nil or find(classes, class, 1, true) ~= nil)
end

--- How much a class at one position speaks for a word there, in the unit of the scores.
function Vocabulary:agreement(position, around, place)
	local count = self.class_count
	return signed(byte(self.grammar, (position * count + around) * count + byte(self.classes, place + 1) + 1))
end

--- The place of a lower-case word that may be offered or corrected to, or -1.
function Vocabulary:place_of(word)
	return self.index[word] or -1
end

--- The letter of a word at an index (from 0), or nil after its end.
function Vocabulary:letter(place, at)
	local i = 0
	for c in self.words[place + 1]:gmatch("[^\128-\191][\128-\191]*") do
		if i == at then return c end
		i = i + 1
	end
	return nil
end

function Vocabulary:word(place)
	return self.words[place + 1]
end

--- The word with its own capitals.
function Vocabulary:shown_of(place)
	return self.shown[place] or self.words[place + 1]
end

--- Its score without context.
function Vocabulary:alone_of(place)
	return self.alone[place + 1]
end

--- The order of two words, which is that of their letters.
function Vocabulary:compare_words(a, b)
	return Text.compare(self.words[a + 1], self.words[b + 1])
end

--- Whether a word is only a name: the context data write it with a capital, and no dictionary lists it.
function Vocabulary:is_only_name(word)
	local place = self.index[word]
	return place ~= nil and self.shown[place] ~= nil and not self:is_listed(word)
end

--- Whether a lower-case word exists.
function Vocabulary:knows(word)
	return self.index[word] ~= nil or self:is_listed(word)
end

--- Whether the dictionary lists a word, whatever its frequency.
function Vocabulary:is_listed(word)
	if word == "" then return false end
	local head = word:match("^[^\128-\191][\128-\191]*[^\128-\191]?[\128-\191]*")
	local found = self.lexicon
	local from = WordFile.find_line(found, head)
	if not from then return false end
	local text = found.text
	local to = WordFile.line_end(text, from) + 1
	-- The words of a line are between spaces and in order: they are found by halves too.
	while from < to do
		local at = floor((from + to) / 2)
		while at > from and byte(text, at - 1) ~= 32 do at = at - 1 end
		local stop = at
		while stop < to and byte(text, stop) ~= 32 do stop = stop + 1 end
		local own = sub(text, at, stop - 1)
		if own == word then return true end
		if less(own, word) then from = stop + 1 else to = at end
	end
	return false
end

--- The one accented word an unaccented spelling stands for, or nil.
function Vocabulary:accented(fold)
	local from = WordFile.find_line(self.accents, fold)
	if not from then return nil end
	return sub(self.accents.text, from, WordFile.line_end(self.accents.text, from))
end

--- Goes through every known word once: those with a score, then those the dictionary only lists.
--- @param visit function visit(word, score)
function Vocabulary:each(visit)
	for place = 0, self.count - 1 do visit(self.words[place + 1], self.alone[place + 1]) end
	local text = self.lexicon.text
	for _, start in ipairs(self.lexicon.starts) do
		local tab = find(text, "\t", start, true)
		for word in sub(text, tab + 1, WordFile.line_end(text, tab)):gmatch("[^ ]+") do
			if not self.index[word] then visit(word, 0) end
		end
	end
end




-- ===================================
-- ===================================
-- ======= 4/ Words by their fold ====
-- ===================================
-- ===================================

--- Whether the fold at a position (from 0) comes before a prefix.
local function is_before(folds, position, prefix)
	local own = folds[position + 1]
	local n = #prefix
	for i = 1, n do
		if i > #own then return true end
		local a, b = byte(own, i), byte(prefix, i)
		if a ~= b then return a < b end
	end
	return false
end

--- The first position whose folded word is not before a prefix.
function Vocabulary:first_fold(prefix)
	local low, high = 0, self.count
	local folds = self.folds
	while low < high do
		local middle = floor((low + high) / 2)
		if is_before(folds, middle, prefix) then low = middle + 1 else high = middle end
	end
	return low
end

local function starts_with(text, prefix)
	return sub(text, 1, #prefix) == prefix
end

--- Whether a position exists and its folded word starts with a prefix.
function Vocabulary:fold_starts(position, prefix)
	return position < self.count and starts_with(self.folds[position + 1], prefix)
end

--- The position after the last one that starts with a prefix, from the first one that does.
function Vocabulary:end_of_folds(first, prefix)
	local folds = self.folds
	local low, high = first, self.count
	local step = 1
	while low + step < high do
		if starts_with(folds[low + step + 1], prefix) then low = low + step else high = low + step end
		step = step * 2
	end
	while low < high do
		local middle = floor((low + high) / 2)
		if starts_with(folds[middle + 1], prefix) then low = middle + 1 else high = middle end
	end
	return low
end

--- The position after the last one whose fold shares its first letters with the fold at a position, from that one:
--- end_of_folds() for the prefix of that length, without reading a fold.
function Vocabulary:group_end(at, depth)
	local shared, least = self.shared, self.shared_least
	local last = self.count - 1
	-- shared holds, at k + 1, what the folds at k and k + 1 share.
	local k = at
	while k < last do
		if k % BLOCK == 0 and k + BLOCK <= last and least[k / BLOCK + 1] >= depth then
			k = k + BLOCK
		elseif byte(shared, k + 1) < depth then
			return k + 1
		else
			k = k + 1
		end
	end
	return self.count
end

--- The next position from this one, whole blocks skipped, whose score may reach at least this much.
function Vocabulary:next_reaching(position, least)
	local at = position
	local highest = self.highest
	local count = self.count
	while at < count and highest[floor(at / BLOCK) + 1] < least do at = (floor(at / BLOCK) + 1) * BLOCK end
	return at
end

--- Whether some word has this folded spelling.
function Vocabulary:has_fold(fold)
	return self.positions[fold] ~= nil or self.index[fold] ~= nil
end

--- Goes through the places of the words with one folded spelling.
--- @param visit function visit(place, cost)
--- @param cost integer Given as it is.
function Vocabulary:each_folded(fold, visit, cost)
	local position = self.positions[fold]
	if not position then
		local place = self.index[fold]
		if place then visit(place, cost) end
		return
	end
	local folds = self.folds
	while folds[position + 1] == fold do
		visit(self.by_fold[position + 1], cost)
		position = position + 1
	end
end

--- Whether a position exists and its folded word is this one.
function Vocabulary:fold_is(position, fold)
	return position < self.count and self.folds[position + 1] == fold
end

--- The score without context of the word at a position.
function Vocabulary:alone_at_fold(position)
	return self.alone[self.by_fold[position + 1] + 1]
end

function Vocabulary:place_at_fold(position)
	return self.by_fold[position + 1]
end

function Vocabulary:fold_at(position)
	return self.folds[position + 1]
end

return M

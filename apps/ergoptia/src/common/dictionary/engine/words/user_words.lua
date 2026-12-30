--- common/dictionary/engine/words/user_words.lua

--- ==============================================================================
--- MODULE: Words In Context, What The User's Typing Teaches (Shared)
--- DESCRIPTION:
--- Words and pairs of words the user types, on this device only
--- (UserWords.java). The caller decides where the text of save() is kept, and
--- calls learn() only in a field that allows it: never a password, never a
--- private window. A full memory forgets the least used entry first.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Context = require("dictionary.engine.words.context")
local TableUtil = require("core.text.engine.table_util")

local M = {}
local UserWords = {}
UserWords.__index = UserWords

local SEPARATOR = " "
--- Marks, at the end of a saved line, a word whose correction was taken back.
local KEPT = "kept"
local DOUBLING_GAIN = 2
local MAX_DOUBLINGS = 5

local less = Text.less

--- The least used first, then the oldest; the words themselves settle the rest, so that no two are equal.
local function least_used(a, b)
	if a.times ~= b.times then return a.times < b.times end
	if a.last ~= b.last then return a.last < b.last end
	if (a.before == nil) ~= (b.before == nil) then return a.before == nil end
	if a.before ~= nil and a.before ~= b.before then return less(a.before, b.before) end
	return less(a.word, b.word)
end

--- @param letters table Letters.
--- @param rules table Rules.
--- @return table
function M.new(letters, rules)
	local self = setmetatable({ letters = letters }, UserWords)
	self.min_times = rules:number("learning.min_times")
	self.max_entries = rules:number("learning.max_entries")
	self.max_length = rules:number("learning.max_word_length")
	self:clear()
	self.clock = 0
	return self
end

--- How many times a word must be typed before it is offered; the user's choice.
function UserWords:set_min_times(times)
	if times < 1 then error("a word is typed at least once", 2) end
	self.min_times = times
end

function UserWords:is_word(lower)
	return lower ~= nil and lower ~= "" and Text.length(lower) <= self.max_length
end

local function use(self, entry, least)
	self.clock = self.clock + 1
	entry.times = math.max(entry.times + 1, least)
	entry.last = self.clock
end

local function word_use(self, word)
	local entry = self.words[word]
	if not entry then
		entry = { word = word, times = 0, last = 0, kept = false }
		self.words[word] = entry
		self.word_count = self.word_count + 1
		self.folds[word] = self.letters:fold(word)
	end
	return entry
end

local function pair_use(self, before, word)
	local after = self.pairs[before]
	if not after then
		after = {}
		self.pairs[before] = after
	end
	local entry = after[word]
	if not entry then
		entry = { before = before, word = word, times = 0, last = 0, kept = false }
		after[word] = entry
		self.pair_count = self.pair_count + 1
	end
	return entry
end

local function drop_word(self, word)
	if not self.words[word] then return end
	self.words[word] = nil
	self.folds[word] = nil
	self.word_count = self.word_count - 1
end

local function drop_pair(self, before, word)
	local after = self.pairs[before]
	if not after or not after[word] then return end
	after[word] = nil
	self.pair_count = self.pair_count - 1
	if next(after) == nil then self.pairs[before] = nil end
end

local function forget_least_used(self)
	while self.word_count + self.pair_count > self.max_entries do
		local least = nil
		for _, entry in pairs(self.words) do
			if not least or least_used(entry, least) then least = entry end
		end
		for _, after in pairs(self.pairs) do
			for _, entry in pairs(after) do
				if not least or least_used(entry, least) then least = entry end
			end
		end
		if least.before == nil then drop_word(self, least.word) else drop_pair(self, least.before, least.word) end
	end
end

--- Remembers a finished word and the one before it.
--- @param context table Context.
--- @param word string
function UserWords:learn(context, word)
	local lower = self.letters:to_lower(word)
	if not self:is_word(lower) then return end
	use(self, word_use(self, lower), 0)
	local real = context.second ~= Context.START and context.second ~= Context.BREAK
	if real and self:is_word(context.second) then use(self, pair_use(self, context.second, lower), 0) end
	forget_least_used(self)
end

--- The user took back the correction of a word: it is a word from now on.
function UserWords:keep(word)
	local lower = self.letters:to_lower(word)
	if not self:is_word(lower) then return end
	local entry = word_use(self, lower)
	use(self, entry, self.min_times)
	entry.kept = true
end

--- Whether the user took back the correction of this very spelling.
function UserWords:is_kept(lower)
	local entry = self.words[lower]
	return entry ~= nil and entry.kept
end

--- Forgets a word and every pair it is in.
function UserWords:forget(word)
	local lower = self.letters:to_lower(word)
	if not lower then return end
	drop_word(self, lower)
	local followed = self.pairs[lower]
	if followed then
		for _ in pairs(followed) do self.pair_count = self.pair_count - 1 end
		self.pairs[lower] = nil
	end
	for before, after in pairs(self.pairs) do
		if after[lower] then
			after[lower] = nil
			self.pair_count = self.pair_count - 1
		end
		if next(after) == nil then self.pairs[before] = nil end
	end
end

--- Forgets everything.
function UserWords:clear()
	self.words, self.folds, self.pairs = {}, {}, {}
	self.word_count, self.pair_count = 0, 0
end

--- Every word remembered, for the user to read, in alphabetical order.
function UserWords:list()
	return TableUtil.sorted_keys(self.words, less)
end

--- What frequent use adds to a gain, once a word was typed often enough.
--- @param times integer
--- @param min_times integer
--- @return integer
function M.extra_for(times, min_times)
	local doublings = 0
	local n = math.floor(times / min_times)
	while n > 1 and doublings < MAX_DOUBLINGS do
		doublings = doublings + 1
		n = math.floor(n / 2)
	end
	return doublings * DOUBLING_GAIN
end

--- What frequent use adds to a gain, or -1 when it is not learned yet.
function UserWords:extra(entry)
	if entry == nil or entry.times < self.min_times then return -1 end
	return M.extra_for(entry.times, self.min_times)
end

--- Whether a word was typed often enough to be one.
function UserWords:knows(lower)
	return self:extra(self.words[lower]) >= 0
end

--- What frequent use of a word adds, or -1 when it is not learned yet.
function UserWords:extra_of(lower)
	return self:extra(self.words[lower])
end

--- The learned words that start with a folded prefix, each with what its use adds.
function UserWords:starting_with(prefix)
	local out = {}
	if prefix == "" then return out end
	for word, fold in pairs(self.folds) do
		-- The key of Java's tree is the fold, a space and the word: a word whose fold is the prefix comes in too.
		if fold:sub(1, #prefix) == prefix then
			local extra = self:extra(self.words[word])
			if extra >= 0 then out[word] = extra end
		end
	end
	return out
end

--- The learned words that follow a word, the most used first.
--- @return table words in lower case
function UserWords:followers(before)
	local extras = self:after(before)
	return TableUtil.sorted_keys(extras, function(a, b)
		if extras[a] ~= extras[b] then return extras[a] > extras[b] end
		return a < b
	end)
end

--- The learned words that follow a word, each with what its use adds.
function UserWords:after(before)
	local out = {}
	local after = self.pairs[before]
	if not after then return out end
	for word, entry in pairs(after) do
		local extra = self:extra(entry)
		if extra >= 0 then out[word] = extra end
	end
	return out
end

local function write(out, entry, key)
	out[#out + 1] = entry.times .. "\t" .. entry.last .. "\t" .. key .. (entry.kept and ("\t" .. KEPT) or "") .. "\n"
end

--- The memory as text, one word or pair per line: times, last use, words, and whether its correction was taken back.
--- @return string
function UserWords:save()
	local out = {}
	for _, word in ipairs(self:list()) do write(out, self.words[word], word) end
	for _, before in ipairs(TableUtil.sorted_keys(self.pairs, less)) do
		local after = self.pairs[before]
		for _, word in ipairs(TableUtil.sorted_keys(after, less)) do write(out, after[word], before .. SEPARATOR .. word) end
	end
	return table.concat(out)
end

--- Replaces the memory by a saved text.
--- @param saved string
function UserWords:load(saved)
	self:clear()
	self.clock = 0
	for line in (saved .. "\n"):gmatch("([^\n]*)\n") do
		if line ~= "" then
			local fields = {}
			for field in (line .. "\t"):gmatch("([^\t]*)\t") do fields[#fields + 1] = field end
			while #fields > 0 and fields[#fields] == "" do fields[#fields] = nil end
			local kept = #fields == 4 and fields[4] == KEPT
			if #fields ~= 3 and not kept then error("learned words: malformed line", 2) end
			local space = fields[3]:find(SEPARATOR, 1, true)
			local entry = space and pair_use(self, fields[3]:sub(1, space - 1), fields[3]:sub(space + 1))
				or word_use(self, fields[3])
			entry.times = math.floor(tonumber(fields[1]))
			entry.last = math.floor(tonumber(fields[2]))
			entry.kept = kept
			self.clock = math.max(self.clock, entry.last)
		end
	end
	-- Here, while the caller waits for nothing: the first word typed would forget them one by one.
	forget_least_used(self)
end

return M

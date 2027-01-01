--- common/hotstrings/engine/matcher/answers/quick_answers/lexicon.lua

--- ==============================================================================
--- MODULE: Quick Answer Lexicon (shared)
--- DESCRIPTION:
--- Every way a question can be read as numbers, names and words that say nothing
--- (quick_answers.lua): what its parts are, in the order they are typed.
---
--- FEATURES & RATIONALE:
--- 1. No sentence is written down: a question is read when every one of its words
---    is known, and its meaning comes from its parts. One unknown word, and it is
---    ordinary text.
--- 2. « in » is an inch and a link, « m » a meter and a minute: every reading is
---    given, with what it costs, and the caller keeps those that mean something.
--- 3. One slip in one word of five letters or more is repaired, when no word of the
---    data is spelled that way.
--- ==============================================================================

local M = {}

local SumText = require("hotstrings.engine.matcher.answers.typed_sum.text")
local Text = require("hotstrings.engine.matcher.answers.quick_answers.text")

-- What an item of a reading is.
M.KIND = { NUMBER = "number", LINK = "link", ONE = "one", TIMES = "times", CODE = "code" }
local FILLER = "filler"

-- What a reading costs: a word before what is asked for that is read as saying nothing,
-- « $25 in yen »; a sign whose capitals are not those typed.
local COST = { UNUSED = 0.5, CASE = 1 }

-- A word shorter than this is too close to others to be repaired.
local REPAIRED_FROM = 5

-- How many bytes one letter takes at most.
local LONGEST_SIGN = 4

-- How many ways to cut a question are tried: far more than one a person types has.
local TRIED = 4000





-- =======================
-- =======================
-- ======= 1/ Data =======
-- =======================
-- =======================

local Lexicon = {}
Lexicon.__index = Lexicon

--- @param fold table text_fold.json's map.
function M.new(fold)
	return setmetatable({ fold = fold, by_first = {}, words = {}, finders = {} }, Lexicon)
end

--- The folded spelling of a name, its words parted by a space.
function Lexicon:key(name)
	local words = {}
	for index, token in ipairs(Text.tokens(self.fold, SumText.chars_of(name), ",") or {}) do words[index] = token.fold end
	return table.concat(words, " ")
end

--- Adds one name.
--- @param name string As people write it.
--- @param entry table { kind, id, rank }: rank says which of two ids goes first.
--- @param is_sign boolean|nil Whether its capitals say something: « Mb » is no « MB ».
function Lexicon:add(name, entry, is_sign)
	local tokens = Text.tokens(self.fold, SumText.chars_of(name), ",")
	if tokens == nil or #tokens == 0 then error("quick_answers: « " .. tostring(name) .. " » is no name", 2) end
	local phrase = { entry = entry, words = {}, typed = is_sign and {} or nil }
	for index, token in ipairs(tokens) do
		phrase.words[index] = token.fold
		if is_sign then phrase.typed[index] = token.typed end
		self.words[token.fold] = true
	end
	local first = phrase.words[1]
	self.by_first[first] = self.by_first[first] or {}
	table.insert(self.by_first[first], phrase)
end

--- Adds one name of a language, alone and after each word the language glues to it,
--- « למייל ».
--- @param glued table|nil Those words; the other parameters as Lexicon:add.
function Lexicon:add_name(name, entry, is_sign, glued)
	self:add(name, entry, is_sign)
	for _, word in ipairs(glued or {}) do self:add(word .. name, entry, is_sign) end
end

--- Adds a list of names too long to be put in one by one.
--- @param finder table { find(tokens, at, found(length, entry)), has_word(word) -> boolean,
---   each_word(with(word)) }.
function Lexicon:add_finder(finder)
	self.finders[#self.finders + 1] = finder
end

--- Whether a name holds this word.
function Lexicon:knows(word)
	if self.words[word] then return true end
	for _, finder in ipairs(self.finders) do
		if finder.has_word(word) then return true end
	end
	return false
end

--- Adds words that change nothing.
--- @param is_link table|nil Those that are links too, by word.
function Lexicon:add_fillers(words, is_link)
	for _, word in ipairs(words) do
		self:add(word, { kind = FILLER, rank = 0, cost = is_link and is_link[word] and COST.UNUSED or nil })
	end
end

--- Adds the words of one language that change nothing or show what is asked for.
--- @param words table { links, fillers, ones, times } of words.json.
function Lexicon:add_words(words)
	local is_link = {}
	for _, word in ipairs(words.links) do
		is_link[word] = true
		self:add(word, { kind = M.KIND.LINK, rank = 0 })
	end
	self:add_fillers(words.fillers, is_link)
	for _, word in ipairs(words.ones) do self:add(word, { kind = M.KIND.ONE, rank = 0 }) end
	for word, times in pairs(words.times) do self:add(word, { kind = M.KIND.TIMES, rank = 0, value = times }) end
end





-- ===========================
-- ===========================
-- ======= 2/ Readings =======
-- ===========================
-- ===========================

--- What the phrase costs at `at`, nil when it does not stand there.
local function phrase_cost(phrase, tokens, at)
	local cost = phrase.entry.cost or 0
	for index, word in ipairs(phrase.words) do
		local token = tokens[at + index - 1]
		if token == nil or token.fold ~= word then return nil end
		if phrase.typed and phrase.typed[index] ~= token.typed then cost = math.max(cost, COST.CASE) end
	end
	return cost
end

--- Every place that words which say nothing lead to from `at`, with what they cost at least:
--- « il est » said in one name or in two words is one way.
--- @return table costs By index, `at` included.
function Lexicon:past_fillers(tokens, at)
	local costs = { [at] = 0 }
	for index = at, #tokens do
		for _, phrase in ipairs(costs[index] and self.by_first[tokens[index].fold] or {}) do
			local more = phrase.entry.kind == FILLER and phrase_cost(phrase, tokens, index)
			local after = index + #phrase.words
			if more then costs[after] = math.min(costs[after] or math.huge, costs[index] + more) end
		end
	end
	return costs
end

--- Calls `found(items, cost)` for every way to read the tokens whole.
--- @param tokens table Of quick_answers/text.lua.
--- @param found function items: array of { kind, id, value, date }, the date of text.lua.
function Lexicon:read(tokens, found)
	local items, tried, silent = {}, 0, {}
	local walk

	local function step(at, length, cost, item)
		items[#items + 1] = item
		walk(at + length, cost)
		items[#items] = nil
	end

	local function each_item(at, cost)
		local token = tokens[at]
		for _, phrase in ipairs(self.by_first[token.fold] or {}) do
			local more = phrase.entry.kind ~= FILLER and phrase_cost(phrase, tokens, at)
			if more then step(at, #phrase.words, cost + more, phrase.entry) end
		end
		for _, finder in ipairs(self.finders) do
			finder.find(tokens, at, function(length, entry) step(at, length, cost, entry) end)
		end
		if token.code then step(at, 1, cost, { kind = M.KIND.CODE, code = token.code }) end
		if token.number then step(at, 1, cost, { kind = M.KIND.NUMBER, value = token.number, tight = token.tight, typed = token.typed, date = token.date }) end
		local after = tokens[at + 1]
		if token.minus and after then
			step(at, 2, cost, { kind = M.KIND.NUMBER, value = -after.number, tight = token.tight })
		end
	end

	walk = function(from, cost)
		tried = tried + 1
		if tried > TRIED then return end
		silent[from] = silent[from] or self:past_fillers(tokens, from)
		for at = from, #tokens do
			if silent[from][at] then each_item(at, cost + silent[from][at]) end
		end
		local last = silent[from][#tokens + 1]
		if last then found(items, cost + last) end
	end

	walk(1, 0)
end





-- ========================
-- ========================
-- ======= 3/ Slips =======
-- ========================
-- ========================

--- Whether two words differ by one letter added, left out, changed or swapped.
local function is_one_slip(a, b)
	local first = 1
	while a[first] and a[first] == b[first] do first = first + 1 end
	local last_a, last_b = #a, #b
	while last_a >= first and last_b >= first and a[last_a] == b[last_b] do last_a, last_b = last_a - 1, last_b - 1 end
	local left_a, left_b = last_a - first + 1, last_b - first + 1
	if left_a <= 1 and left_b <= 1 then return left_a + left_b > 0 end
	return left_a == 2 and left_b == 2 and a[first] == b[last_b] and a[last_a] == b[first]
end

--- Calls `with(tokens)` for each repair of the one word no name holds.
--- @return boolean tried Whether there was exactly one such word, long enough.
function Lexicon:repairs(tokens, with)
	local unknown = nil
	for index, token in ipairs(tokens) do
		if not token.number and not token.minus and not token.code and not self:knows(token.fold) then
			if unknown then return false end
			unknown = index
		end
	end
	if unknown == nil then return false end
	local typed = SumText.chars_of(tokens[unknown].fold)
	if #typed < REPAIRED_FROM then return false end
	local token = tokens[unknown]
	local tried = {}
	local function try(word)
		-- Bytes first: a long list is not cut into letters for nothing.
		if tried[word] or #word < REPAIRED_FROM or math.abs(#word - #token.fold) > LONGEST_SIGN then return end
		tried[word] = true
		local letters = SumText.chars_of(word)
		if #letters >= REPAIRED_FROM and math.abs(#letters - #typed) <= 1 and is_one_slip(typed, letters) then
			tokens[unknown] = { fold = word, typed = word, tight = token.tight }
			with(tokens)
		end
	end
	for word in pairs(self.words) do try(word) end
	for _, finder in ipairs(self.finders) do finder.each_word(try) end
	tokens[unknown] = token
	return true
end

M.COST = COST

-- What the other ports read in words.json; a test holds the two together.
M.RULE = { repaired_from = REPAIRED_FROM, tried = TRIED, unused_cost = COST.UNUSED, case_cost = COST.CASE }

return M

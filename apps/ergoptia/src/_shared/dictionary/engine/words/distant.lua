--- _shared/dictionary/engine/words/distant.lua

--- ==============================================================================
--- MODULE: Words In Context, Words Two Mistakes Away (Shared)
--- DESCRIPTION:
--- The words two mistakes away from the typed letters, or one mistake and their
--- accents (Distant.java). Trying every pair of mistakes would make a hundred
--- thousand spellings: the sorted words are walked instead, those that start
--- the same together, and a start already too far takes all its words away
--- with it. Java and Swift, compiled, walk every start that may still do. Here
--- a start that holds every mistake allowed is not walked: only the letters
--- typed after it can end it, so that word is looked up, once its letters are
--- known to stand in a row somewhere (data/triples.lua). Same answers.
--- ==============================================================================

local Folds = require("dictionary.engine.words.data.folds")
local Triples = require("dictionary.engine.words.data.triples")
local U = require("dictionary.engine.words.util")

local M = {}

--- Added to the cost of each mistake: fewer mistakes win over cheaper ones, and the sum tells how many there are.
local ONE = 1024
local FAR = 1048576
local A = 97
local LETTERS = 26
local STARTS = Folds.STARTS
local NO_LETTER, SIDE, BEFORE_A = Triples.NO_LETTER, Triples.SIDE, Triples.BEFORE_A
local MARKS, WHOLE = Triples.MARKS, Triples.WHOLE
--- What an ending of open_start() holds, one after the other: the typed letters that end the word, their mark, the
--- numbers of the first two of them, what the mistakes before cost, and the place of the letter mistyped, 0 for one left
--- out.
local ENDING = 6

local byte, char, sub = string.byte, string.char, string.sub

--- The tables of the last search, for the next one: the garbage of a question is what paces the collector, whose steps
--- fall on the keys typed. No search starts inside another one.
local _rows, _slips, _endings, _right = {}, {}, {}, {}

local function min(a, b) return a < b and a or b end
local function max(a, b) return a > b and a or b end





-- =====================================
-- =====================================
-- ======= 1/ What mistakes cost =======
-- =====================================
-- =====================================

--- What a letter too many costs.
local function extra_of(self, i)
	local typed = self.typed
	local before, after = typed[i - 1], typed[i + 1]
	local c = typed[i]
	if c == before or c == after then return self.doubled end
	local near = self.near
	local cs = char(c)
	local bs = before and char(before) or ""
	local as = after and char(after) or ""
	if not near:touching(cs, bs) and not near:touching(cs, as) then return self.added end
	return min(self.added, ONE + min(self.brushed(cs, bs, i - 1), self.brushed(cs, as, i - 1)))
end

--- What each letter typed costs to be too many, and for each letter meant, by its byte, what each one typed for it costs.
local function costs_of(self, cost_of)
	local typed, n, near = self.typed, self.n, self.near
	local extra, slips = {}, _slips
	for i = 1, n do extra[i] = extra_of(self, i) end
	for meant = A, A + LETTERS - 1 do
		local line = slips[meant]
		if not line then
			line = {}
			slips[meant] = line
		end
		local ms = char(meant)
		for i = 1, n do
			local hit = typed[i]
			local cost = FAR
			if hit == meant then
				cost = 0
			else
				local hs = char(hit)
				if near:touching(hs, ms) then cost = ONE + cost_of(hs, ms, i - 1) end
			end
			line[i] = cost
		end
	end
	return extra, slips
end

--- One row for each letter of the word compared: what it costs to have typed the first letters for its first ones.
local function rows_of(extra, n, longest)
	local rows = _rows
	for j = #rows + 1, longest + 1 do rows[j] = {} end
	local first = rows[1]
	first[1] = 0
	for i = 1, n do first[i + 1] = first[i] + extra[i] end
	return rows
end

--- The cost of two letters swapped, the last of them now: « lycne » for « lycéen » too, where the letter written
--- once is the one swapped.
local function swap_cost(self, i, j, reach, best)
	local typed, rows, word = self.typed, self.rows, self.word
	local meant, previous = word[j + 1], word[j]
	if i == 0 or j == 0 or typed[i] ~= meant or previous == meant then return best end
	best = min(best, rows[j][i] + self.swapped)
	if j > 1 and previous == word[j - 1] and i < reach then best = min(best, rows[j - 1][i] + self.doubled + self.swapped) end
	return best
end

--- Fills the row after one more letter of the word.
--- @return integer least The least any longer word can cost: two letters swapped reach over a row.
--- @return integer spent What the mistakes made so far cost at least.
local function row_of(self, j)
	local typed, n, extra, word, mistakes = self.typed, self.n, self.extra, self.word, self.mistakes
	local meant = word[j + 1]
	local slip = self.slips[meant]
	local previous = word[j]
	local last, row = self.rows[j + 1], self.rows[j + 2]
	local swapped = self.swapped
	local left = self.missing
	if meant == previous then left = self.doubled end
	-- No more letters may be missing or added than there are mistakes: the rest of the row is too far.
	local from, to = j - mistakes, j + 1 + mistakes
	if from < 0 then from = 0 end
	if to > n then to = n end
	local first = FAR
	if from == 0 then first = last[1] + left end
	row[from + 1] = first
	local spent = first
	local least = last[from + 1] + swapped
	local reach = j + mistakes
	for i = from, to - 1 do
		-- The last row stops one letter before this one: what lies past it is too far.
		local above = FAR
		if i < reach then above = last[i + 2] end
		local best = above + left
		local other = row[i + 1] + extra[i + 1]
		if other < best then best = other end
		other = last[i + 1] + slip[i + 1]
		if other < best then best = other end
		if typed[i + 1] == previous then best = swap_cost(self, i, j, reach, best) end
		row[i + 2] = best
		if best < spent then spent = best end
		other = above + swapped
		if other < least then least = other end
	end
	return min(least, spent), spent
end





-- =====================================
-- =====================================
-- ======= 2/ Ends known at once =======
-- =====================================
-- =====================================

--- Keeps the words with one folded spelling: the letters compared, then an ending.
--- @param at integer The position of a fold that starts with the letters compared.
--- @param length integer How many of them there are.
--- @param ending string
local function keep_fold(self, at, length, ending, cost)
	self.vocabulary:each_folded(sub(self.folds[at + 1], 1, length) .. ending, self.keep, cost)
end

--- The same once the marks say that this spelling may be a word.
--- @param mark integer The mark of the ending.
local function look(self, at, length, ending, mark, cost)
	if byte(self.ends, (mark * self.powers[length] + self.starts[length]) % MARKS + 1) == WHOLE then
		keep_fold(self, at, length, ending, cost)
	end
end

--- Whether some word may have these two letters after the ones compared.
--- @param j integer How many letters are compared.
--- @param after integer The number of the next letter.
--- @param second integer The number of the one after it.
local function may_follow(self, j, after, second)
	local word, in_a_row = self.word, self.in_a_row
	local before = j > 1 and word[j - 1] - BEFORE_A or NO_LETTER
	local last = j > 0 and word[j] - BEFORE_A or NO_LETTER
	return in_a_row[(before * SIDE + last) * SIDE + after]
		and (after == NO_LETTER or in_a_row[(last * SIDE + after) * SIDE + second])
end

--- Keeps the words that start as the one compared, whose start holds every mistake allowed: the end can only be the
--- letters typed after it, or two swapped letters whose second one comes next, then those after them.
--- @param at integer The position of a fold that starts with the letters compared so far.
--- @param j integer How many of them there are.
local function keep_ends(self, at, j)
	local typed, n, numbers, tails, word, most = self.typed, self.n, self.numbers, self.tails, self.word, self.most
	local row = self.rows[j + 1]
	local reach = j + self.mistakes
	local previous = word[j]
	for i = max(0, j - self.mistakes), min(n, reach) do
		local cost, tail = row[i + 1], tails[i]
		if cost <= most and tail and may_follow(self, j, numbers[i + 1], numbers[i + 2]) then
			look(self, at, j, tail, self.marks[i], cost)
		end
		if i > 0 and i < n and typed[i + 1] == previous and tails[i + 1] then
			word[j + 1] = typed[i]
			cost = swap_cost(self, i, j, reach, FAR)
			if cost <= most then
				look(self, at, j, char(typed[i]) .. tails[i + 1], Triples.mark_before(self.marks[i + 1], typed[i]), cost)
			end
		end
	end
end

--- Keeps how a word may end after its last mistake, for spend_last().
--- @param i integer How many letters are typed before that ending.
--- @param made integer What the mistakes before cost.
--- @param mistyped integer The place of the letter the last mistake types, or 0.
local function add_ending(self, endings, i, made, mistyped)
	local tail = self.tails[i]
	if not tail then return end
	local count = endings.count
	endings.count = count + ENDING
	endings[count + 1], endings[count + 2] = tail, self.marks[i]
	endings[count + 3], endings[count + 4] = self.numbers[i + 1], self.numbers[i + 2]
	endings[count + 5], endings[count + 6] = made, mistyped
end

--- Gets ready for the next letters of a start that leaves one mistake to make: how a word may end after each letter
--- that is this last mistake, left out or mistyped, and which letters may be right there instead. The words that end as
--- typed from where no mistake is left, or with the next two letters swapped, are kept at once.
--- @param at integer The position of a fold that starts with the letters compared.
--- @param j integer How many letters are compared.
local function open_start(self, at, j)
	local typed, n, tails, numbers, most = self.typed, self.n, self.tails, self.numbers, self.most
	local row, last = self.rows[j + 1], self.word[j]
	local endings, right = _endings[j], _right[j]
	if not endings then
		endings, right = {}, {}
		_endings[j], _right[j] = endings, right
	end
	self.opened = self.opened + 1
	local opened = self.opened
	endings.count = 0
	self.endings[j], self.right[j], self.start[j] = endings, right, opened
	if last then right[last] = opened end
	for i = max(0, j - self.mistakes), min(n, j + self.mistakes) do
		local made = row[i + 1]
		if made + ONE <= most then
			add_ending(self, endings, i, made, 0)
			if i < n then
				add_ending(self, endings, i + 1, made, i + 1)
				right[typed[i + 1]] = opened
			end
			if i + 1 < n and typed[i + 1] ~= typed[i + 2] and tails[i + 2] then
				local mark = Triples.mark_before(Triples.mark_before(self.marks[i + 2], typed[i + 1]), typed[i + 2])
				look(self, at, j, char(typed[i + 2], typed[i + 1]) .. tails[i + 2], mark, made + self.swapped)
			end
		elseif made <= most and tails[i] and may_follow(self, j, numbers[i + 1], numbers[i + 2]) then
			look(self, at, j, tails[i], self.marks[i], made)
		end
		-- Two letters swapped, the last one compared being the second typed.
		if i > 0 and i < n and typed[i + 1] == last then right[typed[i]] = opened end
	end
end

--- Keeps the words whose next letter is the last mistake allowed.
--- @param endings table What open_start() keeps.
--- @param letter integer That letter, which was not typed right there.
--- @param at integer The position of a fold that starts with the letters compared and this one.
--- @param j integer How many letters are compared.
local function spend_last(self, endings, letter, at, j)
	local in_a_row, most = self.in_a_row, self.most
	local ends, power = self.ends, self.powers[j + 1]
	local start = self.starts[j] + letter * self.powers[j]
	local own = letter - BEFORE_A
	local last = self.word[j]
	local ahead, around = ((j > 0 and last - BEFORE_A or NO_LETTER) * SIDE + own) * SIDE, own * SIDE
	for k = 1, endings.count, ENDING do
		local after = endings[k + 2]
		-- The words that exist, as look() knows them: most of these letters make none.
		if in_a_row[ahead + after] and (after == NO_LETTER or in_a_row[(around + after) * SIDE + endings[k + 3]])
			and byte(ends, (endings[k + 1] * power + start) % MARKS + 1) == WHOLE then
			local mistyped = endings[k + 5]
			local cost = self.missing
			if mistyped > 0 then cost = self.slips[letter][mistyped] elseif j > 0 and letter == last then cost = self.doubled end
			cost = cost + endings[k + 4]
			if cost <= most then keep_fold(self, at, j + 1, endings[k], cost) end
		end
	end
end




-- ===================================
-- ===================================
-- ======= 3/ The walk ===============
-- ===================================
-- ===================================

--- Compares one more letter of the words that start so, and answers whether they are to be walked.
--- @param j integer How many letters are compared already.
--- @param letter integer
--- @param at integer The position of a fold that starts with them and this letter.
--- @return boolean
local function goes_on(self, j, letter, at)
	if j == self.longest then return false end
	local endings = self.endings[j]
	if endings and self.right[j][letter] ~= self.start[j] then
		if endings.count > 0 then spend_last(self, endings, letter, at, j) end
		return false
	end
	self.word[j + 1] = letter
	self.starts[j + 1] = (self.starts[j] + letter * self.powers[j]) % MARKS
	local least, spent = row_of(self, j)
	if least > self.most then return false end
	local all = self.mistakes * ONE
	if spent >= all then
		keep_ends(self, at, j + 1)
		return false
	end
	self.endings[j + 1] = nil
	if spent >= all - ONE then open_start(self, at, j + 1) end
	return true
end

--- Keeps the words at the positions from..to - 1, whose folds are the letters compared.
local function keep_whole(self, from, to, length)
	local cost = self.rows[length + 1][self.n + 1]
	if length < self.n - self.mistakes or cost > self.most then return end
	for at = from, to - 1 do self.keep(self.by_fold[at + 1], cost) end
end

--- Walks the words at the positions from..to - 1, which start with the same STARTS letters, compared already.
local function walk(self, from, to)
	local folds, shares = self.folds, self.vocabulary.shared
	local shared = STARTS
	local at = from
	while at < to do
		local fold = folds[at + 1]
		local length = #fold
		local depth = shared
		local is_near = true
		while is_near and depth < length do
			is_near = goes_on(self, depth, byte(fold, depth + 1), at)
			depth = depth + 1
		end
		if is_near then
			keep_whole(self, at, at + 1, length)
			at = at + 1
		else
			at = self.vocabulary:group_end(at, depth)
		end
		-- What the fold there shares with the word compared: with the one before it, as far as the word reaches.
		if at < to then shared = min(depth, byte(shares, at)) end
	end
end

--- Keeps the words of a vocabulary at most this many mistakes away, with what the mistakes cost together.
--- @param near table Keys.
--- @param slip table { cost = function(typed, meant, index), brushed = function(typed, aimed, index) }, from 0.
--- @param costs table { doubled, swapped, missing, added }
--- @param vocabulary table
--- @param plain string The folded typed letters, a to z.
--- @param mistakes integer
--- @param keep function keep(place, cost)
function M.find(near, slip, costs, vocabulary, plain, mistakes, keep)
	-- What the mistakes cost, their number counted: one mistake that costs more wins over two that cost less.
	local found = {}
	local typed = { byte(plain, 1, -1) }
	local n = #typed
	local numbers = { [n + 1] = NO_LETTER, [n + 2] = NO_LETTER }
	for i = 1, n do numbers[i] = typed[i] - BEFORE_A end
	local self = {
		near = near, brushed = slip.brushed, doubled = ONE + costs.doubled, swapped = ONE + costs.swapped,
		missing = ONE + costs.missing, added = ONE + costs.added,
		typed = typed, n = n, numbers = numbers, mistakes = mistakes, most = (mistakes + 1) * ONE - 1, longest = n + mistakes,
		vocabulary = vocabulary, folds = vocabulary.folds, by_fold = vocabulary.by_fold, in_a_row = vocabulary.in_a_row,
		ends = vocabulary.ends, keep = U.costs_keeper(found), word = {},
		-- The mark of the letters compared, by how many they are, as triples.lua finds a whole word.
		starts = { [0] = 0 }, powers = Triples.powers(n + mistakes),
		-- By how many letters of the word are compared, what open_start() keeps where one mistake is left: the endings, and
		-- the letters that may be right, each marked with the number of its start.
		endings = {}, right = {}, start = {}, opened = 0,
	}
	self.tails, self.marks = Triples.tails(self.ends, plain, numbers)
	self.extra, self.slips = costs_of(self, slip.cost)
	self.rows = rows_of(self.extra, n, self.longest)
	if mistakes == 1 then open_start(self, 0, 0) end
	local starts = vocabulary.starts
	local letters, depths, firsts, nexts = starts.letters, starts.depths, starts.firsts, starts.nexts
	local branch, count = 1, #letters
	while branch <= count do
		local depth, first = depths[branch], firsts[branch]
		if not goes_on(self, depth - 1, letters[branch], first) then
			branch = nexts[branch]
		elseif depth == STARTS then
			branch = nexts[branch]
			walk(self, first, firsts[branch])
		else
			-- The words that are this start alone come before those that go on with it.
			branch = branch + 1
			keep_whole(self, first, firsts[branch], depth)
		end
	end
	for place, cost in pairs(found) do keep(place, cost % ONE) end
end

return M

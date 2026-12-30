--- _shared/dictionary/engine/words/distant.lua

--- ==============================================================================
--- MODULE: Words In Context, Words Two Mistakes Away (Shared)
--- DESCRIPTION:
--- The words two mistakes away from the typed letters, or one mistake and their
--- accents (Distant.java). Trying every pair of mistakes would make a hundred
--- thousand spellings: the sorted words are walked instead, those that start
--- the same together, and a start already too far takes all its words away
--- with it. Two rules leave most of the starts out, and no word:
--- 1. a start that has made all its mistakes goes on as it was typed: its words
---    are looked up;
--- 2. when all the mistakes come before the end of the word, that end is typed
---    right: the words with it are compared apart, and the walk only looks for
---    a mistake in the end itself.
--- ==============================================================================

local FoldIndex = require("dictionary.engine.words.data.fold_index")

local M = {}

--- Added to the cost of each mistake: fewer mistakes win over cheaper ones, and the sum tells how many there are.
local ONE = 1024
local FAR = 1048576
local A = string.byte("a")
local LETTERS = 26
local START = FoldIndex.START
local longer = FoldIndex.longer

local byte, char, sub = string.byte, string.char, string.sub
local floor = math.floor

local function min(a, b) return a < b and a or b end
local function max(a, b) return a > b and a or b end

--- What a letter too many costs.
local function extra_of(self, typed, n, i)
	local before = i > 1 and typed[i - 1] or 0
	local after = i < n and typed[i + 1] or 0
	local c = typed[i]
	if c == before or c == after then return self.doubled end
	local near = self.near
	local cs = char(c)
	local bs = before == 0 and "" or char(before)
	local as = after == 0 and "" or char(after)
	if not near:touching(cs, bs) and not near:touching(cs, as) then return self.added end
	return min(self.added, ONE + min(self.brushed(cs, bs, i - 1), self.brushed(cs, as, i - 1)))
end

--- The cost of two letters swapped, the last of them now: « lycne » for « lycéen » too, where the letter written
--- once is the one swapped.
local function swap_cost(self, typed, rows, word, i, j, reach, best)
	local meant, previous = word[j + 1], word[j]
	if i == 0 or j == 0 or typed[i] ~= meant or previous == meant then return best end
	best = min(best, rows[j][i] + self.swapped)
	if j > 1 and previous == word[j - 1] and i < reach then best = min(best, rows[j - 1][i] + self.doubled + self.swapped) end
	return best
end

--- Fills the row after one more letter of the word, and answers the least any longer word can cost. Two letters
--- swapped reach over a row: they count from their first letter, where the letter typed next is that one.
local function row_of(self, j)
	local typed, n, extra = self.typed, self.count, self.extra
	local word, mistakes, rows, swapped = self.word, self.mistakes, self.rows, self.swapped
	local meant = word[j + 1]
	local slips = self.slips[meant]
	local previous = word[j] or 0
	local last, row = rows[j + 1], rows[j + 2]
	local left = self.missing
	if meant == previous then left = self.doubled end
	-- No more letters may be missing or added than there are mistakes: the rest of the row is too far.
	local from, to = j - mistakes, j + 1 + mistakes
	if from < 0 then from = 0 end
	if to > n then to = n end
	local best = FAR
	if from == 0 then best = last[1] + left end
	row[from + 1] = best
	local least = best
	local reach = j + mistakes
	local diagonal = last[from + 1]
	for i = from + 1, to do
		-- The last row stops one letter before this one: what lies past it is too far.
		local above = last[i + 1]
		if i > reach then above = FAR end
		-- The letter typed too many, then the letter missing, then one for the other.
		best = best + extra[i]
		local other = above + left
		if other < best then best = other end
		other = diagonal + slips[i]
		if other < best then best = other end
		if typed[i] == previous then best = swap_cost(self, typed, rows, word, i - 1, j, reach, best) end
		row[i + 1] = best
		if best < least then least = best end
		if typed[i + 1] == meant then
			other = diagonal + swapped
			if other < least then least = other end
		end
		diagonal = above
	end
	return least
end

--- What each letter typed costs to be too many, and what each letter costs to have been typed as each of them.
local function costs_of(self, near, slip, typed, n)
	local extra, slips, beside = {}, {}, {}
	for i = 1, n do extra[i], beside[i] = extra_of(self, typed, n, i), {} end
	for meant = A, A + LETTERS - 1 do
		local ms = char(meant)
		local line = {}
		for i = 1, n do
			local hit = typed[i]
			local cost = FAR
			if hit == meant then
				cost = 0
			else
				local hs = char(hit)
				if near:touching(hs, ms) then cost = ONE + slip.cost(hs, ms, i - 1) end
			end
			line[i] = cost
			if cost < FAR then beside[i][#beside[i] + 1] = meant end
		end
		slips[meant] = line
	end
	return extra, slips, beside
end

--- One row for each letter of the word compared: what it costs to have typed the first letters for its first ones.
local function rows_of(extra, n, longest)
	local rows = {}
	for j = 0, longest do
		local r = {}
		for i = 0, n do r[i + 1] = 0 end
		rows[j + 1] = r
	end
	for i = 1, n do rows[1][i + 1] = rows[1][i] + extra[i] end
	return rows
end

--- Notes a word that is near, at its least cost.
local function note(self, position, cost)
	local known = self.costs[position]
	if known == nil then self.found[#self.found + 1] = position end
	if known == nil or cost < known then self.costs[position] = cost end
end

--- Notes the words made of a start, of one more letter when a swap asks for it, then of the letters typed from a
--- place (from 0) on.
local function look_up(self, depth, start, from, past, letter, i, cost)
	local typed, folds = self.typed, self.folds
	local head = from
	if depth < START then
		local known, next_typed = depth, i + 1
		if letter then
			start = longer(start, letter)
			known = known + 1
		end
		while known < START and next_typed <= self.count do
			start = longer(start, typed[next_typed])
			known, next_typed = known + 1, next_typed + 1
		end
		from, past = self.first_of_start[start], self.past_start[start]
		if not from then return end
	end
	local word = sub(folds[head + 1], 1, depth) .. (letter and char(letter) or "") .. sub(self.plain, i + 1)
	-- The words alike stand together, and before the longer ones that start with them.
	if #word > START then
		while from < past and folds[from + 1] ~= word do from = from + 1 end
	end
	while from < past and folds[from + 1] == word do
		note(self, from, cost)
		from = from + 1
	end
end

--- Notes the words of a start whose last letter is the first of a swap, all its mistakes made then: the letter typed
--- before it follows.
local function as_swapped(self, depth, start, from, past)
	local typed, rows, word = self.typed, self.rows, self.word
	local last, meant = rows[depth], word[depth]
	local is_doubled = meant == word[depth - 1]
	-- The last row stops one letter before this one.
	local to = depth + self.mistakes - 1
	for i = max(max(depth - 1 - self.mistakes, 0), self.settled - 1), min(to, self.count - 2) do
		local letter = typed[i + 1]
		if typed[i + 2] == meant and letter ~= meant then
			local cost = last[i + 1] + self.swapped
			if is_doubled and i < to then cost = min(cost, rows[depth - 1][i + 1] + self.doubled + self.swapped) end
			if cost <= self.most then look_up(self, depth, start, from, past, letter, i + 2, cost) end
		end
	end
end

--- Notes the words of a start whose mistakes are all made: from each place it may have reached, the letters typed
--- after it.
local function as_typed(self, depth, start, from, past)
	local row, most = self.rows[depth + 1], self.most
	for i = max(depth - self.mistakes, self.settled + 1), min(depth + self.mistakes, self.count) do
		if row[i + 1] <= most then look_up(self, depth, start, from, past, nil, i, row[i + 1]) end
	end
	as_swapped(self, depth, start, from, past)
end

--- Marks the letters that keep a start near from a place it reached before the end that is compared apart: the one
--- typed next, then those whose mistake leads past that place.
local function mark_from(self, close, i)
	local typed, settled, mark = self.typed, self.settled, self.mark
	close[typed[i + 1]] = mark
	if i + 2 > settled and typed[i + 2] then close[typed[i + 2]] = mark end
	if i == settled then
		local beside = self.beside[i + 1]
		for k = 1, #beside do close[beside[k]] = mark end
	end
end

--- The letters a start with one mistake left may go on with, when it has not reached the end that is compared apart.
--- Any other one is the last mistake, too soon.
--- @return table|nil The mark each letter has when it is one of them; nil when any letter may follow.
--- @return integer|nil That mark.
local function mark_close(self, depth)
	local typed, row, most, settled = self.typed, self.rows[depth + 1], self.most, self.settled
	local from, to = max(depth - self.mistakes, 0), min(depth + self.mistakes, self.count)
	for i = max(from, settled + 1), to do
		if row[i + 1] <= most then return nil, nil end
	end
	local close = self.close[depth]
	self.mark = self.mark + 1
	for i = from, min(to, settled) do
		if row[i + 1] <= most then mark_from(self, close, i) end
	end
	-- A swap whose first letter was the last one: its second one is typed before it.
	local previous = self.word[depth]
	for i = max(max(from, 1), settled), min(to, settled + 1) do
		if typed[i + 1] == previous then close[typed[i]] = self.mark end
	end
	return close, self.mark
end

--- Notes the words that end where a start does, when they are near.
--- @return integer The first position after them.
local function ended(self, depth, from, past)
	local folds, n = self.folds, self.count
	local cost = depth >= n - self.mistakes and self.rows[depth + 1][n + 1] or FAR
	while from < past and #folds[from + 1] == depth do
		if cost <= self.most then note(self, from, cost) end
		from = from + 1
	end
	return from
end

--- The number of a start one letter longer, and the position past its words.
local function next_start_of(self, depth, start, from, past, letter)
	if depth < START then
		local longer_start = longer(start, letter)
		return longer_start, self.past_start[longer_start]
	end
	local folds = self.folds
	local stop = from + 1
	while stop < past and byte(folds[stop + 1], depth + 1) == letter do stop = stop + 1 end
	return start, stop
end

--- Compares the words with one start, from a position to the one past them: those that end there, then each next
--- letter in turn.
--- @param least integer What row_of() answered for that start.
local function walk(self, depth, start, from, past, least)
	from = ended(self, depth, from, past)
	if depth == self.count + self.mistakes then return end
	local close, mark
	if least >= self.spent - ONE then close, mark = mark_close(self, depth) end
	while from < past do
		local letter = byte(self.folds[from + 1], depth + 1)
		local next_start, stop = next_start_of(self, depth, start, from, past, letter)
		if not close or close[letter] == mark then
			self.word[depth + 1] = letter
			local cost = row_of(self, depth)
			if cost < self.spent then
				walk(self, depth + 1, next_start, from, stop, cost)
			elseif cost <= self.most then
				as_typed(self, depth + 1, next_start, from, stop)
			end
		end
		from = stop
	end
end

--- Notes the near words that end as the typed one does: all their mistakes come before that end.
local function same_end(self, vocabulary)
	local folds, word, most, n = self.folds, self.word, self.most, self.count
	local ending = sub(self.plain, self.settled + 1)
	local position = vocabulary:first_ending(ending)
	while position do
		local fold = folds[position + 1]
		local length = #fold
		if length >= n - self.mistakes and length <= n + self.mistakes and sub(fold, -#ending) == ending then
			local depth, least = 0, 0
			while depth < length and least <= most do
				word[depth + 1] = byte(fold, depth + 1)
				least = row_of(self, depth)
				depth = depth + 1
			end
			local cost = self.rows[length + 1][n + 1]
			if least <= most and cost <= most then note(self, position, cost) end
		end
		position = vocabulary:next_ending(position)
	end
end

--- Keeps the words of a vocabulary at most this many mistakes away, with what the mistakes cost together.
--- @param near table Keys.
--- @param slip table { cost = function(typed, meant, index), brushed = function(typed, aimed, index) }, from 0.
--- @param costs table { doubled, swapped, missing, added }
--- @param vocabulary table
--- @param plain string The folded typed letters, a to z.
--- @param mistakes integer
--- @param keep function keep(place, cost), in the order of the folds.
function M.find(near, slip, costs, vocabulary, plain, mistakes, keep)
	local typed = { byte(plain, 1, -1) }
	local n = #typed
	local self = {
		near = near, brushed = slip.brushed, doubled = ONE + costs.doubled, swapped = ONE + costs.swapped,
		missing = ONE + costs.missing, added = ONE + costs.added,
		plain = plain, typed = typed, count = n, mistakes = mistakes, word = {},
		-- The most the cost may be, and the least of a start that has made all its mistakes.
		most = (mistakes + 1) * ONE - 1, spent = mistakes * ONE,
		folds = vocabulary.folds, first_of_start = vocabulary.first_of_start, past_start = vocabulary.past_start,
		found = {}, costs = {}, mark = 0,
	}
	self.extra, self.slips, self.beside = costs_of(self, near, slip, typed, n)
	self.rows = rows_of(self.extra, n, n + mistakes)
	-- The words that end as typed are compared apart: a start that has made all its mistakes before that end, this
	-- many letters in, leads to no other one. Half the word, or as much as endings are found by.
	local ending = max(START, floor(n / 2))
	self.settled = n >= START and n - ending or -1
	self.close = {}
	for depth = 0, n + mistakes do self.close[depth] = {} end
	walk(self, 0, 0, 0, vocabulary.count, 0)
	if n >= START then same_end(self, vocabulary) end
	table.sort(self.found)
	for _, position in ipairs(self.found) do keep(vocabulary.by_fold[position + 1], self.costs[position] % ONE) end
end

return M

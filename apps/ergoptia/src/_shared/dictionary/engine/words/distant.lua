--- _shared/dictionary/engine/words/distant.lua

--- ==============================================================================
--- MODULE: Words In Context, Words Two Mistakes Away (Shared)
--- DESCRIPTION:
--- The words two mistakes away from the typed letters, or one mistake and their
--- accents (Distant.java). Trying every pair of mistakes would make a hundred
--- thousand spellings: the sorted words are walked instead, those that start
--- the same together, and a start already too far takes all its words away
--- with it.
--- ==============================================================================

local M = {}

--- Added to the cost of each mistake: fewer mistakes win over cheaper ones, and the sum tells how many there are.
local ONE = 1024
local FAR = 1048576
local A = 97
local LETTERS = 26

local byte, char = string.byte, string.char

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

--- Fills the row after one more letter of the word, and answers the least any longer word can cost: two letters
--- swapped reach over a row.
local function row_of(self, typed, n, extra, slips, word, j, mistakes, rows)
	local meant = word[j + 1]
	local previous = word[j] or 0
	local last, row = rows[j + 1], rows[j + 2]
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
	local least = math.min(first, last[from + 1] + swapped)
	local column = meant - A + 1
	local reach = j + mistakes
	for i = from, to - 1 do
		-- The last row stops one letter before this one: what lies past it is too far.
		local above = last[i + 2]
		if i + 1 > reach then above = FAR end
		local best = above + left
		local other = row[i + 1] + extra[i + 1]
		if other < best then best = other end
		other = last[i + 1] + slips[i + 1][column]
		if other < best then best = other end
		if typed[i + 1] == previous then best = swap_cost(self, typed, rows, word, i, j, reach, best) end
		row[i + 2] = best
		if best < least then least = best end
		other = above + swapped
		if other < least then least = other end
	end
	return least
end

--- What each letter typed costs to be too many, and to have been typed for each other letter.
local function costs_of(self, near, slip, typed, n)
	local extra, slips = {}, {}
	for i = 1, n do
		extra[i] = extra_of(self, typed, n, i)
		local hit = typed[i]
		local hs = char(hit)
		local line = {}
		for letter = 0, LETTERS - 1 do
			local meant = A + letter
			local cost = FAR
			if hit == meant then cost = 0
			elseif near:touching(hs, char(meant)) then cost = ONE + slip.cost(hs, char(meant), i - 1) end
			line[letter + 1] = cost
		end
		slips[i] = line
	end
	return extra, slips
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

--- Keeps the words of a vocabulary at most this many mistakes away, with what the mistakes cost together.
--- @param near table Keys.
--- @param slip table { cost = function(typed, meant, index), brushed = function(typed, aimed, index) }, from 0.
--- @param costs table { doubled, swapped, missing, added }
--- @param vocabulary table
--- @param plain string The folded typed letters, a to z.
--- @param mistakes integer
--- @param keep function keep(place, cost)
function M.find(near, slip, costs, vocabulary, plain, mistakes, keep)
	local self = {
		near = near, brushed = slip.brushed, doubled = ONE + costs.doubled, swapped = ONE + costs.swapped,
		missing = ONE + costs.missing, added = ONE + costs.added,
	}
	local typed = { byte(plain, 1, -1) }
	local n = #typed
	local most = (mistakes + 1) * ONE - 1
	local longest = n + mistakes
	local extra, slips = costs_of(self, near, slip, typed, n)
	local rows = rows_of(extra, n, longest)
	local word = {}
	local count, folds, by_fold, lcp = vocabulary.count, vocabulary.folds, vocabulary.by_fold, vocabulary.shared
	local shared = 0
	local at = 0
	while at < count do
		local fold = folds[at + 1]
		local length = #fold
		local depth = shared
		local is_near = true
		while is_near and depth < length and depth < longest do
			word[depth + 1] = byte(fold, depth + 1)
			is_near = row_of(self, typed, n, extra, slips, word, depth, mistakes, rows) <= most
			depth = depth + 1
		end
		if is_near and length <= longest then
			local cost = rows[length + 1][n + 1]
			if cost <= most and length >= n - mistakes then keep(by_fold[at + 1], cost % ONE) end
			at = at + 1
		else
			at = vocabulary:group_end(at, depth)
		end
		-- What the fold there shares with the word compared: with the one before it, as far as the word reaches.
		shared = 0
		if at < count then shared = min(depth, byte(lcp, at)) end
	end
end

return M

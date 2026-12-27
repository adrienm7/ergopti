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

--- Fills the row after one more letter of the word, and answers the least any longer word can cost: two letters
--- swapped reach over a row.
local function row_of(self, typed, n, extra, slips, word, j, mistakes, rows)
	local meant = word[j + 1]
	local previous = j > 0 and word[j] or 0
	local is_twice = meant == previous
	local was_twice = j > 1 and previous == word[j - 1]
	local last = rows[j + 1]
	local row = rows[j + 2]
	local doubled, swapped = self.doubled, self.swapped
	local left = is_twice and doubled or self.missing
	-- No more letters may be missing or added than there are mistakes: the rest of the row is too far.
	local from = max(0, j - mistakes)
	local to = min(n, j + 1 + mistakes)
	row[from + 1] = from == 0 and last[1] + left or FAR
	local least = min(row[from + 1], last[from + 1] + swapped)
	local column = meant - A + 1
	for i = from, to - 1 do
		-- The last row stops one letter before this one.
		local above = i + 1 > j + mistakes and FAR or last[i + 2]
		local best = min(above + left, row[i + 1] + extra[i + 1])
		best = min(best, last[i + 1] + slips[i + 1][column])
		if i > 0 and j > 0 and typed[i + 1] == previous and typed[i] == meant and previous ~= meant then
			best = min(best, rows[j][i] + swapped)
			-- « lycne » for « lycéen »: the letter written once is the one swapped.
			if was_twice and i < j + mistakes then best = min(best, rows[j - 1][i] + doubled + swapped) end
		end
		row[i + 2] = best
		least = min(least, min(best, above + swapped))
	end
	return least
end

--- How many letters a word starts with that were just compared.
local function shared_of(fold, word, most)
	local length = min(most, #fold)
	local same = 0
	while same < length and byte(fold, same + 1) == word[same + 1] do same = same + 1 end
	return same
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
	local extra = {}
	-- For each letter typed, what it costs to have meant each other one.
	local slips = {}
	for i = 1, n do
		extra[i] = extra_of(self, typed, n, i)
		local hit = typed[i]
		local hs = char(hit)
		local line = {}
		for letter = 0, LETTERS - 1 do
			local meant = A + letter
			if hit == meant then line[letter + 1] = 0
			elseif near:touching(hs, char(meant)) then line[letter + 1] = ONE + slip.cost(hs, char(meant), i - 1)
			else line[letter + 1] = FAR end
		end
		slips[i] = line
	end
	-- One row for each letter of the word compared: what it costs to have typed the first letters for its first ones.
	local rows = {}
	for j = 0, longest do
		local r = {}
		for i = 0, n do r[i + 1] = 0 end
		rows[j + 1] = r
	end
	for i = 1, n do rows[1][i + 1] = rows[1][i] + extra[i] end
	local word = {}
	local shared = 0
	local count = vocabulary.count
	local folds = vocabulary.folds
	local by_fold = vocabulary.by_fold
	local lcp = vocabulary.shared
	local doubled, swapped, missing = self.doubled, self.swapped, self.missing
	local at = 0
	while at < count do
		local fold = folds[at + 1]
		local length = #fold
		local depth = shared
		local is_near = true
		while is_near and depth < length and depth < longest do
			-- One more letter of the word: the row after it (row_of, inlined: it is most of the time here).
			local j = depth
			local meant = byte(fold, j + 1)
			word[j + 1] = meant
			local previous = j > 0 and word[j] or 0
			local was_twice = j > 1 and previous == word[j - 1]
			local last = rows[j + 1]
			local row = rows[j + 2]
			local left = meant == previous and doubled or missing
			local from = j - mistakes
			if from < 0 then from = 0 end
			local to = j + 1 + mistakes
			if to > n then to = n end
			local first = from == 0 and last[1] + left or FAR
			row[from + 1] = first
			local least = last[from + 1] + swapped
			if first < least then least = first end
			local column = meant - A + 1
			local reach = j + mistakes
			local before_last = rows[j]
			for i = from, to - 1 do
				local above = i + 1 > reach and FAR or last[i + 2]
				local best = above + left
				local other = row[i + 1] + extra[i + 1]
				if other < best then best = other end
				other = last[i + 1] + slips[i + 1][column]
				if other < best then best = other end
				if i > 0 and j > 0 and typed[i + 1] == previous and typed[i] == meant and previous ~= meant then
					other = before_last[i] + swapped
					if other < best then best = other end
					-- « lycne » for « lycéen »: the letter written once is the one swapped.
					if was_twice and i < reach then
						other = rows[j - 1][i] + doubled + swapped
						if other < best then best = other end
					end
				end
				row[i + 2] = best
				if best < least then least = best end
				other = above + swapped
				if other < least then least = other end
			end
			is_near = least <= most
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
		if at < count then
			shared = byte(lcp, at)
			if shared > depth then shared = depth end
		else
			shared = 0
		end
	end
end

return M

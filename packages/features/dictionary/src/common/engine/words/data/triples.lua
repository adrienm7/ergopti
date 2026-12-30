--- _shared/dictionary/engine/words/data/triples.lua

--- ==============================================================================
--- MODULE: Words In Context, Letters In A Row (Shared)
--- DESCRIPTION:
--- Which three letters in a row the words of one language hold, and how they
--- end, read from their folded spellings. A search for the words a mistake or
--- two away makes hundreds of spellings that no word has: most hold three letters
--- no word holds, or end as no word does, and are dropped here before their text
--- is written and looked up. It never drops a word, since every word gave its own
--- letters.
--- ==============================================================================

local Folds = require("dictionary.engine.words.data.folds")

local M = {}

--- The letters of a fold as numbers: 1 for « a » to 26 for « z ».
local BEFORE_A = 96
--- What is before the first letter and after the last one.
local NO_LETTER = 0
--- How many numbers there are: three in a row stand at (first * SIDE + second) * SIDE + third.
local SIDE = 27
--- How many marks the endings of the words share, a prime number: a language has about as many endings, so that half of
--- the marks stay free. And what parts the letters of an ending in its mark.
local MARKS = 131071
local SPREAD = 1009
local FREE, ENDS, IS_WHOLE = "0", "1", "2"
local USED, WHOLE = string.byte(ENDS), string.byte(IS_WHOLE)
local SLICE = Folds.SLICE
--- What M.powers() answers, longer when a longer word asks.
local powers = { [0] = 1 }

local byte, sub = string.byte, string.sub
M.NO_LETTER, M.SIDE, M.BEFORE_A, M.MARKS, M.WHOLE = NO_LETTER, SIDE, BEFORE_A, MARKS, WHOLE




-- ===================================
-- ===================================
-- ======= 1/ Reading ================
-- ===================================
-- ===================================

--- The number of a letter of a fold.
--- @param letter integer|nil Its byte, or nil past an end of the fold.
--- @return integer
local function number_of(letter)
	return letter and letter - BEFORE_A or NO_LETTER
end
M.number_of = number_of

--- Which three letters stand in a row in some folds, their ends counting for a letter.
--- @param folds table The folded spellings, a to z.
--- @param step function Called now and then, to let the caller pause there.
--- @return table true or false for each three of them
function M.of(folds, step)
	local found = {}
	for code = 1, SIDE * SIDE * SIDE do found[code] = false end
	for i = 1, #folds do
		if i % SLICE == 0 then step() end
		local fold = folds[i]
		local first, second = NO_LETTER, NO_LETTER
		for k = 1, #fold do
			local third = byte(fold, k) - BEFORE_A
			found[(first * SIDE + second) * SIDE + third] = true
			first, second = second, third
		end
		found[(first * SIDE + second) * SIDE + NO_LETTER] = true
	end
	return found
end

--- How some folds end, for M.tails(): every ending of each of them leaves its mark, the whole fold too, told apart. Two
--- endings may share a mark, so one that no fold has may be taken for one now and then, never the other way round.
--- @param folds table The folded spellings, a to z.
--- @param step function Called now and then, to let the caller pause there.
--- @return string A byte for each mark: WHOLE for a fold, USED for an ending alone, another one for none.
function M.ends_of(folds, step)
	local marks = {}
	for mark = 1, MARKS do marks[mark] = FREE end
	for i = 1, #folds do
		if i % SLICE == 0 then step() end
		local fold = folds[i]
		local mark = 0
		for k = #fold, 1, -1 do
			mark = (mark * SPREAD + byte(fold, k)) % MARKS
			if marks[mark + 1] == FREE then marks[mark + 1] = ENDS end
		end
		marks[mark + 1] = IS_WHOLE
	end
	return table.concat(marks)
end




-- ===================================
-- ===================================
-- ======= 2/ Questions ==============
-- ===================================
-- ===================================

--- From which letter of a text some word ends as it does, each later one too.
--- @param ends string What M.ends_of() answers.
--- @param numbers table The number of each letter.
--- @param n integer How many there are.
--- @return integer Its place; the one after the last letter when no word ends with that one.
local function least_end(ends, numbers, n)
	local mark = 0
	for i = n, 1, -1 do
		mark = (mark * SPREAD + numbers[i] + BEFORE_A) % MARKS
		if byte(ends, mark + 1) < USED then return i + 1 end
	end
	return 1
end

--- The mark of an ending with one more letter before it.
--- @param mark integer That of the ending, 0 for none.
--- @param letter integer The byte of the letter.
function M.mark_before(mark, letter)
	return (mark * SPREAD + letter) % MARKS
end

--- What the letters before an ending do to its mark, by their number up to one. A start and an ending are a fold only if
--- WHOLE stands at (mark of the ending * M.powers() of the start + mark of the start) % MARKS + 1 in M.ends_of(), where
--- the mark of a start is the sum of each letter times M.powers() of those before it, % MARKS.
--- @param most integer
--- @return table number of letters, from 0 → that power
function M.powers(most)
	for count = #powers + 1, most do powers[count] = powers[count - 1] * SPREAD % MARKS end
	return powers
end


--- The letters of a text after each number of them, from 0; none from where no word ends so.
--- @param ends string What M.ends_of() answers.
--- @param plain string A folded text.
--- @param numbers table The number of each of its letters.
--- @return table tails number of letters → the text after them
--- @return table marks number of letters → the mark of that text
function M.tails(ends, plain, numbers)
	local n = #plain
	local tails, marks = { [n] = "" }, { [n] = 0 }
	for i = n - 1, least_end(ends, numbers, n) - 1, -1 do
		tails[i] = sub(plain, i + 1)
		marks[i] = M.mark_before(marks[i + 1], byte(plain, i + 1))
	end
	return tails, marks
end

--- How many letters of a text some word may have in a row from its start.
local function most_start(found, numbers)
	for i = 2, #numbers do
		if not found[((numbers[i - 2] or NO_LETTER) * SIDE + numbers[i - 1]) * SIDE + numbers[i]] then return i - 1 end
	end
	return #numbers
end

--- What tells which letters may stand between the start and the end of a word.
--- @param found table What M.of() answers.
--- @param ends string What M.ends_of() answers.
--- @param alphabet table The letters to try.
--- @param alphabet_folds table The number each one folds into, or false for one that folds into none or two.
--- @param numbers table The number each letter of the word folds into.
--- @return function between(last, first): the letters some word may have after that many letters of this one and before
---   the rest of it, from that place; nil when no word has both, whatever stands between them
function M.between(found, ends, alphabet, alphabet_folds, numbers)
	local most, least = most_start(found, numbers), least_end(ends, numbers, #numbers)
	return function(last, first)
		if last > most or first < least then return nil end
		local letters = {}
		local before, after = numbers[last] or NO_LETTER, numbers[first] or NO_LETTER
		local ahead = ((numbers[last - 1] or NO_LETTER) * SIDE + before) * SIDE
		local around = before * SIDE * SIDE + after
		local behind = after * SIDE + (numbers[first + 1] or NO_LETTER)
		local count = 0
		for k = 1, #alphabet do
			local own = alphabet_folds[k]
			if not own or (found[ahead + own] and found[around + own * SIDE]
				and (after == NO_LETTER or found[own * SIDE * SIDE + behind])) then
				count = count + 1
				letters[count] = alphabet[k]
			end
		end
		return letters
	end
end

return M

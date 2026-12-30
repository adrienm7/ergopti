--- _shared/dictionary/engine/words/data/fold_index.lua

--- ==============================================================================
--- MODULE: Words In Context, The Words By Their First And Last Letters (Shared)
--- DESCRIPTION:
--- Where the words that start or end with the same few letters stand among the
--- sorted folds of a language (vocabulary.lua): the search of the words two
--- mistakes away (distant.lua) goes straight to them.
--- ==============================================================================

local M = {}

local byte, char = string.byte, string.char
local floor = math.floor

--- The first letters of the folds are kept with where the words that start so stand (Distant): this many at most.
M.START = 4
--- A start is numbered by its letters, a to z from 1, each in this many times the number of those before it.
local RADIX = 32
local FIRST_LETTER, LAST_LETTER = byte("a"), byte("z")
local BEFORE_A = FIRST_LETTER - 1
--- How many folds are handled between two calls of the step a caller gives: about a millisecond's work.
local SLICE = 512

--- Whether a byte is a letter of a fold.
function M.is_letter(letter)
	return letter >= FIRST_LETTER and letter <= LAST_LETTER
end

--- The number of a start one letter longer.
--- @param start integer The number of the start, 0 for none.
--- @param letter integer The byte of its next letter.
--- @return integer
function M.longer(start, letter)
	return start * RADIX + letter - BEFORE_A
end
local longer = M.longer

--- The first position of the words with each start, and the one after their last: a start leads to its words, and
--- past them, without comparing any.
function M.starts_of(folds, step)
	local first, past = {}, {}
	local before = {}
	for i = 1, #folds do
		if i % SLICE == 0 then step() end
		local fold = folds[i]
		local start = 0
		for depth = 1, M.START do
			local letter = byte(fold, depth)
			if letter then
				start = longer(start, letter)
				if start ~= before[depth] then
					first[start] = i - 1
					before[depth] = start
				end
				past[start] = i
			end
		end
	end
	return first, past
end

--- The number of the last letters of a fold, START of them, or nil where it has fewer.
--- @param fold string
--- @return integer|nil
function M.ending(fold)
	local n = #fold
	if n < M.START then return nil end
	local ending = 0
	for i = n - M.START + 1, n do ending = longer(ending, byte(fold, i)) end
	return ending
end
local ending_of = M.ending

--- The first position of the words with each ending, and for each position the next one with the same, plus one and
--- 0 for none, in three bytes: the words are found by their end too (Distant).
function M.endings_of(folds, step)
	local first, following = {}, {}
	for i = #folds, 1, -1 do
		if i % SLICE == 0 then step() end
		local ending = ending_of(folds[i])
		local next_one = ending and first[ending] and first[ending] + 1 or 0
		following[i] = char(floor(next_one / 65536), floor(next_one / 256) % 256, next_one % 256)
		if ending then first[ending] = i - 1 end
	end
	return first, table.concat(following)
end

--- The next position with the ending of this one, or nil.
--- @param following string What endings_of() answers second.
--- @param position integer
--- @return integer|nil
function M.next_ending(following, position)
	local high, middle, low = byte(following, 3 * position + 1, 3 * position + 3)
	local next_one = high * 65536 + middle * 256 + low
	return next_one > 0 and next_one - 1 or nil
end

return M

--- _shared/dictionary/engine/words/data/folds.lua

--- ==============================================================================
--- MODULE: Words In Context, Folded Spellings In Order (Shared)
--- DESCRIPTION:
--- The order the words of one language stand in by their folded spelling, and
--- what the spellings side by side share: what lets a search leave together the
--- words that start alike (distant.lua).
--- ==============================================================================

local M = {}

--- How many folds share one summary of theirs, to leave them together.
M.BLOCK = 64
--- How many words or places are handled between two calls of the step a caller gives: about a millisecond's work.
M.SLICE = 512
--- How many first letters of the folds are kept as a tree: a search two mistakes away leaves nearly every start there.
M.STARTS = 4
local BLOCK, SLICE, STARTS = M.BLOCK, M.SLICE, M.STARTS

local byte = string.byte
local floor = math.floor




-- ===================================
-- ===================================
-- ======= 1/ Their order =============
-- ===================================
-- ===================================

--- The places of the words in the order of their folds, those alike by their place: runs are merged two by two, as
--- Java's Vocabulary does, so that the order is the same and a pause can come between two slices.
function M.order_of(plain, count, step)
	local from, to = {}, {}
	for i = 1, count do from[i] = i - 1 end
	local run = 1
	while run < count do
		local done = 0
		for start = 1, count, 2 * run do
			local middle = math.min(start + run, count + 1)
			local stop = math.min(middle + run, count + 1)
			local left, right = start, middle
			for i = start, stop - 1 do
				-- Folds hold a to z alone, which every locale and LuaJIT order as their bytes; the order is checked after.
				if right == stop or (left < middle and plain[from[left] + 1] <= plain[from[right] + 1]) then
					to[i] = from[left]
					left = left + 1
				else
					to[i] = from[right]
					right = right + 1
				end
			end
			done = done + stop - start
			if done >= SLICE then
				step()
				done = 0
			end
		end
		from, to = to, from
		run = run * 2
	end
	return from
end




-- ===================================
-- ===================================
-- ======= 2/ What they share =========
-- ===================================
-- ===================================

--- How many letters each fold shares with the next one, a byte each, and the least of each block of them: the words
--- that start alike are skipped together without comparing their letters (Distant).
function M.shared_of(folds, step)
	local shared, least = {}, {}
	for i = 1, #folds - 1 do
		if i % SLICE == 0 then step() end
		local a, b = folds[i], folds[i + 1]
		local n = math.min(#a, #b, 255)
		local same = 0
		while same < n and byte(a, same + 1) == byte(b, same + 1) do same = same + 1 end
		shared[i] = string.char(same)
		local block = floor((i - 1) / BLOCK) + 1
		if (least[block] or 255) > same then least[block] = same end
	end
	return table.concat(shared), least
end

--- The first letters of the folds as a tree, its branches one after the other in the order of the folds: the last
--- letter of each start of one to STARTS letters, by its byte, how many it has, the position of its first fold, and
--- the branch after all those that go on with it. Read in a row, where the folds are texts apart in the memory.
function M.starts_of(folds, step)
	local letters, depths, firsts, nexts = {}, {}, {}, {}
	local open = {}
	local count = 0
	for i = 1, #folds do
		if i % SLICE == 0 then step() end
		local fold, before = folds[i], folds[i - 1] or ""
		local shared = 0
		while shared < STARTS and shared < #fold and byte(fold, shared + 1) == byte(before, shared + 1) do shared = shared + 1 end
		for depth = shared + 1, math.min(STARTS, #fold) do
			count = count + 1
			for ended = depth, STARTS do
				if open[ended] then nexts[open[ended]] = count end
				open[ended] = nil
			end
			open[depth] = count
			letters[count], depths[count], firsts[count] = byte(fold, depth), depth, i - 1
		end
	end
	for _, branch in pairs(open) do nexts[branch] = count + 1 end
	-- Where the last branch ends.
	firsts[count + 1] = #folds
	return { letters = letters, depths = depths, firsts = firsts, nexts = nexts }
end

return M

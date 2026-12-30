--- _shared/tests/lua/dictionary/words_double.lua

--- ==============================================================================
--- MODULE: Words In Context Double (Shared)
--- DESCRIPTION:
--- The word engine shared with the phones (_shared/dictionary/engine/word_owner.lua) as the
--- dictionary layer sees it before the words of a language are on this
--- computer: never ready, so the shipped dictionaries answer. A suite that
--- reaches one of its answers fails, since a silent engine gives none.
--- ==============================================================================

local M = {}

--- A word engine whose words never came.
--- @return table
function M.silent()
	local function unasked(name)
		return function() error("the silent word engine was asked to " .. name, 2) end
	end
	return {
		is_ready = function() return false end,
		follow = function() end,
		release = function() end,
		refresh_keys = function() end,
		configure = function() end,
		correct = unasked("correct"),
		offer = unasked("offer a correction"),
		best_ending = unasked("finish a word"),
		next_word = unasked("offer the word that follows"),
		erased = unasked("follow a letter erased"),
		learn = unasked("learn"),
		keep = unasked("keep"),
	}
end

return M

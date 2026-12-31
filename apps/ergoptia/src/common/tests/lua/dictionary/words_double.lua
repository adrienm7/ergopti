--- common/tests/lua/dictionary/words_double.lua

--- ==============================================================================
--- MODULE: Words In Context Double (Shared)
--- DESCRIPTION:
--- The word engine shared with the phones (common/dictionary/engine/word_owner.lua) as the
--- dictionary layer sees it before the words of a language are on this
--- computer: never ready, so nothing is corrected. A suite that reaches one of
--- its answers fails, since a silent engine gives none. scripted() is the same
--- once the words are here, answering from tables.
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
		typed = function() end,
		correct = unasked("correct"),
		offer = unasked("offer a correction"),
		best_ending = unasked("finish a word"),
		next_word = unasked("offer the word that follows"),
		erased = unasked("follow a letter erased"),
		learn = unasked("learn"),
		keep = unasked("keep"),
	}
end

--- A word engine whose words are here.
--- @param answers table { corrections = the word that ends the text -> { text, kind }, endings = word typed -> best word,
---   learned = list, kept = list } Both lists record what it was taught.
--- @return table
function M.scripted(answers)
	local words = M.silent()
	words.is_ready = function() return true end
	words.correct = function(before)
		for word, made in pairs(answers.corrections) do
			if before:sub(-#word) == word then
				local letters = select(2, word:gsub("[^\128-\191]", ""))
				return { text = made.text, erase = letters, kind = made.kind, word = word }
			end
		end
		return nil
	end
	words.best_ending = function(word) return answers.endings[word] end
	words.learn = function(before) answers.learned[#answers.learned + 1] = before end
	words.keep = function(word) answers.kept[#answers.kept + 1] = word end
	return words
end

return M

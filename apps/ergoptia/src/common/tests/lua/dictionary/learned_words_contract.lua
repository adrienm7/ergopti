--- common/tests/lua/dictionary/learned_words_contract.lua

--- ==============================================================================
--- MODULE: What The Word Engine Keeps Of The User's Words (Shared)
--- DESCRIPTION:
--- The words and the pairs of words a computer remembers are bounded: which one
--- leaves first when there are too many, and what a word forgotten takes away.
--- ==============================================================================

local Language = require("tests.lua.dictionary.words_language")

local function memory(most)
	local limits = { ["learning.min_times"] = 2, ["learning.max_entries"] = most, ["learning.max_word_length"] = 10 }
	return require("dictionary.engine.words.user_words").new(
		require("dictionary.engine.words.data.letters").new(Language.data("charset.txt")),
		{ number = function(_, key) return assert(limits[key], key) end })
end

--- What is left once a saved memory is read with room for fewer entries.
local function left_of(most, saved)
	local words = memory(most)
	words:load(saved)
	return words:save()
end

local function bound_cases(helpers)
	for _, case in ipairs({
		{ "the word typed the fewest times", "1\t9\tabri\n2\t1\tbol\n", "2\t1\tbol\n" },
		{ "among words typed as often, the one not typed for the longest", "1\t9\tabri\n1\t2\tbol\n", "1\t9\tabri\n" },
		{ "a word before a pair of words used as much", "1\t2\tabri\n1\t2\tje vais\n", "1\t2\tje vais\n" },
		{ "the pair whose first word comes first", "1\t2\tje vais\n1\t2\tet puis\n", "1\t2\tje vais\n" },
		{ "the pair whose second word comes first", "1\t2\tje vais\n1\t2\tje cours\n", "1\t2\tje vais\n" },
		{ "the word that comes first, when nothing else parts them", "1\t2\tbol\n1\t2\tabri\n", "1\t2\tbol\n" },
	}) do
		helpers.it("forgets " .. case[1], function() helpers.assert_eq(left_of(1, case[2]), case[3]) end)
	end

	helpers.it("forgets as many as there are too many, words and pairs together", function()
		helpers.assert_eq(left_of(2, "1\t1\tabri\n4\t2\tbol\n2\t3\tje vais\n3\t4\tje cours\n"),
			"4\t2\tbol\n3\t4\tje cours\n")
	end)

	helpers.it("makes room as the user types, the word just typed included", function()
		local words = memory(1)
		words:learn({ second = require("dictionary.engine.words.context").START }, "bol")
		words:learn({ second = require("dictionary.engine.words.context").START }, "bol")
		words:learn({ second = require("dictionary.engine.words.context").START }, "abri")
		helpers.assert_eq(words:list(), { "bol" })
	end)
end

local function forget_cases(helpers)
	helpers.it("forgets a word with the pairs it starts and those it ends", function()
		local words = memory(3)
		words:load("2\t1\tje\n2\t2\tje vais\n2\t3\tet je\n")
		words:forget("Je")
		helpers.assert_eq(words:save(), "")
		-- The room they took is free again: three new entries fit.
		words:load("2\t1\tun\n2\t2\tdeux\n2\t3\tun deux\n")
		helpers.assert_eq(words:save(), "2\t2\tdeux\n2\t1\tun\n2\t3\tun deux\n")
	end)

	helpers.it("counts the pairs a forgotten word started as gone", function()
		local words = memory(3)
		words:load("2\t1\tje vais\n2\t2\tje cours\n2\t3\tbol\n")
		words:forget("je")
		words:learn({ second = "un" }, "abri")
		helpers.assert_eq(words:save(), "1\t4\tabri\n2\t3\tbol\n1\t5\tun abri\n")
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("learned words of the word engine", function()
		bound_cases(helpers)
		forget_cases(helpers)
	end)
end

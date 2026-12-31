--- dictionary/tests/integration/check_distant.lua

--- ==============================================================================
--- MODULE: The Words Two Mistakes Away, By Their Definition And By Their Work
--- DESCRIPTION:
--- Holds distant.lua, on the French words, to the definition it makes short: the
--- least cost of every word, compared letter by letter without leaving any out.
--- Then counts the instructions of the questions that were the slowest: a limit
--- on time would depend on the computer, their number does not.
---
--- USAGE: lua replay_context_cases.lua run <engine> <generated> <shared> <catalog> <this file>
--- ==============================================================================

local reader = ...
local Distant = require("dictionary.engine.words.distant")
local Keys = require("dictionary.engine.words.data.keys")
local Letters = require("dictionary.engine.words.data.letters")
local Vocabulary = require("dictionary.engine.words.data.vocabulary")

--- One mistake counts this much more than what it costs, as distant.lua adds them.
local MISTAKE = 1024
local NEVER = 1048576
--- What each mistake costs here: all differ, so that one taken for another shows.
local COSTS = { doubled = 5, swapped = 7, missing = 11, added = 13 }
local BRUSHED, BESIDE = 3, 17
--- The most instructions of Lua 5.4 one question may take: it was 1,370,000 while every start of a
--- word was walked, 190,000 since the ends of the words are looked up.
local MOST_INSTRUCTIONS = 250000
local COUNT_EVERY = 100

local vocabulary = Vocabulary.new(reader("common/dictionaries/fr.txt"), reader("languages/french/context.txt"),
	Letters.new(reader("common/charset.txt")))
--- Three rows of keys, each a half key further right than the one above.
local function keys()
	local rows = {}
	for line, letters in ipairs({ "azertyuiop", "qsdfghjklm", "wxcvbn" }) do
		for at = 1, #letters do rows[#rows + 1] = { letters:sub(at, at), "", at + line / 2, line, 1, 1 } end
	end
	return Keys.of_rows(rows)
end
local near = keys()
local slip = { cost = function() return BESIDE end, brushed = function() return BRUSHED end }

local function letter(text, at) return text:sub(at, at) end

--- What a letter typed too many costs, from the letters around it.
local function added_cost(typed, i)
	local c, before, after = letter(typed, i), i > 1 and letter(typed, i - 1) or "", letter(typed, i + 1)
	if c == before or c == after then return MISTAKE + COSTS.doubled end
	local is_brushed = near:touching(c, before) or near:touching(c, after)
	return MISTAKE + (is_brushed and math.min(COSTS.added, BRUSHED) or COSTS.added)
end

--- What a letter of the word left out costs.
local function missing_cost(word, j)
	return MISTAKE + ((j > 1 and letter(word, j) == letter(word, j - 1)) and COSTS.doubled or COSTS.missing)
end

--- What typing one letter for another costs.
local function typed_cost(hit, meant)
	if hit == meant then return 0 end
	return near:touching(hit, meant) and MISTAKE + BESIDE or NEVER
end

--- The least cost when the last two letters typed are those of the word swapped, a doubled one written once or not.
local function swapped_cost(cost, typed, word, i, j)
	local hit, meant = letter(typed, i), letter(word, j)
	if hit == meant or hit ~= letter(word, j - 1) or letter(typed, i - 1) ~= meant then return NEVER end
	local plain = cost[i - 2][j - 2] + MISTAKE + COSTS.swapped
	if j == 2 or letter(word, j - 2) ~= hit then return plain end
	return math.min(plain, cost[i - 2][j - 3] + 2 * MISTAKE + COSTS.doubled + COSTS.swapped)
end

--- The least cost of the first i letters typed for the first j of a word, from all the shorter ones.
local function least_cost(cost, typed, word, i, j)
	local best = NEVER
	if i > 0 then best = math.min(best, cost[i - 1][j] + added_cost(typed, i)) end
	if j > 0 then best = math.min(best, cost[i][j - 1] + missing_cost(word, j)) end
	if i > 0 and j > 0 then best = math.min(best, cost[i - 1][j - 1] + typed_cost(letter(typed, i), letter(word, j))) end
	if i > 1 and j > 1 then best = math.min(best, swapped_cost(cost, typed, word, i, j)) end
	return best
end

local function cost_of(typed, word)
	local cost = {}
	for i = 0, #typed do
		cost[i] = {}
		for j = 0, #word do cost[i][j] = (i == 0 and j == 0) and 0 or least_cost(cost, typed, word, i, j) end
	end
	return cost[#typed][#word]
end

--- One spelling of a set of near words: the search promises which ones they are, not their order.
local function sorted_text(out)
	table.sort(out)
	return table.concat(out, " ")
end

--- Every near word, « place:cost », by the definition.
local function by_definition(typed, mistakes)
	local out = {}
	for position = 0, vocabulary.count - 1 do
		local word = vocabulary.folds[position + 1]
		if math.abs(#word - #typed) <= mistakes then
			local cost = cost_of(typed, word)
			if cost < (mistakes + 1) * MISTAKE then out[#out + 1] = vocabulary:place_at_fold(position) .. ":" .. cost % MISTAKE end
		end
	end
	return sorted_text(out)
end

local function found(typed, mistakes)
	local out = {}
	Distant.find(near, slip, COSTS, vocabulary, typed, mistakes, function(place, cost) out[#out + 1] = place .. ":" .. cost end)
	return sorted_text(out)
end

-- Mistakes at the start, in the middle, at the end and on both sides; swaps, doubled letters, a letter written once
-- where two are; words shorter than the ends they are found by.
local kept = 0
for _, typed in ipairs({ "ouleut", "rosteria", "constructoit", "zorblax", "miason", "maisno", "lycne", "tzble", "bnojuor",
	"aa", "ed", "ets", "elel", "bonnjourr", "apeler", "tionn", "gouvrenemnets" }) do
	for mistakes = 1, 2 do
		local expected, answer = by_definition(typed, mistakes), found(typed, mistakes)
		if answer ~= expected then
			error(("« %s », %d mistakes: %s instead of %s"):format(typed, mistakes, answer, expected), 0)
		end
		for _ in expected:gmatch(":") do kept = kept + 1 end
	end
end
if kept < 100 then error("only " .. kept .. " words were near: the comparison proves nothing", 0) end

-- LuaJIT counts otherwise, and nothing of what it compiles: the same code is held on Lua 5.4.
for _, typed in ipairs({ "ouleut", "rosteria", "endottmi", "constructoit" }) do
	if jit then break end
	local steps = 0
	debug.sethook(function() steps = steps + 1 end, "", COUNT_EVERY)
	found(typed, 2)
	debug.sethook()
	local instructions = steps * COUNT_EVERY
	if instructions > MOST_INSTRUCTIONS then
		error(("« %s » takes %d instructions, more than %d"):format(typed, instructions, MOST_INSTRUCTIONS), 0)
	end
end
io.stdout:write("ok\n")

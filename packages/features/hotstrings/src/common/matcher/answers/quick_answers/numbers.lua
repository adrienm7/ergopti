--- common/hotstrings/engine/matcher/answers/quick_answers/numbers.lua

--- ==============================================================================
--- MODULE: Questions About Numbers (shared)
--- DESCRIPTION:
--- Answers « 255 en hexa = », « XIV romain = », « de 80 à 100 en % = », « 100 HT en
--- TTC = », « 84 pour 3 personnes = », « 2d6 = » and « #ff8800 en rgb = » from the parts
--- the lexicon finds, whatever their order. The words are data, number_words.json.
---
--- FEATURES & RATIONALE:
--- 1. Each kind of question has its file: how a number is written (number_forms.lua),
---    percentages and amounts (number_amounts.lua), draws (number_draws.lua).
--- 2. A word of the user's language that says nothing is never read in English.
--- ==============================================================================

local M = {}

local Codes = require("hotstrings.engine.matcher.answers.quick_answers.codes")
local Lexicon = require("hotstrings.engine.matcher.answers.quick_answers.lexicon")
local Amounts = require("hotstrings.engine.matcher.answers.quick_answers.number_amounts")
local Draws = require("hotstrings.engine.matcher.answers.quick_answers.number_draws")
local Forms = require("hotstrings.engine.matcher.answers.quick_answers.number_forms")
local Parts = require("hotstrings.engine.matcher.answers.quick_answers.number_parts")

local NUMBER, LINK, CODE = Lexicon.KIND.NUMBER, Lexicon.KIND.LINK, Lexicon.KIND.CODE
local BASE, MONEY, PERCENT_SIGN = "base", "money", "percent"





-- =======================
-- =======================
-- ======= 1/ Data =======
-- =======================
-- =======================

--- The words of one language with the entry of each.
local function names_of(words, rule)
	local entries = {}
	for _, mark in ipairs(rule.marks) do
		local entry = { kind = mark == "percent_word" and PERCENT_SIGN or mark, rank = 0 }
		for _, name in ipairs(words[mark]) do entries[#entries + 1] = { name = name, entry = entry } end
	end
	for name, value in pairs(words.numbers) do
		entries[#entries + 1] = { name = name, entry = { kind = NUMBER, rank = 0, value = value } }
	end
	for name, base in pairs(words.bases) do
		entries[#entries + 1] = { name = name, entry = { kind = BASE, rank = 0, value = base } }
	end
	return entries
end

--- Finds the words that write a number, « XIV », « FF ».
local function finder_of(rule)
	local function code_of(word) return Codes.of_word(word, rule.roman, rule.largest_roman) end
	return {
		find = function(tokens, at, found)
			local token = tokens[at]
			local code = not token.number and not token.code and code_of(token.typed)
			if code then found(1, { kind = CODE, code = code }) end
		end,
		has_word = function(word) return code_of(word) ~= nil end,
		each_word = function() end,
	}
end

--- Puts the words of the numbers into the lexicon.
--- @param rule table Of number_words.json.
--- @param languages table For each language read { words, links, glued, fillers }, the user's first.
--- @return table prepared For M.meaning.
function M.prepare(lexicon, rule, languages)
	local says, own = {}, {}
	for _, word in ipairs(languages[1].words.fillers) do own[lexicon:key(word)] = true end
	for index, language in ipairs(languages) do
		for _, one in ipairs(names_of(language.words, rule)) do
			local key = lexicon:key(one.name)
			-- The Polish « to » is no English one.
			if index == 1 or not own[key] then
				says[key] = true
				lexicon:add_name(one.name, one.entry, false, language.glued)
			end
		end
		for _, name in ipairs(language.links) do
			says[lexicon:key(name)] = true
			lexicon:add(name, { kind = LINK, rank = 0 })
		end
	end
	for kind, signs in pairs(rule.signs) do
		for _, sign in ipairs(signs) do lexicon:add(sign, { kind = kind, rank = 0 }) end
	end
	for name, sign in pairs(rule.money) do
		says[lexicon:key(name)] = true
		lexicon:add_name(name, { kind = MONEY, rank = 0, sign = sign })
	end
	for _, language in ipairs(languages) do
		for _, list in ipairs({ language.fillers, language.words.fillers }) do
			local silent = {}
			for _, word in ipairs(list) do
				-- A word that says something is never read as saying nothing.
				if not says[lexicon:key(word)] then silent[#silent + 1] = word end
			end
			lexicon:add_fillers(silent)
		end
	end
	lexicon:add_finder(finder_of(rule))
	return { rule = rule, words = languages[1].words }
end





-- ============================
-- ============================
-- ======= 2/ Questions =======
-- ============================
-- ============================

-- Each question of the rule.
local QUESTIONS = {
	color = Forms.color, roman = Forms.roman, spelling = Forms.spelling,
	change = Amounts.change, share = Amounts.share, discount = Amounts.discount, tax = Amounts.tax, bill = Amounts.bill,
	dice = Draws.dice, coin = Draws.coin, random = Draws.random,
}
-- A reading has fewer parts than this.
local FIRST = 1000

--- What the items ask.
--- @return table|nil meaning { id, rank, answer(decimal, clock) -> string, string|nil }
function M.meaning(items, prepared)
	local asked = Parts.read(items, prepared.words.percent_first)
	if asked == nil then return nil end
	for rank, question in ipairs(prepared.rule.questions) do
		local answer, shown = QUESTIONS[question.id](asked, prepared)
		if answer then
			local is_written = type(answer) == "string"
			-- Two readings of one answer are one, and a draw has none yet.
			local said = is_written and answer or not question.is_drawn and answer(".") or ""
			-- A phrase of several words is read whole before its words are.
			return { id = rank .. " " .. said, rank = rank * FIRST + #items, answer = function(decimal, clock)
				if is_written then return answer, shown end
				return answer(decimal, clock.draw or Draws.draw)
			end }
		end
	end
	return nil
end

return M

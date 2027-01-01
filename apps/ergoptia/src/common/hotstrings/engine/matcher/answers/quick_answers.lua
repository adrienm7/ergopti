--- common/hotstrings/engine/matcher/answers/quick_answers.lua

--- ==============================================================================
--- MODULE: Quick Answers (shared)
--- DESCRIPTION:
--- The answer to the question a text ends with, « = » included: « 10 km en
--- miles = » gives « 6,21371 mi ». door.lua asks it after the sums.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is read, not even the data, before « = » is typed.
--- 2. The words are read in the user's language and in English, in any order
---    (quick_answers/lexicon.lua). Two readings that mean something: the cheapest,
---    then the likeliest, first in the data; two as likely give nothing.
--- 3. An answer names its unit, so that a wrong reading shows.
--- ==============================================================================

local M = {}

local Dates = require("hotstrings.engine.matcher.answers.quick_answers.dates")
local Text = require("hotstrings.engine.matcher.answers.quick_answers.text")
local Lexicon = require("hotstrings.engine.matcher.answers.quick_answers.lexicon")
local Numbers = require("hotstrings.engine.matcher.answers.quick_answers.numbers")
local Rates = require("hotstrings.engine.matcher.answers.quick_answers.rates")
local Times = require("hotstrings.engine.matcher.answers.quick_answers.times")
local Units = require("hotstrings.engine.matcher.answers.quick_answers.units")
local SumText = require("hotstrings.engine.matcher.answers.typed_sum.text")

-- The data, below common/.
local FOLD_PATH = "core/text/data/text_fold.json"
local FOLDER = "hotstrings/data/quick_answers/"

-- The names of what is converted, one file per language.
local NAMES_FOLDER = "hotstrings/data/locales/"

-- What an answerer converts, below FOLDER; the names of each are under the same key.
local LISTS = {
	units = "units.json",
	currencies = "currencies.json",
}

-- Read whatever the user's language is.
local ENGLISH = "en"

-- A value past these is written with an exponent by some systems and is no everyday one.
local LARGEST, SMALLEST = 1e15, 1e-9

--- Writes a value with the decimal mark of the language, without trailing zeros but those
--- of an amount of money.
local function written_value(value, places, decimal, is_money)
	local text = string.format("%." .. places .. "f", value)
	if places > 0 and not is_money then text = text:gsub("0+$", ""):gsub("%.$", "") end
	if text == "-0" then text = "0" end
	return (text:gsub("%.", decimal))
end

--- The rule of a conversion: what its items mean, and what it answers.
local function conversion(kind, language, lexicon, languages, read_json)
	for _, one in ipairs(languages) do one.names = read_json(NAMES_FOLDER .. one.code .. ".json")[kind] end
	local data = read_json(FOLDER .. LISTS[kind])
	if kind == "currencies" then data = Units.priced(data, Rates.latest(read_json(FOLDER .. "rates.json"))) end
	local units = Units.install(lexicon, data, languages)
	return {
		is_asked = function() return true end,
		lexicon = function() return lexicon end,
		meaning = function(items) return Units.meaning(items, units) end,
		answer = function(meaning, decimal)
			local value, places = Units.answer(meaning)
			local size, unit = math.abs(value), meaning.to
			if size ~= 0 and (size >= LARGEST or size < SMALLEST) then return nil end
			local sign = unit.sign_in and unit.sign_in[language] or unit.sign
			return written_value(value, places, decimal, unit.digits ~= nil) .. " " .. sign, meaning.from.variant or unit.variant
		end,
	}
end

--- The rule of the questions about the hour.
local function hours(lexicon, languages, read_json)
	local words = read_json(FOLDER .. "time_words.json").languages
	for _, one in ipairs(languages) do one.words, one.names = words[one.code], read_json(FOLDER .. "locales/" .. one.code .. ".json") end
	local rule = Times.prepare(function() return read_json(FOLDER .. "places.json") end, lexicon, languages)
	return {
		is_asked = function(tokens) return Times.is_asked(rule, tokens) end,
		lexicon = rule.lexicon,
		meaning = function(items) return Times.meaning(items, rule) end,
		answer = function(meaning, _, clock) return Times.answer(meaning, rule, clock) end,
	}
end

--- The rule of the questions about days.
local function days(lexicon, languages, read_json)
	local data = read_json(FOLDER .. "date_words.json")
	for _, one in ipairs(languages) do
		one.words, one.names = data.languages[one.code], read_json(FOLDER .. "dates/" .. one.code .. ".json")
	end
	local prepared = Dates.prepare(lexicon, data.rule, languages)
	return {
		is_asked = function() return true end,
		lexicon = function() return lexicon end,
		meaning = function(items, clock) return Dates.meaning(items, prepared, clock) end,
		answer = function(meaning) return meaning.answer, meaning.shown end,
		reads = { dates = true, is_pointed = prepared.words.point },
	}
end

--- The rule of the questions about numbers.
local function numbers(lexicon, languages, read_json, shared)
	local data = read_json(FOLDER .. "number_words.json")
	for _, one in ipairs(languages) do one.links, one.words = shared[one.code].links, data.languages[one.code] end
	local prepared = Numbers.prepare(lexicon, data.rule, languages)
	return {
		is_asked = function() return true end,
		lexicon = function() return lexicon end,
		meaning = function(items) return Numbers.meaning(items, prepared) end,
		answer = function(meaning, decimal, clock) return meaning.answer(decimal, clock) end,
		reads = { codes = true },
	}
end

-- The questions that bring their own words, by their kind.
local RULES = { times = hours, dates = days, numbers = numbers }

--- What a language needs to be read, from the data.
--- @param read_json function (path below common/) -> decoded document.
--- @param language string The language the user writes in.
--- @param kind string "units", "currencies", "times", "dates" or "numbers".
--- @return table prepared For M.of.
function M.prepare(read_json, language, kind)
	local data = read_json(FOLDER .. "words.json")
	local words = data.languages
	-- « fr-CA » asks as « fr » does.
	if words[language] == nil then language = language:match("^%a+") or language end
	local codes = (language == ENGLISH or words[language] == nil) and { ENGLISH } or { language, ENGLISH }
	local lexicon = Lexicon.new(read_json(FOLD_PATH).fold)
	local languages = {}
	for index, code in ipairs(codes) do
		if not RULES[kind] then lexicon:add_words(words[code]) end
		languages[index] = { code = code, glued = words[code].glued, fillers = words[code].fillers, ones = words[code].ones }
	end
	if RULES[kind] then return { fold = lexicon.fold, digits = data.digits, rule = RULES[kind](lexicon, languages, read_json, words) } end
	assert(LISTS[kind], "quick_answers: no kind is called " .. tostring(kind))
	return { fold = lexicon.fold, digits = data.digits, rule = conversion(kind, codes[1], lexicon, languages, read_json) }
end

--- Keeps the best of the readings.
local function weigh(best, meaning, cost)
	local id = meaning.id
	local is_better = best.id == nil or cost < best.cost or (cost == best.cost and meaning.rank < best.meaning.rank)
	if best.id == id and not is_better then return end
	if is_better then best.id, best.cost, best.meaning, best.is_tied = id, cost, meaning, false
	elseif cost == best.cost and meaning.rank == best.meaning.rank then best.is_tied = true end
end

--- The answer to the question this text ends with, « = » included.
--- @param before string The text up to the cursor.
--- @param decimal_comma boolean Whether the user's language parts decimals with a comma.
--- @param prepared table Of M.prepare.
--- @param clock table|nil The clock the hours are read on, that of the computer when nil.
--- @return string|nil answer, string|nil variant Whose unit was read, « US », where another
---   country gives its name to another size; the currency read and the day of its rate; the
---   places whose hour was read.
function M.of(before, decimal_comma, prepared, clock)
	local decimal = decimal_comma and "," or "."
	local rule, best = prepared.rule, {}
	clock = clock or Times.SYSTEM_CLOCK
	local tokens = Text.read(prepared.fold, before, decimal, prepared.digits, rule.reads)
	if tokens == nil or not rule.is_asked(tokens) then return nil end
	local lexicon = rule.lexicon()
	local function read(question, cost_before)
		lexicon:read(question, function(items, cost)
			local meaning = rule.meaning(items, clock)
			if meaning then weigh(best, meaning, cost + cost_before + (meaning.cost or 0)) end
		end)
	end
	read(tokens, 0)
	if best.id == nil then
		local seen = nil
		lexicon:repairs(tokens, function(question)
			best = {}
			read(question, 0)
			if best.id == nil then return end
			seen = seen or {}
			seen[best.id] = best
		end)
		local id, only = next(seen or {})
		-- One slip that two words would explain is no slip anyone can be sure of.
		if id == nil or next(seen, id) then return nil end
		best = only
	end
	if best.is_tied then return nil end
	return rule.answer(best.meaning, decimal, clock)
end

--- The answer after the same space as stands before « = », as typed_sum.lua's M.written.
--- @return string|nil written, string|nil variant As M.of.
function M.written(before, decimal_comma, prepared, clock)
	local answer, variant = M.of(before, decimal_comma, prepared, clock)
	if answer == nil then return nil end
	local chars = SumText.chars_of(before)
	local equals = #chars
	while chars[equals] ~= "=" do equals = equals - 1 end
	local space = chars[equals - 1]
	return (SumText.SPACES[space] and space or "") .. answer, variant
end

return M

--- common/hotstrings/engine/matcher/answers/quick_answers.lua

--- ==============================================================================
--- MODULE: Quick Answers (shared)
--- DESCRIPTION:
--- The answer to the question a text ends with, « = » included: « 10 km en
--- miles = » gives « 6,21371 mi ». answers.lua asks it after the sums.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is read, not even the data, before « = » is typed.
--- 2. The words are read in the user's language and in English, in any order
---    (quick_answers/lexicon.lua). Two readings that mean something: the cheapest,
---    then the likeliest, first in the data; two as likely give nothing.
--- 3. An answer names its unit, so that a wrong reading shows.
--- ==============================================================================

local M = {}

local Text = require("hotstrings.engine.matcher.answers.quick_answers.text")
local Lexicon = require("hotstrings.engine.matcher.answers.quick_answers.lexicon")
local Units = require("hotstrings.engine.matcher.answers.quick_answers.units")
local SumText = require("hotstrings.engine.matcher.answers.typed_sum.text")

-- The data, below common/.
local FOLD_PATH = "core/text/data/text_fold.json"
local FOLDER = "hotstrings/data/quick_answers/"

-- The names of what is converted, one file per language.
local NAMES_FOLDER = "hotstrings/data/locales/"

-- What an answerer converts, below FOLDER; the names of each are under the same key.
local KINDS = {
	units = "units.json",
	currencies = "currencies.json",
}

-- Read whatever the user's language is.
local ENGLISH = "en"

-- A value past these is written with an exponent by some systems and is no everyday one.
local LARGEST, SMALLEST = 1e15, 1e-9

--- What a language needs to be read, from the data.
--- @param read_json function (path below common/) -> decoded document.
--- @param language string The language the user writes in.
--- @param kind string "units" or "currencies".
--- @return table prepared For M.of.
function M.prepare(read_json, language, kind)
	local list = assert(KINDS[kind], "quick_answers: no kind is called " .. tostring(kind))
	local words = read_json(FOLDER .. "words.json").languages
	local codes = (language == ENGLISH or words[language] == nil) and { ENGLISH } or { language, ENGLISH }
	local lexicon = Lexicon.new(read_json(FOLD_PATH).fold)
	local languages = {}
	for index, code in ipairs(codes) do
		lexicon:add_words(words[code])
		languages[index] = { code = code, glued = words[code].glued, names = read_json(NAMES_FOLDER .. code .. ".json")[kind] }
	end
	local data = read_json(FOLDER .. list)
	if kind == "currencies" then data = Units.priced(data, read_json(FOLDER .. "rates.json")) end
	return { language = codes[1], lexicon = lexicon, units = Units.install(lexicon, data, languages) }
end

--- Writes a value with the decimal mark of the language, without trailing zeros but those
--- of an amount of money.
local function written_value(value, places, decimal, is_money)
	local text = string.format("%." .. places .. "f", value)
	if places > 0 and not is_money then text = text:gsub("0+$", ""):gsub("%.$", "") end
	if text == "-0" then text = "0" end
	return (text:gsub("%.", decimal))
end

--- Keeps the best of the readings.
local function weigh(best, meaning, cost)
	local id = meaning.base .. " " .. meaning.from.id .. " " .. meaning.to.id
	if best.id == id then best.cost = math.min(best.cost, cost); return end
	local is_better = best.id == nil or cost < best.cost or (cost == best.cost and meaning.rank < best.meaning.rank)
	if is_better then best.id, best.cost, best.meaning, best.is_tied = id, cost, meaning, false
	elseif cost == best.cost and meaning.rank == best.meaning.rank then best.is_tied = true end
end

--- The answer to the question this text ends with, « = » included.
--- @param before string The text up to the cursor.
--- @param decimal_comma boolean Whether the user's language parts decimals with a comma.
--- @param prepared table Of M.prepare.
--- @return string|nil answer, string|nil variant Whose unit was read, « US », where another
---   country gives its name to another size; the currency read and the day of its rate.
function M.of(before, decimal_comma, prepared)
	local decimal = decimal_comma and "," or "."
	local lexicon, best = prepared.lexicon, {}
	local tokens = Text.read(lexicon.fold, before, decimal)
	if tokens == nil then return nil end
	local function read(question, cost_before)
		lexicon:read(question, function(items, cost)
			local meaning = Units.meaning(items, prepared.units)
			if meaning then weigh(best, meaning, cost + cost_before) end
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
	local value, places = Units.answer(best.meaning)
	local size = math.abs(value)
	if size ~= 0 and (size >= LARGEST or size < SMALLEST) then return nil end
	local unit = best.meaning.to
	local sign = unit.sign_in and unit.sign_in[prepared.language] or unit.sign
	return written_value(value, places, decimal, unit.digits ~= nil) .. " " .. sign, best.meaning.from.variant or unit.variant
end

--- The answer after the same space as stands before « = », as typed_sum.lua's M.written.
--- @return string|nil written, string|nil variant As M.of.
function M.written(before, decimal_comma, prepared)
	local answer, variant = M.of(before, decimal_comma, prepared)
	if answer == nil then return nil end
	local chars = SumText.chars_of(before)
	local equals = #chars
	while chars[equals] ~= "=" do equals = equals - 1 end
	local space = chars[equals - 1]
	return (SumText.SPACES[space] and space or "") .. answer, variant
end

return M

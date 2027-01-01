--- hotstrings/engine/matcher/answers/door.lua

--- ==============================================================================
--- MODULE: Answers After « = »
--- DESCRIPTION:
--- The one door « = » opens on a computer: what each answerer makes of the text
--- before it, a sum (typed_sum.lua) or a question about units, currencies, hours, days or
--- numbers (quick_answers.lua).
--- The macOS expander and the Linux daemon call it; quick_answers.ahk holds the
--- same order.
---
--- FEATURES & RATIONALE:
--- 1. Each answerer has its own setting of three choices (typed_sum.lua's MODE): the
---    answer is offered, writes itself, or never comes.
--- 2. An answerer that is off reads nothing, its data included, and no data is read
---    before the first « = ».
--- ==============================================================================

local M = {}

local QuickAnswers = require("hotstrings.engine.matcher.answers.quick_answers")
local Rates = require("hotstrings.engine.matcher.answers.quick_answers.rates")
local Text = require("hotstrings.engine.matcher.answers.quick_answers.text")
local TypedSum = require("hotstrings.engine.matcher.answers.typed_sum")

-- What each kind of question needs, kept for the language it was last asked in and the
-- exchange rates it was prepared with.
local _prepared = {}

local function sum_after(before, language, read_json)
	return TypedSum.written(before, TypedSum.decimal_comma(language, read_json), TypedSum.names(read_json))
end

--- The answerer of one kind of quick_answers.lua.
local function conversion(kind)
	return function(before, language, read_json)
		local prepared = _prepared[kind]
		local revision = Rates.revision()
		if prepared == nil or prepared.asked ~= language or prepared.revision ~= revision then
			prepared = { asked = language, revision = revision, rule = QuickAnswers.prepare(read_json, language, kind) }
			_prepared[kind] = prepared
		end
		return QuickAnswers.written(before, TypedSum.decimal_comma(language, read_json), prepared.rule)
	end
end

-- In the order they are asked: the first that answers wins.
local ANSWERERS = {
	{ leaf = "typed_sums", after = sum_after },
	{ leaf = "quick_units", after = conversion("units") },
	{ leaf = "quick_currencies", after = conversion("currencies") },
	{ leaf = "quick_times", after = conversion("times") },
	{ leaf = "quick_dates", after = conversion("dates") },
	{ leaf = "quick_numbers", after = conversion("numbers") },
}

-- « 25/12/2027 - 01/03/2027 » is a sum to a calculator and two days to anyone.
local DATED = {}
for _, answerer in ipairs(ANSWERERS) do
	table.insert(DATED, answerer.leaf == "quick_dates" and 1 or #DATED + 1, answerer)
end

-- The leaves of [hotstrings] that hold their choices, in the order of the menu.
M.LEAVES = {}
for index, answerer in ipairs(ANSWERERS) do M.LEAVES[index] = answerer.leaf end

M.MODE = TypedSum.MODE
M.is_mode = TypedSum.is_mode

--- What to write after the « = » a text ends with.
--- @param before string The text up to the cursor, « = » included.
--- @param mode_of function(leaf) -> mode The choice of one answerer.
--- @param language string hotstrings.typography.language.
--- @param read_json function(path) -> table Reads one shared data file.
--- @return string|nil written, string|nil mode, string|nil variant Nil when nothing answers;
---   the choice of the answerer that does; whose unit it read (quick_answers.lua).
function M.after(before, mode_of, language, read_json)
	for _, answerer in ipairs(Text.holds_date(before) and DATED or ANSWERERS) do
		local mode = mode_of(answerer.leaf)
		if mode ~= M.MODE.OFF then
			local written, variant = answerer.after(before, language, read_json)
			if written ~= nil then return written, mode, variant end
		end
	end
	return nil
end

--- What an offer shows: the answer alone, without the space written before it, and whose
--- unit it takes where the name has several sizes, « 3.78541 L (US) ».
--- @param written string What M.after gave.
--- @param variant string|nil The same.
--- @return string
function M.shown(written, variant)
	return TypedSum.result_of(written) .. (variant and " (" .. variant .. ")" or "")
end

return M

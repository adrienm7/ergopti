--- common/hotstrings/engine/matcher/answers/quick_answers/number_parts.lua

--- ==============================================================================
--- MODULE: What a Question About Numbers Holds (shared)
--- DESCRIPTION:
--- The numbers, the codes, the bases and the marks of a question, each with what stands
--- before and after it (quick_answers/numbers.lua).
---
--- FEATURES & RATIONALE:
--- 1. Each question names all it may hold: one part too many, and it is another one or
---    ordinary text.
--- ==============================================================================

local M = {}

local Lexicon = require("hotstrings.engine.matcher.answers.quick_answers.lexicon")

local NUMBER, LINK, CODE = Lexicon.KIND.NUMBER, Lexicon.KIND.LINK, Lexicon.KIND.CODE
local BASE, MONEY, PERCENT_SIGN = "base", "money", "percent"

--- Takes the sign that stands before a number, its money or its percent, off the parts.
local function take_before(parts, number)
	local before = parts[#parts]
	if before == nil or not (before.kind == MONEY or before.kind == PERCENT_SIGN) then return end
	table.remove(parts)
	if before.kind == MONEY then number.sign, number.is_sign_first = before.sign, true else number.is_percent = true end
end

--- Gives a number the sign that follows it.
--- @param is_before_number boolean Whether another number follows the sign.
--- @return boolean taken
local function take_after(number, item, is_before_number, is_percent_first)
	if number == nil or number.kind ~= NUMBER then return false end
	if item.kind == MONEY and not number.sign then
		number.sign = item.sign
		return true
	end
	if item.kind ~= PERCENT_SIGN or number.is_percent or is_percent_first and is_before_number then return false end
	number.is_percent = true
	return true
end

--- Joins each number with its percent and its money: what is left says what is asked.
--- @param is_percent_first boolean Whether the language writes « %20 ».
--- @return table parts Array of { kind, … }, a number with { value, typed, is_percent, sign, is_sign_first }.
local function joined(items, is_percent_first)
	local parts = {}
	for at, item in ipairs(items) do
		local after = items[at + 1]
		if item.kind == NUMBER then
			local number = { kind = NUMBER, value = item.value, typed = item.typed }
			take_before(parts, number)
			parts[#parts + 1] = number
		elseif not take_after(parts[#parts], item, after ~= nil and after.kind == NUMBER, is_percent_first) then
			parts[#parts + 1] = item
		end
	end
	return parts
end

--- What a question holds.
--- @param items table Of the lexicon.
--- @return table asked { parts, numbers, percent, codes, bases, has }: numbers and codes with the
---   kinds of the parts before and after them.
function M.read(items, is_percent_first)
	local asked = { parts = joined(items, is_percent_first), numbers = {}, codes = {}, bases = {}, has = {} }
	for at, part in ipairs(asked.parts) do
		local before, after = asked.parts[at - 1], asked.parts[at + 1]
		local one = { at = at, before = before and before.kind, after = after and after.kind, value = part.value,
			typed = part.typed, code = part.code, sign = part.sign, is_sign_first = part.is_sign_first }
		if part.is_percent and asked.percent then return nil end
		if part.is_percent then asked.percent = one
		elseif part.kind == NUMBER then table.insert(asked.numbers, one)
		elseif part.kind == CODE then table.insert(asked.codes, one)
		elseif part.kind == BASE then
			one.base = part.value
			table.insert(asked.bases, one)
		else asked.has[part.kind] = true end
	end
	return asked
end

--- What one kind of question may hold.
--- @param holds table { numbers, fewest, codes, bases, percent }: as many numbers (from `fewest`)
---   and codes, at most so many bases, and a percentage that is there (true), is not (nil) or
---   may be ("maybe").
--- @param ... string The marks it may hold.
--- @return table shape For M.fits.
function M.shape(holds, ...)
	local numbers = holds.numbers or 0
	local shape = { numbers = numbers, fewest = holds.fewest or numbers, codes = holds.codes or 0, bases = holds.bases or 0,
		percent = holds.percent or false, marks = { [LINK] = true } }
	for _, kind in ipairs({ ... }) do shape.marks[kind] = true end
	return shape
end

--- Whether a question holds all a shape asks and nothing else.
function M.fits(asked, shape)
	local count = #asked.numbers
	if count > shape.numbers or count < shape.fewest or #asked.codes ~= shape.codes or #asked.bases > shape.bases then return false end
	if shape.percent ~= "maybe" and shape.percent ~= (asked.percent ~= nil) then return false end
	for kind in pairs(asked.has) do
		if not shape.marks[kind] then return false end
	end
	return true
end

--- The place of the first mark of a kind, and whether a word says that it is asked for.
function M.mark_at(asked, kind)
	for at, part in ipairs(asked.parts) do
		local before = asked.parts[at - 1]
		if part.kind == kind then return at, before ~= nil and (before.kind == LINK or before.kind == "to") end
	end
	return nil, false
end

--- Two numbers in the order the question gives them a part in.
--- @param kind string The mark before the one that goes second.
function M.in_order(numbers, kind)
	local first, second = numbers[1], numbers[2]
	if first.before == kind and second.before ~= kind then return second, first end
	return first, second
end

return M

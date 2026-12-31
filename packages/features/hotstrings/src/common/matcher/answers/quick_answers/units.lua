--- common/hotstrings/engine/matcher/answers/quick_answers/units.lua

--- ==============================================================================
--- MODULE: Quick Answer Units (shared)
--- DESCRIPTION:
--- « 10 km en miles = », « combien de cl dans une tasse = »: one quantity and the
--- unit it is asked in (quick_answers.lua). The units are data, units.json.
---
--- FEATURES & RATIONALE:
--- 1. The quantity is the number and the unit beside it, after it first: « 10 km
---    miles », « miles 10 km » and « combien de miles font 10 km » are one question.
---    The other unit is what is asked for, and it measures the same thing.
--- 2. « 5 ft 10 in cm », « 1 h 30 en min »: several quantities of one kind that
---    follow each other, each smaller than the one before, are added.
--- 3. Six significant digits: more than any of these is measured with. A whole
---    number keeps all of its own.
--- ==============================================================================

local M = {}

local Lexicon = require("hotstrings.engine.matcher.answers.quick_answers.lexicon")
local NUMBER, LINK, ONE, TIMES = Lexicon.KIND.NUMBER, Lexicon.KIND.LINK, Lexicon.KIND.ONE, Lexicon.KIND.TIMES

M.UNIT = "unit"
local UNIT = M.UNIT

local DIGITS = 6

-- How many significant digits an amount of money below one keeps.
local SMALL_DIGITS = 2

-- A name this short is a sign: its capitals say something.
local SIGN_BYTES = 3

-- Two temperatures that follow each other are not added.
local TEMPERATURE = "temperature"

-- « 1 h 30 »: what a number alone counts after a unit.
local UNDER = { hour = "minute" }

-- What an amount of money is measured in: euros.
local MONEY = "money"

--- The currencies as units of money, at the rates of one day.
--- @param data table currencies.json.
--- @param rates table rates.json: one euro is worth so many of each.
--- @return table data As units.json; a currency without a rate is left out.
function M.priced(data, rates)
	local units = {}
	for _, currency in ipairs(data.units) do
		local rate = rates.rates[currency.id]
		if rate then
			units[#units + 1] = { id = currency.id, dimension = MONEY, factor = 1 / rate, sign = currency.sign,
				digits = currency.digits, signs = currency.signs, names = currency.names,
				variant = currency.id .. ", " .. rates.source .. " " .. rates.day }
		end
	end
	return { units = units }
end

--- Which unit the data itself gives each name to, in one language.
local function owners(lexicon, data, code)
	local owner = {}
	for _, unit in ipairs(data.units) do
		for _, name in ipairs(unit.names and unit.names[code] or {}) do
			-- « Po » is a petabyte, and « po » stays an inch.
			if #name > SIGN_BYTES then owner[lexicon:key(name)] = unit.id end
		end
	end
	return owner
end

--- Puts the units and their names into the lexicon.
--- @param lexicon table
--- @param data table units.json.
--- @param languages table For each language to read, { code, names = languages/<code>.json }.
--- @return table units By id.
function M.install(lexicon, data, languages)
	local units, owner = {}, {}
	for _, language in ipairs(languages) do owner[language.code] = owners(lexicon, data, language.code) end
	for rank, unit in ipairs(data.units) do
		local entry = { kind = UNIT, id = unit.id, rank = rank }
		units[unit.id] = unit
		for _, sign in ipairs(unit.signs or {}) do lexicon:add(sign, entry, true) end
		for _, language in ipairs(languages) do
			for _, name in ipairs(unit.names and unit.names[language.code] or {}) do
				lexicon:add_name(name, entry, #name <= SIGN_BYTES, language.glued)
			end
			for _, name in ipairs(language.names[unit.id] or {}) do
				-- CLDR calls the American cup « tasse », and a French one holds 25 cL.
				local of = owner[language.code][lexicon:key(name)]
				if of == nil or of == unit.id then lexicon:add_name(name, entry, #name <= SIGN_BYTES, language.glued) end
			end
		end
	end
	return units
end

--- The items, the article that stands for 1 read as a number: « a mile in feet ».
--- @return table parts, number|nil first The place of the first number.
local function parts_of(items)
	local parts, first = {}, nil
	for _, item in ipairs(items) do
		local before = parts[#parts]
		if item.kind == TIMES and before and before.kind == NUMBER then
			-- « 2 millions », « 10k »: one number.
			parts[#parts] = { kind = NUMBER, value = before.value * item.value, tight = before.tight }
		else
			local is_number = item.kind == ONE or item.kind == TIMES
			parts[#parts + 1] = is_number and { kind = NUMBER, value = item.value or 1 } or item
			if first == nil and parts[#parts].kind == NUMBER then first = #parts end
		end
	end
	return parts, first
end

--- One number in the base of its unit.
local function base_of(value, unit)
	return value * unit.factor + (unit.offset or 0)
end

--- The quantity that follows another, « 10 in » after « 5 ft », « 30 » after « 1 h ».
--- @return table|nil unit, number length How many parts it holds.
local function next_quantity(parts, at, before, units)
	local named = parts[at + 1]
	local unit, length = named and named.kind == UNIT and units[named.id] or nil, 2
	if unit == nil or unit.dimension ~= before.dimension or unit.factor >= before.factor then
		unit, length = units[UNDER[before.id]], 1
	end
	-- « 1 h 90 » is no duration.
	if unit == nil or unit.offset or parts[at].value * unit.factor >= before.factor then return nil, 0 end
	return unit, length
end

--- Reads the quantities that follow each other from `at`.
--- @return table|nil quantity { base, unit, first, last, rank } In the base of the dimension.
local function quantity_at(parts, at, units)
	local before, number, after = parts[at - 1], parts[at], parts[at + 1]
	local is_first = before and before.kind == UNIT
	-- « $ 25 », « km 10 en miles », « $25 yen »: the unit written first.
	if not (after and after.kind == UNIT) or is_first and number.tight then
		if not is_first then return nil end
		local unit = units[before.id]
		return { base = base_of(number.value, unit), unit = unit, first = at - 1, last = at, rank = before.rank }
	end
	local unit = units[after.id]
	local sum = { base = base_of(number.value, unit), unit = unit, first = at, last = at + 1, rank = after.rank }
	local previous = unit
	while parts[sum.last + 1] and parts[sum.last + 1].kind == NUMBER do
		local more = parts[sum.last + 1].value
		local under, length = next_quantity(parts, sum.last + 1, previous, units)
		if under == nil or previous.dimension == TEMPERATURE then return nil end
		sum.base, sum.last, previous = sum.base + more * under.factor, sum.last + length, under
	end
	return sum
end

--- What the items ask.
--- @return table|nil meaning { id, base, from, to, rank }.
function M.meaning(items, units)
	local parts, first = parts_of(items)
	local quantity = first and quantity_at(parts, first, units)
	if quantity == nil then return nil end
	local target = nil
	for index, part in ipairs(parts) do
		if index < quantity.first or index > quantity.last then
			if part.kind == UNIT and target == nil then target = part
			elseif part.kind ~= LINK then return nil end
		end
	end
	local unit = target and units[target.id]
	if unit == nil or unit.dimension ~= quantity.unit.dimension or unit.id == quantity.unit.id then return nil end
	return { id = quantity.base .. " " .. quantity.unit.id .. " " .. unit.id,
		base = quantity.base, from = quantity.unit, to = unit, rank = quantity.rank + target.rank }
end

--- The value asked for, rounded.
--- @return number|nil value, number places How many decimals it is written with.
function M.answer(meaning)
	local value = (meaning.base - (meaning.to.offset or 0)) / meaning.to.factor
	local digits = meaning.to.digits
	if value == 0 then return 0, digits or 0 end
	local magnitude = math.floor(math.log(math.abs(value)) / math.log(10)) + 1
	if digits then
		-- An amount below one keeps its first digits: 100 IDR are 0.005 EUR.
		return value, magnitude > 0 and digits or math.max(digits, SMALL_DIGITS - magnitude)
	end
	return value, math.max(0, DIGITS - magnitude)
end

-- What the other ports read in words.json; a test holds the two together.
M.RULE = { digits = DIGITS, small_digits = SMALL_DIGITS, sign_bytes = SIGN_BYTES }

return M

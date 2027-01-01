--- common/hotstrings/engine/matcher/answers/quick_answers/date_parts.lua

--- ==============================================================================
--- MODULE: Parts Of A Date Question (shared)
--- DESCRIPTION:
--- Joins what quick_answers/lexicon.lua found into days, lengths of time and words
--- that say what is asked (dates.lua): « 25 », « décembre » and « 2027 » are one day.
---
--- FEATURES & RATIONALE:
--- 1. What belongs together stands together, in any order: « 25 décembre »,
---    « December 25 », « 2027年12月25日 ». The rest of the question is free.
--- 2. A number, a month or a « prochain » left alone says nothing anyone can be sure
---    of, and the question has no answer.
--- ==============================================================================

local M = {}

local Civil = require("core.timing.engine.civil")
local Lexicon = require("hotstrings.engine.matcher.answers.quick_answers.lexicon")
local Days = require("hotstrings.engine.matcher.answers.quick_answers.date_days")

local NUMBER = Lexicon.KIND.NUMBER

-- What an item is, beside the numbers and the marks of date_words.json.
M.KIND = { MONTH = "month", WEEKDAY = "weekday", DAY = "relative", NAMED = "named", UNIT = "unit", SPAN = "span", SHIFT = "shift" }
local KIND = M.KIND

local LONGEST_MONTH, MONTHS = 31, 12
local WEEK = "week"

-- What reads the items one after the other.
local Reader = {}
Reader.__index = Reader

function Reader:item(ahead) return self.items[self.at + (ahead or 0)] end

function Reader:kind(ahead)
	local item = self:item(ahead)
	return item and item.kind
end

--- The whole number at a place, when it is one and no larger than `most`.
function Reader:whole(ahead, most)
	local item = self:item(ahead)
	if item == nil or item.kind ~= NUMBER or item.date or item.value % 1 ~= 0 or item.value < 0 then return nil end
	return item.value <= most and item.value or nil
end

--- The year at the cursor, moved past it: « 2027 », never « 27 ».
function Reader:take_year()
	local year = self:whole(0, math.huge)
	if year == nil or year < self.rule.shortest_year or year >= 10 * self.rule.shortest_year then return nil end
	self.at = self.at + (self:kind(1) == "year_signs" and 2 or 1)
	return year
end

--- Keeps a day, and moves past `length` items.
function Reader:keep_day(day, length)
	self.at = self.at + length
	self.parts.days[#self.parts.days + 1] = day
	self.last = day
	return true
end

--- « 25/12/2027 »: the day first where the language puts it so, or where it can only be.
--- @return boolean
function Reader:typed_date()
	local numbers = self:item().date
	local first, second, year = numbers[1], numbers[2], numbers[3]
	if numbers.is_year_first then
		return self:keep_day({ year = first, month = second, day = year, is_read = true }, 1)
	end
	local is_day_first = self.is_day_first
	if is_day_first and second > MONTHS or not is_day_first and first > MONTHS then is_day_first = not is_day_first end
	return self:keep_day({
		year = year and Days.full_year(year, self.this_year, self.rule.coming_years),
		month = is_day_first and second or first,
		day = is_day_first and first or second,
		is_read = true,
	}, 1)
end

--- « 2027年12月25日 », « 12月25日 ».
--- @return boolean|nil
function Reader:signed_date()
	local ahead = self:kind(1) == "year_signs" and 2 or 0
	local year = ahead > 0 and self:whole(0, math.huge) or nil
	local month, day = self:whole(ahead, MONTHS), self:whole(ahead + 2, LONGEST_MONTH)
	if not (month and day and self:kind(ahead + 1) == "month_signs") then return nil end
	return self:keep_day({ year = year, month = month, day = day }, ahead + (self:kind(ahead + 3) == "day_signs" and 4 or 3))
end

--- « 25 décembre 2027 », « December 25 », « 25 December ».
--- @return boolean|nil
function Reader:named_month()
	local is_month_first = self:kind() == KIND.MONTH
	local day = self:whole(is_month_first and 1 or 0, LONGEST_MONTH)
	local month = self:item(is_month_first and 0 or 1)
	if not (day and month and month.kind == KIND.MONTH) then return nil end
	self.at = self.at + 2
	return self:keep_day({ month = month.value, day = day, year = self:take_year() }, 0)
end

--- Keeps a length of time with the sign before it.
function Reader:keep_span(count, unit, length)
	self.at = self.at + length
	table.insert(self.parts.spans, { count = count, unit = unit, sign = self.sign })
	self.sign = nil
	return true
end

--- The date at the cursor, however it is written.
function Reader:date()
	local item = self:item()
	if item and item.date then return self:typed_date() end
	return self:signed_date() or self:named_month()
end

--- « 2027年12月25日 土曜日 »: the day of the week of the date before it.
function Reader:is_said_of_last(weekday)
	local last = self.last
	if not (last and last.month) or last.weekday_said then return false end
	last.weekday_said, self.at = weekday, self.at + 1
	return true
end

function Reader:number()
	if self:date() then return true end
	local unit = self:item(1)
	local count = unit and unit.kind == KIND.UNIT and self:whole(0, self.rule.most)
	return count and self:keep_span(count, unit.value, 2) or false
end

--- « lundi », « lundi prochain », « next Monday », « Monday December 25 ».
function Reader:weekday()
	local item = self:item()
	local shift, length = item.shift, 1
	if shift == nil and self:kind(1) == KIND.SHIFT then shift, length = self:item(1).value, 2 end
	if shift == nil and self:is_said_of_last(item.value) then return true end
	self.at = self.at + length
	if shift == nil and self:date() then
		self.last.weekday_said = item.value
		return true
	end
	return self:keep_day({ weekday = item.value, shift = shift, is_in_week = item.is_in_week }, 0)
end

--- « prochain » before or after what it is about.
function Reader:shift()
	local shift, next_kind = self:item().value, self:kind(1)
	if next_kind == KIND.WEEKDAY and self:item(1).shift == nil then
		return self:keep_day({ weekday = self:item(1).value, shift = shift }, 2)
	end
	if next_kind == KIND.NAMED then
		return self:keep_day({ month = self:item(1).month, day = self:item(1).day, shift = shift }, 2)
	end
	if next_kind == KIND.UNIT and self:item(1).value == WEEK then return self:whole_week(shift, 2) end
	return false
end

--- « la semaine prochaine »: no day, but a week that has a number.
function Reader:whole_week(shift, length)
	self.parts.weeks, self.at = shift, self.at + length
	return true
end

function Reader:unit()
	local unit = self:item().value
	if unit == WEEK and self:kind(1) == KIND.SHIFT then return self:whole_week(self:item(1).value, 2) end
	if self.parts.unit and self.parts.unit ~= unit then return false end
	self.parts.unit, self.at = unit, self.at + 1
	return true
end

function Reader:named()
	local item = self:item()
	self.at = self.at + 1
	local shift = nil
	if self:kind() == KIND.SHIFT then shift, self.at = self:item().value, self.at + 1 end
	return self:keep_day({ month = item.month, day = item.day, shift = shift, year = shift == nil and self:take_year() or nil }, 0)
end

local READERS = {
	[NUMBER] = Reader.number,
	[KIND.MONTH] = function(self) return self:named_month() or false end,
	[KIND.WEEKDAY] = Reader.weekday,
	[KIND.DAY] = function(self) return self:keep_day({ relative = self:item().value }, 1) end,
	[KIND.NAMED] = Reader.named,
	[KIND.UNIT] = Reader.unit,
	[KIND.SPAN] = function(self) return self:keep_span(self:item().count, self:item().value, 1) end,
	[KIND.SHIFT] = Reader.shift,
}

--- The parts of a question.
--- @param items table Of lexicon.lua.
--- @param rule table Of date_words.json.
--- @param today number
--- @param is_day_first boolean Whether « 3/4 » is April 3.
--- @return table|nil parts { days, spans, unit, weeks, marks }; nil when one is no part of one.
function M.read(items, rule, today, is_day_first)
	local parts = { days = {}, spans = {}, marks = {} }
	local reader = setmetatable({ items = items, at = 1, parts = parts, rule = rule, is_day_first = is_day_first,
		this_year = (Civil.civil_from_days(today)) }, Reader)
	while items[reader.at] do
		local kind = reader:kind()
		local read = READERS[kind]
		if read then
			if not read(reader) then return nil end
			if kind ~= KIND.SPAN and kind ~= NUMBER then reader.sign = nil end
		else
			if kind == "plus" or kind == "minus" then reader.sign = kind end
			parts.marks[kind], reader.at, reader.last = true, reader.at + 1, nil
			-- « numéro de la semaine prochaine »
			if kind == "week" and reader:kind() == KIND.SHIFT then reader:whole_week(reader:item().value, 1) end
		end
	end
	return parts
end

return M

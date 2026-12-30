--- common/dictionary/engine/words/data/counted_words.lua

--- ==============================================================================
--- MODULE: Words In Context, What The Statistics Counted (Shared)
--- DESCRIPTION:
--- The words the typing statistics of this computer counted, for the endings of
--- a word only: a correction never looks at them, or a mistake made often would
--- become right.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is stored: the driver reads the statistics one day at a time and
---    hands each day over. It asks which days to read, so a host that starts
---    again is given every day again.
--- 2. The newest day grows while it is read: only what was added to it is
---    counted. A day that lost words, or that is gone, was erased by the user:
---    everything is forgotten, then read again.
--- 3. The statistics keep no sentence: the capital of a word that started one is
---    still there. The writing met most is the one offered, so « bonjour » stays
---    small and « Zoé » is a name.
--- ==============================================================================

local Letters = require("dictionary.engine.words.data.letters")
local UserWords = require("dictionary.engine.words.user_words")
local Text = require("dictionary.engine.words.text")

local M = {}
local Counted = {}
Counted.__index = Counted

--- The writings that compete, the first one kept when two were met as often.
local SHAPES = { Letters.LOWER, Letters.TITLE, Letters.UPPER }

--- @param letters table Letters.
--- @param rules table Rules.
--- @return table
function M.new(letters, rules)
	local self = setmetatable({ letters = letters }, Counted)
	self.max_entries = rules:number("learning.max_entries")
	self.max_length = rules:number("learning.max_word_length")
	self:clear()
	return self
end

--- Forgets everything.
function Counted:clear()
	self.words, self.word_count = {}, 0
	-- The days counted, and the newest of them with what it held.
	self.known, self.newest, self.held = {}, nil, {}
end

--- Whether a day already counted was erased since: the oldest ones only leave the days asked.
local function lost_a_day(self, days, present)
	for day in pairs(self.known) do
		if #days == 0 or (not present[day] and day > days[#days]) then return true end
	end
	return false
end

--- The days to read among those that hold words: the newest one counted, which went on, then those never read.
--- @param days table « YYYY-MM-DD », the newest first.
--- @return table days In the order to read them.
function Counted:days_to_read(days)
	local present = {}
	for _, day in ipairs(days) do present[day] = true end
	if lost_a_day(self, days, present) then self:clear() end
	local wanted = {}
	if self.newest ~= nil and present[self.newest] then wanted[1] = self.newest end
	for _, day in ipairs(days) do
		if not self.known[day] then wanted[#wanted + 1] = day end
	end
	return wanted
end

local function count(self, token, times)
	local lower = self.letters:to_lower(token)
	if lower == nil or lower == "" or Text.length(lower) > self.max_length then return end
	local shape = self.letters:shape(token)
	-- « iPhone » or a code: no writing of it can be told from its letters.
	if shape == Letters.MIXED then return end
	local entry = self.words[lower]
	if entry == nil then
		entry = { word = lower, fold = self.letters:fold(lower), times = 0, shapes = {} }
		self.words[lower] = entry
		self.word_count = self.word_count + 1
	end
	entry.times = entry.times + times
	entry.shapes[shape] = (entry.shapes[shape] or 0) + times
end

--- Keeps the most typed words when there are too many.
local function trim(self)
	if self.word_count <= self.max_entries then return end
	local entries = {}
	for _, entry in pairs(self.words) do entries[#entries + 1] = entry end
	table.sort(entries, function(a, b)
		if a.times ~= b.times then return a.times > b.times end
		return Text.less(a.word, b.word)
	end)
	for index = self.max_entries + 1, #entries do self.words[entries[index].word] = nil end
	self.word_count = self.max_entries
end

--- Counts one day that days_to_read() asked.
--- @param day string « YYYY-MM-DD ».
--- @param rows table { { token, times }, … }, each token once.
--- @return boolean kept False when the day lost words since it was read: everything is to read again.
function Counted:add_day(day, rows)
	local before = day == self.newest and self.held or {}
	if self.known[day] and day ~= self.newest then error("a day counted twice: " .. day, 2) end
	for _, row in ipairs(rows) do
		if row[2] < (before[row[1]] or 0) then
			self:clear()
			return false
		end
	end
	local held = {}
	for _, row in ipairs(rows) do
		local token, times = row[1], row[2]
		held[token] = times
		local added = times - (before[token] or 0)
		if added > 0 then count(self, token, added) end
	end
	self.known[day] = true
	if self.newest == nil or day >= self.newest then self.newest, self.held = day, held end
	trim(self)
	return true
end

--- The writing of a word met most.
local function shape_of(entry)
	local best = nil
	for _, shape in ipairs(SHAPES) do
		if (entry.shapes[shape] or 0) > (best and entry.shapes[best] or 0) then best = shape end
	end
	return best
end

--- The words that start with a folded prefix, typed often enough to be offered.
--- @param prefix string
--- @param min_times integer How many times a word is typed before it is offered; the user's choice.
--- @return table { { word, shown, extra = what its use adds (UserWords) }, … }, in no order
function Counted:starting_with(prefix, min_times)
	local out = {}
	if prefix == "" then return out end
	for word, entry in pairs(self.words) do
		if entry.times >= min_times and entry.fold:sub(1, #prefix) == prefix then
			out[#out + 1] = { word = word, shown = self.letters:write(word, shape_of(entry)),
				extra = UserWords.extra_for(entry.times, min_times) }
		end
	end
	return out
end

return M

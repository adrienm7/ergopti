--- common/dictionary/engine/words/context.lua

--- ==============================================================================
--- MODULE: Words In Context, What Stands Before The Cursor (Shared)
--- DESCRIPTION:
--- The word being typed and the two before it (Context.java): a text is read
--- the way build-word-context.cjs read the sentences, one UTF-16 code unit at a
--- time as Java does, so that a sign outside the first 65,536 code points is
--- two units here too.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")
local Classes = require("dictionary.engine.words.data.unicode_classes")
local Letters = require("dictionary.engine.words.data.letters")

local M = {}
local Context = {}
Context.__index = Context

--- The start of a sentence.
M.START = "^"
--- A number, a quote or a bracket: nothing to rank from.
M.BREAK = "#"

local APOSTROPHE = Letters.APOSTROPHE
local APOSTROPHE_UNIT = 0x2019
local STRAIGHT_UNIT = 0x27
local floor = math.floor




-- ===================================
-- ===================================
-- ======= 1/ Unicode classes ========
-- ===================================
-- ===================================

--- Whether a code unit falls in one of the ranges, first and last one after the other.
local function within(ranges, unit)
	local low, high = 1, #ranges / 2
	while low <= high do
		local middle = floor((low + high) / 2)
		local first, last = ranges[2 * middle - 1], ranges[2 * middle]
		if unit < first then high = middle - 1
		elseif unit > last then low = middle + 1
		else return true end
	end
	return false
end

local letter_cache = {}

--- Java's Character.isLetter for one code unit.
--- @param unit integer
--- @return boolean
function M.is_letter(unit)
	local known = letter_cache[unit]
	if known == nil then
		known = within(Classes.letters, unit)
		letter_cache[unit] = known
	end
	return known
end

--- Java's Character.isDigit.
function M.is_digit(unit)
	return within(Classes.digits, unit)
end

--- Java's Character.isWhitespace.
function M.is_whitespace(unit)
	return within(Classes.spaces, unit)
end

--- Java's Character.isLetterOrDigit.
local function is_letter_or_digit(unit)
	return M.is_letter(unit) or M.is_digit(unit)
end

local is_letter = M.is_letter

local function is_in_word(unit)
	return is_letter(unit) or unit == STRAIGHT_UNIT or unit == APOSTROPHE_UNIT
end

local function unit_set(text)
	local out = {}
	for _, unit in ipairs(Text.units(text)) do out[unit] = true end
	return out
end

local SENTENCE_ENDS = unit_set(".!?…:;\n")
local BREAKS = unit_set(",()«»\"“”–—")
--- What a word takes a capital after, as Shift does, and the signs that the capital goes through.
local CAPITAL_AFTER = unit_set("!?\n")
local CROSSED = unit_set("\"'’‘“”„‚‹›«»()[]{}¿¡")
local DOT = 0x2E
local ELLIPSIS = 0x2026
local COLON = 0x3A
local FRENCH_QUOTE = 0xAB
local NO_BREAK = { [0xA0] = true, [0x202F] = true }




-- ===================================
-- ===================================
-- ======= 2/ Reading a text =========
-- ===================================
-- ===================================

--- A place in a text.
--- @param third string The word before the first one, in lower case; empty when unknown.
--- @param first string The word before the previous one, in lower case; empty when unknown.
--- @param second string The previous word, in lower case, START or BREAK.
--- @param typed string The letters of the word being typed, as typed; empty after a space.
--- @param earlier table|nil The words of the text before, in lower case, the last one last.
--- @param cut integer|nil How many of these stand before the current stretch of words.
--- @param opening string|nil The mark that opened that stretch.
--- @param capital boolean|nil Whether the next word takes a capital; no by default.
--- @return table
function M.new(third, first, second, typed, earlier, cut, opening, capital)
	return setmetatable({ third = third, first = first, second = second, typed = typed, earlier = earlier or {},
		cut = cut or 0, opening = opening or second, capital = capital or false }, Context)
end

--- The older word counts only beside a real previous word.
local function known(older, previous)
	if previous == M.START or previous == M.BREAK then return "" end
	return older
end

local function at(read, typed)
	local first = known(read.older, read.previous)
	return M.new(first == "" and "" or known(read.oldest, first), first, read.previous, typed, read.earlier, read.cut,
		read.opening, read.capital)
end

local function lower_unit(unit)
	if unit >= 65 and unit <= 90 then return unit + 32 end
	return unit
end

--- Whether the dot at a place (from 0) only shortens what stands before it.
local function is_shortened(units, dot, shortened)
	for _, head in ipairs(shortened) do
		local head_units = Text.units(head)
		local start = dot - #head_units
		local is_whole = start == 0 or (start > 0 and not is_letter_or_digit(units[start]))
		if is_whole and start >= 0 then
			local same = true
			for k = 1, #head_units do
				if lower_unit(units[start + k]) ~= lower_unit(head_units[k]) then
					same = false
					break
				end
			end
			if same then return true end
		end
	end
	return false
end

local function contains(list, value)
	for i = 1, #list do
		if list[i] == value then return true end
	end
	return false
end

--- Reads the word that starts at a code unit (from 0): what stands before its apostrophes as words of their own,
--- then the rest. Changes the words read so far in place.
--- @return integer, string Where the word ends, and the rest of it, as typed.
local function read_word(units, i, read, elisions, letters)
	local stop = i
	while stop < #units and is_in_word(units[stop + 1]) do stop = stop + 1 end
	local word = Text.from_units(units, i + 1, stop):gsub("'", APOSTROPHE)
	local mark = word:find(APOSTROPHE, 1, true)
	while mark and mark > 1 do
		local head = letters:to_lower(word:sub(1, mark - 1))
		if not head or not contains(elisions, head) then break end
		read.oldest, read.older, read.previous = read.older, read.previous, head .. APOSTROPHE
		read.earlier[#read.earlier + 1] = read.previous
		read.capital = false
		word = word:sub(mark + #APOSTROPHE)
		mark = word:find(APOSTROPHE, 1, true)
	end
	return stop, word
end

--- Opens a stretch of words after a mark.
local function open_after(read, mark)
	read.opening, read.cut = mark, #read.earlier
end

local function is_space(unit)
	return M.is_whitespace(unit) or NO_BREAK[unit] or false
end

--- Whether the sign before a place (from 0), spaces aside, is a colon.
local function follows_colon(units, at)
	while at > 0 and is_space(units[at]) do at = at - 1 end
	return units[at] == COLON
end

--- Whether a word takes a capital after the sign at a place (from 0). Spaces and the signs of CROSSED
--- change nothing; a French quote after « : » opens a sentence.
local function is_capital_after(units, i, read, shortened)
	local c = units[i + 1]
	if c == DOT then
		return not (i >= 2 and units[i] == DOT and units[i - 1] == DOT) and not is_shortened(units, i, shortened)
	end
	if CAPITAL_AFTER[c] then return true end
	if c == FRENCH_QUOTE then return read.capital or follows_colon(units, i) end
	return read.capital and (is_space(c) or CROSSED[c] or false)
end

--- Reads a sign: the end of a sentence, or what cuts it.
local function read_sign(units, i, read, shortened)
	local c = units[i + 1]
	if SENTENCE_ENDS[c] then
		read.older = ""
		read.previous = M.START
		if c == DOT and is_shortened(units, i, shortened) then read.previous = M.BREAK end
		-- « comme… nous a dit »: what follows an ellipsis may go on with the sentence.
		local is_ellipsis = c == ELLIPSIS or (i > 0 and units[i] == DOT)
		open_after(read, is_ellipsis and M.BREAK or read.previous)
	elseif M.is_digit(c) or BREAKS[c] then
		read.older = ""
		read.previous = M.BREAK
		open_after(read, M.BREAK)
	end
end

--- Reads the text before the cursor; its last hundred characters are enough.
--- @param before string
--- @param elisions table What stands before an apostrophe as a word of its own.
--- @param shortened table What a dot shortens, in lower case and without its last dot.
--- @param letters table Letters.
--- @return table
function M.of(before, elisions, shortened, letters)
	local units = Text.units(before)
	local length = #units
	local read = {
		earlier = {}, oldest = "", older = "", previous = M.START, opening = M.START, cut = 0, capital = true
	}
	local i = 0
	while i < length do
		if is_letter(units[i + 1]) then
			local stop, word = read_word(units, i, read, elisions, letters)
			i = stop
			if stop == length then return at(read, word) end
			read.capital = false
			if word ~= "" then
				local lower = letters:to_lower(word)
				read.oldest, read.older, read.previous = read.older, read.previous, lower or M.BREAK
				if lower then read.earlier[#read.earlier + 1] = lower else open_after(read, M.BREAK) end
			end
		else
			read_sign(units, i, read, shortened)
			read.capital = is_capital_after(units, i, read, shortened)
			i = i + 1
		end
	end
	return at(read, "")
end




-- ===================================
-- ===================================
-- ======= 3/ Places nearby ==========
-- ===================================
-- ===================================

--- A word before the typed one, 0 for the previous one: START or BREAK where the stretch of words begins, « » beyond it.
--- @param place integer
--- @return string
function Context:back(place)
	local count = #self.earlier
	if count == 0 then
		if place == 0 then return self.second elseif place == 1 then return self.first end
		return place == 2 and self.third or ""
	end
	local index = count - place
	if index > self.cut then return self.earlier[index] end
	return index == self.cut and self.opening or ""
end

--- The stretch of words before the typed one, as a next-word model reads it: where it starts (START, or BREAK
--- when the text before is not known), then its words, the last one last.
--- @return table
function Context:stretch()
	local back, place = {}, 0
	while true do
		local word = self:back(place)
		if word == M.START or word == M.BREAK or word == "" then
			back[#back + 1] = word == "" and M.BREAK or word
			break
		end
		back[#back + 1] = word
		place = place + 1
	end
	local out = {}
	for i = #back, 1, -1 do out[#out + 1] = back[i] end
	return out
end

--- The context of the previous word, for another one in its place; what stood further away is forgotten.
function Context:of_previous()
	return M.new("", self.third, self.first == "" and M.BREAK or self.first, "", {})
end

--- Whether the next word starts a sentence.
function Context:starts_sentence()
	return self.second == M.START
end

--- Whether the next word takes a capital: not each start does, « : » and « … » are followed by small letters.
function Context:takes_capital()
	return self.capital
end

--- A key that tells two places apart for what the words before say.
function Context:key()
	return self.first .. "\0" .. self.second .. "\0" .. table.concat(self.earlier, "\1")
end

return M

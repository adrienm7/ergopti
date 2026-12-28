--- _shared/dictionary/engine/words/context.lua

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
local DOT = 0x2E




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
--- @return table
function M.new(third, first, second, typed, earlier)
	return setmetatable({ third = third, first = first, second = second, typed = typed, earlier = earlier or {} },
		Context)
end

--- The older word counts only beside a real previous word.
local function known(older, previous)
	if previous == M.START or previous == M.BREAK then return "" end
	return older
end

local function at(oldest, older, previous, typed, earlier)
	local first = known(older, previous)
	return M.new(first == "" and "" or known(oldest, first), first, previous, typed, earlier)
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
		word = word:sub(mark + #APOSTROPHE)
		mark = word:find(APOSTROPHE, 1, true)
	end
	return stop, word
end

--- Reads a sign: the end of a sentence, or what cuts it.
local function read_sign(units, i, read, shortened)
	local c = units[i + 1]
	if SENTENCE_ENDS[c] then
		read.older = ""
		read.previous = M.START
		if c == DOT and is_shortened(units, i, shortened) then read.previous = M.BREAK end
	elseif M.is_digit(c) or BREAKS[c] then
		read.older = ""
		read.previous = M.BREAK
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
	local read = { earlier = {}, oldest = "", older = "", previous = M.START }
	local i = 0
	while i < length do
		if is_letter(units[i + 1]) then
			local stop, word = read_word(units, i, read, elisions, letters)
			i = stop
			if stop == length then return at(read.oldest, read.older, read.previous, word, read.earlier) end
			if word ~= "" then
				local lower = letters:to_lower(word)
				read.oldest, read.older, read.previous = read.older, read.previous, lower or M.BREAK
				if lower then read.earlier[#read.earlier + 1] = lower end
			end
		else
			read_sign(units, i, read, shortened)
			i = i + 1
		end
	end
	return at(read.oldest, read.older, read.previous, "", read.earlier)
end




-- ===================================
-- ===================================
-- ======= 3/ Places nearby ==========
-- ===================================
-- ===================================

--- The same place in the text with other letters typed.
function Context:typing(letters)
	return M.new(self.third, self.first, self.second, letters, self.earlier)
end

--- The context of the previous word, for another one in its place; what stood further away is forgotten.
function Context:of_previous()
	return M.new("", self.third, self.first == "" and M.BREAK or self.first, "", {})
end

--- Whether the next word starts a sentence.
function Context:starts_sentence()
	return self.second == M.START
end

--- A key that tells two places apart for what the words before say.
function Context:key()
	return self.first .. "\0" .. self.second .. "\0" .. table.concat(self.earlier, "\1")
end

return M

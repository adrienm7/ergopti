--- _shared/dictionary/engine/words/data/letters.lua

--- ==============================================================================
--- MODULE: Words In Context, Letters (Shared)
--- DESCRIPTION:
--- The letters a word may hold, with their capital and their unaccented form
--- (charset.txt, the source every driver reads): Letters.java in Lua.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")

local M = {}
local Letters = {}
Letters.__index = Letters

--- The typographic apostrophe every word is written with.
M.APOSTROPHE = "\u{2019}"
local APOSTROPHE = M.APOSTROPHE
local STRAIGHT = "'"

--- How a word is written.
M.LOWER = "lower"
M.TITLE = "title"
M.UPPER = "upper"
M.MIXED = "mixed"

local chars = Text.chars




-- ===================================
-- ===================================
-- ======= 1/ Reading ================
-- ===================================
-- ===================================

--- Reads charset.txt.
--- @param text string The content of charset.txt.
--- @return table
function M.new(text)
	local self = setmetatable({ upper = {}, lower = {}, base = {}, index = {}, list = {} }, Letters)
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		if line ~= "" and line:sub(1, 1) ~= "#" then
			local small, capital, plain = line:match("^(%S+) (%S+) (%S+)$")
			if not small or Text.length(small) ~= 1 or Text.length(capital) ~= 1 then
				error("charset.txt: malformed line « " .. line .. " »", 2)
			end
			self.upper[small] = capital
			self.lower[capital] = small
			self.base[small] = plain
			self.index[small] = #self.list
			self.list[#self.list + 1] = small
		end
	end
	self.all = table.concat(self.list)
	return self
end




-- ===================================
-- ===================================
-- ======= 2/ Questions ==============
-- ===================================
-- ===================================

--- The place of a lower-case letter in all, from 0, or -1.
function Letters:index_of(letter)
	return self.index[letter] or -1
end

--- The word in lower case, or nil when it holds something else than letters and apostrophes.
--- @param word string
--- @return string|nil
function Letters:to_lower(word)
	local base, lower = self.base, self.lower
	local out = nil
	local list = chars(word)
	for i = 1, #list do
		local c = list[i]
		local small
		if c == STRAIGHT or c == APOSTROPHE then small = APOSTROPHE
		elseif base[c] then small = c
		else small = lower[c] end
		if not small then return nil end
		if not out and small ~= c then
			out = {}
			for k = 1, i - 1 do out[k] = list[k] end
		end
		if out then out[i] = small end
	end
	return out and table.concat(out) or word
end

--- A lower-case word without its accents and apostrophes.
--- @param word string
--- @return string
function Letters:fold(word)
	if not word:find("[^a-z]") then return word end
	local base = self.base
	local out = {}
	local n = 0
	for c in word:gmatch("[^\128-\191][\128-\191]*") do
		local plain = base[c]
		if plain then
			n = n + 1
			out[n] = plain
		end
	end
	return table.concat(out)
end

--- Whether two lower-case letters differ by their accent only.
function Letters:same_base(a, b)
	local plain = self.base[a]
	return plain ~= nil and plain == self.base[b]
end

--- Whether a lower-case letter carries an accent.
function Letters:is_accented(letter)
	local plain = self.base[letter]
	return plain ~= nil and plain ~= letter
end

--- Whether a lower-case word holds an accented letter.
function Letters:has_accent(word)
	if not word:find("[\128-\255]") then return false end
	for c in word:gmatch("[^\128-\191][\128-\191]*") do
		if self:is_accented(c) then return true end
	end
	return false
end

--- How a word is written. A single capital is a first capital.
--- @param word string
--- @return string M.LOWER, M.TITLE, M.UPPER or M.MIXED
function Letters:shape(word)
	local lower, base = self.lower, self.base
	local capitals, count = 0, 0
	local first_capital = false
	local i = 0
	for c in word:gmatch("[^\128-\191][\128-\191]*") do
		i = i + 1
		local is_capital = lower[c] ~= nil
		if is_capital then
			capitals = capitals + 1
			if i == 1 then first_capital = true end
		end
		if is_capital or base[c] then count = count + 1 end
	end
	if capitals == 0 then return M.LOWER end
	if capitals == 1 and first_capital then return M.TITLE end
	return capitals == count and M.UPPER or M.MIXED
end

--- Writes a word the way another was typed; a word that has its own capitals keeps them.
--- @param word string
--- @param shape string
--- @return string
function Letters:write(word, shape)
	local upper = self.upper
	if shape == M.UPPER then
		local out = {}
		local n = 0
		for c in word:gmatch("[^\128-\191][\128-\191]*") do
			n = n + 1
			out[n] = upper[c] or c
		end
		return table.concat(out)
	end
	if shape ~= M.TITLE or word == "" then return word end
	local first = word:match("^[^\128-\191][\128-\191]*")
	return (upper[first] or first) .. word:sub(#first + 1)
end

return M

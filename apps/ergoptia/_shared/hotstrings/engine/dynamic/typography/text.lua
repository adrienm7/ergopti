--- _shared/hotstrings/engine/dynamic/typography/text.lua

--- ==============================================================================
--- MODULE: Typography Text (shared)
--- DESCRIPTION:
--- The characters and words the typography rules read (typography/rules.lua):
--- a text is an array of its characters and their count. `self` is the engine
--- of typography/init.lua, whose compiled data says what a letter, a space or a
--- mark of code is.
--- ==============================================================================

local M = {}

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

M.LINE_BREAKS = { ["\n"] = true, ["\r"] = true }




-- ======================================
-- ======================================
-- ======= 1/ Characters ================
-- ======================================
-- ======================================

--- Splits a text into its characters.
function M.split(text)
	local chars, count = {}, 0
	for char in text:gmatch(CODEPOINT) do
		count = count + 1
		chars[count] = char
	end
	return chars, count
end

--- Whether a key typed exactly one character; a layout key may type « NNBSP? ».
function M.is_single(char)
	return char:find("^" .. CODEPOINT .. "$") ~= nil
end

--- The set of the characters of a text.
function M.set_of(text)
	local set = {}
	for char in text:gmatch(CODEPOINT) do set[char] = true end
	return set
end

--- Whether a character is an ASCII digit.
function M.is_digit(char)
	return char ~= nil and #char == 1 and char >= "0" and char <= "9"
end

--- The code point of one character.
local function code_of(char)
	local lead = char:byte(1)
	if lead < 0x80 then return lead end
	local code = lead < 0xE0 and lead - 0xC0 or lead < 0xF0 and lead - 0xE0 or lead - 0xF0
	for index = 2, #char do code = code * 64 + char:byte(index) - 0x80 end
	return code
end

--- Whether a character is a letter of the data's ranges.
function M.is_letter(self, char)
	if char == nil then return false end
	local cache = self.rules.letters
	local known = cache[char]
	if known ~= nil then return known end
	local code, found = code_of(char), false
	for _, range in ipairs(self.rules.data.letters) do
		if code >= range[1] and code <= range[2] then found = true end
	end
	cache[char] = found
	return found
end

--- Whether a character can end a name: a letter, a digit or an underscore.
function M.ends_name(self, char)
	return M.is_letter(self, char) or M.is_digit(char) or char == "_"
end




-- ======================================
-- ======================================
-- ======= 2/ Words and lines ===========
-- ======================================
-- ======================================

--- Where the letters that end at `last` start.
function M.letters_start(self, chars, last)
	local first = last + 1
	while first > 1 and M.is_letter(self, chars[first - 1]) do first = first - 1 end
	return first
end

--- Where the word that ends at `last` starts; every space, no-break ones
--- included, separates words.
function M.word_start(self, chars, last)
	local first = last + 1
	while first > 1 do
		local char = chars[first - 1]
		if char == " " or char == "\t" or M.LINE_BREAKS[char] or self.rules.no_break[char] then break end
		first = first - 1
	end
	return first
end

--- Whether the word chars[first..last] is a path, an address, a file name or
--- an identifier.
function M.is_code_word(self, chars, first, last)
	for index = first, last do
		local char = chars[index]
		if self.rules.code.word_chars[char] then return true end
		if index > first then
			if char == "(" and M.ends_name(self, chars[index - 1]) then return true end
			if char == "." and index < last and M.ends_name(self, chars[index - 1])
				and M.ends_name(self, chars[index + 1]) then
				return true
			end
		end
	end
	return false
end

--- Where the line that ends at `last` starts.
function M.line_start(chars, last)
	local first = last + 1
	while first > 1 and not M.LINE_BREAKS[chars[first - 1]] do first = first - 1 end
	return first
end

--- Whether the text reached the length where its beginning is no longer seen.
function M.is_truncated(self, count)
	return count >= self.rules.data.context_chars
end

--- What a quote can follow, once the quotes of the language stand on their own
--- side: “ opens in English and closes in German. A mark that does both closes.
--- @param rules table The compiled data.
--- @param profile table The language.
--- @return table before_opening, table before_closing Sets of characters.
function M.quote_sides(rules, profile)
	local opening, closing = {}, {}
	for char in pairs(rules.before_opening) do opening[char] = true end
	for char in pairs(rules.before_closing) do closing[char] = true end
	for char in (profile.quote_open .. profile.inner_open):gmatch(CODEPOINT) do
		opening[char], closing[char] = true, nil
	end
	for char in (profile.quote_close .. profile.inner_close):gmatch(CODEPOINT) do
		opening[char], closing[char] = nil, true
	end
	return opening, closing
end

--- Whether a quotation or a leading apostrophe can start after `prev`.
function M.opens_word(self, prev, start_known)
	if prev == nil then return start_known end
	return prev == " " or prev == "\t" or M.LINE_BREAKS[prev] == true or self.rules.no_break[prev] == true
		or self.before_opening[prev] == true
end

--- Whether a quote right after `prev` closes; left alone there, it is an inch mark.
function M.closes_after(self, prev)
	return M.is_letter(self, prev) or M.is_digit(prev) or (prev ~= nil and self.before_closing[prev] == true)
end

return M

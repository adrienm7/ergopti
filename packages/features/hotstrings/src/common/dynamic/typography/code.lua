--- _shared/hotstrings/engine/dynamic/typography/code.lua

--- ==============================================================================
--- MODULE: Typography Code Context (shared)
--- DESCRIPTION:
--- What tells code from prose before the caret, for the typography rules
--- (typography/rules.lua): the quotes and braces still open, a fence, a marked
--- line, a call, a string literal. `self` is the engine of typography/init.lua.
--- ==============================================================================

local Text = require("hotstrings.engine.dynamic.typography.text")

local M = {}

local FENCE = "```"

--- The quotes still open before the caret. `straight`: inside a `"…"` left
--- straight; `straight_on_line`: the line holds one (an inch mark does not count).
function M.open_quotes(self, chars, count)
	local profile = self.profile
	-- The opening quote may lie before what a long text still shows.
	local outer = Text.is_truncated(self, count) and self.quote_open
	local outer_on_line = outer and self.quote_open_on_line
	local inner, straight, straight_on_line = 0, false, false
	for index = 1, count do
		local char = chars[index]
		if Text.LINE_BREAKS[char] then
			outer_on_line, inner, straight, straight_on_line = false, 0, false, false
		elseif char == profile.quote_open or char == profile.quote_close then
			outer = char == profile.quote_open
			if outer and profile.quote_open == profile.quote_close then
				outer = Text.opens_word(self, chars[index - 1], true)
			end
			outer_on_line = outer
		elseif char == profile.inner_open then
			inner = inner + 1
		elseif char == profile.inner_close then
			inner = math.max(0, inner - 1)
		elseif char == '"' and (straight or not Text.closes_after(self, chars[index - 1])) then
			straight = not straight
			straight_on_line = true
		end
	end
	return { outer = outer, outer_on_line = outer_on_line, inner = inner, straight = straight,
		straight_on_line = straight_on_line }
end

--- The `{` still open, for a text that ends with a brace or is short; a smiley's
--- is not one.
function M.open_braces(self, chars, count)
	if Text.is_truncated(self, count) then
		return math.max(0, self.braces + (chars[count] == "{" and 1 or -1))
	end
	local open = 0
	for index = 1, count do
		local prev = chars[index - 1]
		if prev ~= ":" and prev ~= ";" then
			if chars[index] == "{" then
				open = open + 1
			elseif chars[index] == "}" then
				open = math.max(0, open - 1)
			end
		end
	end
	return open
end

--- Whether chars[first..last] ends inside the parentheses of a call, `name(…`.
local function is_in_call(self, chars, first, last)
	local calls, depth = {}, 0
	for index = first, last do
		if chars[index] == "(" then
			depth = depth + 1
			calls[depth] = index > first and Text.ends_name(self, chars[index - 1])
		elseif chars[index] == ")" and depth > 0 then
			depth = depth - 1
		end
	end
	for index = 1, depth do
		if calls[index] then return true end
	end
	return false
end

--- Whether a text holds an open ``` fence.
local function is_fenced(text)
	local fences, from = 0, 1
	while true do
		local _, stop = text:find(FENCE, from, true)
		if not stop then return fences % 2 == 1 end
		fences, from = fences + 1, stop + 1
	end
end

--- Whether the line that ends the text is code: a formula, a marker, a call.
local function is_code_line(self, chars, count, start_known)
	local first = Text.line_start(chars, count)
	local line = table.concat(chars, "", first, count)
	if (first > 1 or start_known) and line:find("^[ \t]*=") then return true end
	for _, marker in ipairs(self.rules.data.code.line_markers) do
		if line:find(marker, 1, true) then return true end
	end
	return is_in_call(self, chars, first, count)
end

--- Whether the caret is in code: braces, a fence, a straight quotation or a line of code.
function M.is_code(self, text, chars, count, start_known)
	local braces = Text.is_truncated(self, count) and self.braces or M.open_braces(self, chars, count)
	return braces > 0 or is_fenced(text)
		or (self.settings.quotes and M.open_quotes(self, chars, count).straight)
		or is_code_line(self, chars, count, start_known)
end

--- Whether chars[1..last] ends with the prefix of a string literal (`f`, `rb`).
function M.is_string_prefix(self, chars, last)
	local first = Text.letters_start(self, chars, last)
	return self.rules.code.string_prefixes[table.concat(chars, "", first, last):lower()] == true
		and chars[first - 1] ~= self.rules.data.apostrophe
end

--- Whether `'` after the last character closes a `'…'` that was left straight.
function M.closes_straight_quote(self, chars, count)
	local open = false
	for index = Text.line_start(chars, count), count do
		if chars[index] == "'" then
			local prev = chars[index - 1]
			if open then
				open = false
			elseif Text.is_letter(self, prev) then
				open = M.is_string_prefix(self, chars, index - 1)
			else
				open = not Text.is_digit(prev)
			end
		end
	end
	if not open then return false end
	-- « 'tain, j' »: one letter after a space is an elision, not the end of a quotation.
	return count - Text.letters_start(self, chars, count) + 1 > 1 or chars[count - 1] ~= " "
end

return M

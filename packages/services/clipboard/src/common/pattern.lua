--- _shared/clipboard/engine/pattern.lua

--- ==============================================================================
--- MODULE: Clipboard Pattern Matcher (Shared)
--- DESCRIPTION:
--- Runs a pattern of clipboard.json as it is written there. Lua's own patterns
--- have neither alternation nor bounded repetition, and a second copy of a rule
--- written for them could drift from the one Android and the page follow. Only
--- short texts are asked (a code is under 64 characters), so a plain
--- backtracking matcher is enough.
---
--- FEATURES & RATIONALE:
--- 1. The part of the syntax the rules use: alternation, groups, classes, `?`,
---    `*`, `+`, `{n}`, `{n,m}`, lazy repetition, `\b`, `\d`, `\w`, `\s`,
---    look-ahead and look-behind of one character, `(?i)`. Anything else is
---    refused when the pattern is compiled, never matched wrongly.
--- 2. Characters are code points; the letter classes are ASCII, as in Java.
--- ==============================================================================

local M = {}

local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"
local INFINITE = math.huge

-- What Java's \s takes.
local SPACES = { [" "] = true, ["\t"] = true, ["\n"] = true, ["\11"] = true, ["\f"] = true, ["\r"] = true }
local ESCAPED = { n = "\n", t = "\t", r = "\r", f = "\f" }





-- ==========================
-- ==========================
-- ======= 1/ Reading =======
-- ==========================
-- ==========================

--- Splits a UTF-8 text into its code points.
--- @param text string
--- @return table chars
local function chars_of(text)
	local chars = {}
	for char in text:gmatch(CODEPOINT) do chars[#chars + 1] = char end
	return chars
end

local function is_word(char)
	return char ~= nil and #char == 1 and char:find("[%w_]") ~= nil
end

local CLASSES = {
	d = function(char) return #char == 1 and char:find("%d") ~= nil end,
	w = is_word,
	s = function(char) return SPACES[char] == true end,
}

local function refuse(pattern, why)
	error("clipboard pattern refused (" .. why .. "): " .. pattern, 0)
end

--- The UTF-8 bytes of a code point under U+10000, which is all \uXXXX names.
local function utf8_of(code)
	if code < 0x80 then return string.char(code) end
	if code < 0x800 then return string.char(0xC0 + math.floor(code / 64), 0x80 + code % 64) end
	return string.char(0xE0 + math.floor(code / 4096), 0x80 + math.floor(code / 64) % 64, 0x80 + code % 64)
end

local Reader = {}
Reader.__index = Reader

function Reader:peek(text)
	for index, char in ipairs(chars_of(text)) do
		if self.chars[self.at + index - 1] ~= char then return false end
	end
	return true
end

function Reader:take(text)
	if not self:peek(text) then return false end
	self.at = self.at + #chars_of(text)
	return true
end

function Reader:next()
	local char = self.chars[self.at]
	if char == nil then refuse(self.pattern, "it ends too soon") end
	self.at = self.at + 1
	return char
end

--- What follows a backslash: a class test or one literal character.
--- @return function|nil test
--- @return string|nil char
function Reader:escape()
	local char = self:next()
	if CLASSES[char] then return CLASSES[char], nil end
	if char == "u" then
		local hex = self:next() .. self:next() .. self:next() .. self:next()
		return nil, utf8_of(tonumber(hex, 16) or refuse(self.pattern, "\\u" .. hex))
	end
	if ESCAPED[char] then return nil, ESCAPED[char] end
	if char:find("^%w$") then refuse(self.pattern, "\\" .. char) end
	return nil, char
end

--- A test of one literal character.
function Reader:literal(char)
	if not self.fold then return function(other) return other == char end end
	local lower = char:lower()
	return function(other) return other:lower() == lower end
end

--- A class between brackets.
function Reader:class()
	local negated = self:take("^")
	local tests = {}
	while not self:take("]") do
		local char, test = self:next(), nil
		if char == "\\" then test, char = self:escape() end
		if test == nil and self.chars[self.at] == "-" and self.chars[self.at + 1] ~= "]" then
			self.at = self.at + 1
			local first, last, fold = char, self:next(), self.fold
			test = function(other)
				if #other ~= 1 then return false end
				if other >= first and other <= last then return true end
				local lower, upper = other:lower(), other:upper()
				return fold and ((lower >= first and lower <= last) or (upper >= first and upper <= last))
			end
		end
		tests[#tests + 1] = test or self:literal(char)
	end
	return function(other)
		for _, test in ipairs(tests) do
			if test(other) then return not negated end
		end
		return negated
	end
end





-- ============================
-- ============================
-- ======= 2/ Compiling =======
-- ============================
-- ============================

-- A matcher is a function (chars, at, go) -> boolean: it matches from `at`, and
-- hands the place it reached to `go`, trying another way when `go` refuses.

local function one(test)
	return function(chars, at, go)
		return chars[at] ~= nil and test(chars[at]) and go(at + 1)
	end
end

local function sequence(parts)
	return function(chars, at, go)
		local function from(index, place)
			if index > #parts then return go(place) end
			return parts[index](chars, place, function(reached) return from(index + 1, reached) end)
		end
		return from(1, at)
	end
end

local function either(choices)
	if #choices == 1 then return choices[1] end
	return function(chars, at, go)
		for _, choice in ipairs(choices) do
			if choice(chars, at, go) then return true end
		end
		return false
	end
end

local function again(part, least, most, lazy)
	return function(chars, at, go)
		local function from(count, place)
			local function more()
				return count < most and part(chars, place, function(reached)
					-- An empty turn would go on for ever.
					return reached > place and from(count + 1, reached)
				end)
			end
			if count < least then return more() end
			if lazy then return go(place) or more() end
			return more() or go(place)
		end
		return from(0, at)
	end
end

local function boundary(chars, at, go)
	return is_word(chars[at - 1]) ~= is_word(chars[at]) and go(at)
end

local function ahead(part, wanted)
	return function(chars, at, go)
		return part(chars, at, function() return true end) == wanted and go(at)
	end
end

--- Only a look-behind of one character is written in the rules.
local function behind(part, wanted)
	return function(chars, at, go)
		local found = at > 1 and part(chars, at - 1, function(reached) return reached == at end)
		return found == wanted and go(at)
	end
end

function Reader:group()
	if self:take("?:") then return self:choices() end
	if self:take("?!") then return ahead(self:choices(), false) end
	if self:take("?=") then return ahead(self:choices(), true) end
	if self:take("?<!") then return behind(self:choices(), false) end
	if self:take("?<=") then return behind(self:choices(), true) end
	if self:take("?<") then
		while self:next() ~= ">" do end
		return self:choices()
	end
	if self:peek("?") then refuse(self.pattern, "an unknown group") end
	return self:choices()
end

--- One thing to match, before its repetition.
function Reader:atom()
	local char = self:next()
	if char == "(" then
		local part = self:group()
		if not self:take(")") then refuse(self.pattern, "a group left open") end
		return part
	end
	if char == "[" then return one(self:class()) end
	if char == "." then return one(function(other) return other ~= "\n" end) end
	if char == "\\" then
		if self:take("b") then return boundary end
		local test, literal = self:escape()
		return one(test or self:literal(literal))
	end
	if char:find("^[%^%$%*%+%?{]$") then refuse(self.pattern, char) end
	return one(self:literal(char))
end

--- The repetition after a thing, if any.
--- @return number|nil least
--- @return number|nil most
function Reader:times()
	if self:take("?") then return 0, 1 end
	if self:take("*") then return 0, INFINITE end
	if self:take("+") then return 1, INFINITE end
	if not self:take("{") then return nil end
	local written = ""
	while not self:take("}") do written = written .. self:next() end
	local least, comma, most = written:match("^(%d+)(,?)(%d*)$")
	if not least then refuse(self.pattern, "{" .. written .. "}") end
	if comma == "" then return tonumber(least), tonumber(least) end
	return tonumber(least), tonumber(most) or INFINITE
end

function Reader:choices()
	local choices, parts = {}, {}
	while self.chars[self.at] ~= nil and not self:peek(")") do
		if self:take("|") then
			choices[#choices + 1], parts = sequence(parts), {}
		else
			local part = self:atom()
			local least, most = self:times()
			if least then part = again(part, least, most, self:take("?")) end
			parts[#parts + 1] = part
		end
	end
	choices[#choices + 1] = sequence(parts)
	return either(choices)
end

--- Compiles a pattern into a test of a whole text.
--- @param pattern string A pattern of clipboard.json.
--- @return function whole text -> boolean, true when the pattern takes all of it.
function M.compile(pattern)
	if type(pattern) ~= "string" or pattern == "" then error("clipboard pattern: a text is needed.", 2) end
	local reader = setmetatable({ pattern = pattern, chars = chars_of(pattern), at = 1 }, Reader)
	reader.fold = reader:take("(?i)")
	local part = reader:choices()
	if reader.chars[reader.at] ~= nil then refuse(pattern, "a closing bracket alone") end
	return function(text)
		local chars = chars_of(text)
		return part(chars, 1, function(reached) return reached == #chars + 1 end)
	end
end

return M

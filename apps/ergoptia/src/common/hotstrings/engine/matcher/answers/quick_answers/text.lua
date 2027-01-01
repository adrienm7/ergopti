--- common/hotstrings/engine/matcher/answers/quick_answers/text.lua

--- ==============================================================================
--- MODULE: Quick Answer Text (shared)
--- DESCRIPTION:
--- Cuts the question before « = » into numbers, words and signs
--- (quick_answers.lua), each with its folded and its typed spelling.
---
--- FEATURES & RATIONALE:
--- 1. The question goes from the start of its sentence or line to « = »: all of it
---    must be understood, so the sentence before it is left out and nothing else.
--- 2. An accent, a capital, a hyphen, an apostrophe or a second space never counts:
---    each word is folded, and the typed spelling is kept, for « MB » and « Mb »
---    differ.
--- 3. Chinese, Japanese and Korean put no space between words: each of their signs is
---    a token of its own, « 10公里换算英里 ».
--- 4. A number no one is sure of gives nothing: « 1.000 km » in French is one or a
---    thousand.
--- ==============================================================================

local M = {}

local Codes = require("hotstrings.engine.matcher.answers.quick_answers.codes")
local SumText = require("hotstrings.engine.matcher.answers.typed_sum.text")

local SPACES, MARKS, is_digit, is_letter = SumText.SPACES, SumText.MARKS, SumText.is_digit, SumText.is_letter

-- A question longer than this is a text.
local LONGEST = 120

-- What ends the sentence before the question, when a space follows it.
local ENDINGS = { ["."] = true, ["!"] = true, ["?"] = true, [":"] = true, [";"] = true, ["…"] = true }

-- The first byte of a Hebrew letter.
local HEBREW = 0xD7

-- What parts two words, the comma of Chinese and Japanese too, or shortens one as « ק״מ »,
-- without being one.
local BREAKS = { ["-"] = true, ["‑"] = true, ["’"] = true, ["‘"] = true, ["'"] = true, ['"'] = true, ["״"] = true, ["׳"] = true,
	["，"] = true, ["、"] = true }

-- What shortens a word from the inside.
local INSIDE = { ["."] = true, [":"] = true }

local MINUSES = { ["-"] = true, ["−"] = true }
local FRACTIONS = { ["½"] = 0.5, ["¼"] = 0.25, ["¾"] = 0.75, ["⅓"] = 1 / 3, ["⅔"] = 2 / 3 }
-- The sign of a millionth, which no alphabet of this file calls a letter.
local MICRO = "µ"

-- How every arrow reads.
local ARROW = "->"

local RAISED = { ["²"] = "2", ["³"] = "3" }

-- How many digits stand between two signs of a number.
local THOUSANDS = 3

-- What stands between the numbers of a date, « 25/12/2027 », « 25.12. », « 2027-12-25 ».
local DATE_MARKS = { ["/"] = "/", ["."] = ".", ["-"] = "-", ["‑"] = "-" }
local LONGEST_YEAR = 4
-- « 25. 12. 2027 » is the longest date, and the two characters after it say that it ends.
local LONGEST_DATE = 15
-- « 2027-12-25 », « 25/12/2027 », « 25/12/27 », « 6. 4. 2027 », « 25/12 », « 25.12. »; « 25-12 » is a range.
local DATES = {
	"^(%d%d%d%d)([/.-])(%d%d?)%2(%d%d?)()", "^(%d%d?)([/.-])(%d%d?)%2(%d%d%d%d)()", "^(%d%d?)([/.-])(%d%d?)%2(%d%d?)()",
	"^(%d%d?)(%.) (%d%d?)%. (%d%d%d%d)()", "^(%d%d?)(/)(%d%d?)()", "^(%d%d?)(%.)(%d%d?)%.?()",
}





-- ==========================
-- ==========================
-- ======= 1/ Numbers =======
-- ==========================
-- ==========================

--- The digits at `at`, the thousands parted by a space joined.
--- @return string digits, number at Past them.
local function read_digits(t, at)
	local digits = {}
	-- The 3 of « in3 640 cm3 » belongs to its unit.
	local is_raised = is_letter(t[at - 1])
	while is_digit(t[at]) do digits[#digits + 1] = t[at]; at = at + 1 end
	local first = is_raised and THOUSANDS + 1 or #digits
	while first <= THOUSANDS and SPACES[t[at]] and is_digit(t[at + 1]) do
		local group = 1
		while is_digit(t[at + 1 + group]) do group = group + 1 end
		if group ~= THOUSANDS then break end
		for index = at + 1, at + THOUSANDS do digits[#digits + 1] = t[index] end
		at = at + THOUSANDS + 1
	end
	return table.concat(digits), at
end

--- Whether each group of digits after the first, up to `last`, holds three, and every
--- mark before them is the same.
local function are_thousands(groups, marks, last)
	if #groups[1] > THOUSANDS or groups[1] == "0" then return false end
	for index = 2, last do
		if #groups[index] ~= THOUSANDS or marks[index - 1] ~= marks[1] then return false end
	end
	return true
end

--- What the groups of digits between commas and points are worth.
--- @param groups table The digits; `marks[i]` stands after groups[i].
--- @param decimal string The decimal mark of the user's language.
--- @return number|nil
local function number_of(groups, marks, decimal)
	local count = #groups
	if count == 1 then return tonumber(groups[1]) end
	if are_thousands(groups, marks, count) then
		if count > 2 then return tonumber(table.concat(groups)) end
		-- « 1,000 »: a thousand where the point parts the decimals; « 1.000 » where the
		-- comma does is read in two ways.
		if marks[1] ~= decimal then return marks[1] == "," and tonumber(table.concat(groups)) or nil end
	end
	-- The last mark parts the decimals, and is none of those before it.
	if count > 2 and (marks[count - 1] == marks[1] or not are_thousands(groups, marks, count - 1)) then return nil end
	return tonumber(table.concat(groups, "", 1, count - 1) .. "." .. groups[count])
end

--- The number at `at`: « 1 000,5 », « 1,234.5 », « .5 », « 1/2 ».
--- @return number|nil value Nil when nothing says what it is.
--- @return number at
local function read_number(t, at, decimal)
	local groups, marks = {}, {}
	if MARKS[t[at]] then groups[1] = "0" else groups[1], at = read_digits(t, at) end
	while MARKS[t[at]] and is_digit(t[at + 1]) do
		marks[#marks + 1] = t[at]
		groups[#groups + 1], at = read_digits(t, at + 1)
	end
	local value = number_of(groups, marks, decimal)
	if value and #marks == 0 and t[at] == "/" and is_digit(t[at + 1]) then
		local bottom, after = read_digits(t, at + 1)
		-- « 25/12/2026 » is a date.
		if t[after] == "/" or tonumber(bottom) == 0 then return nil, after end
		return value / tonumber(bottom), after
	end
	return value, at
end


--- The date typed in numbers at `at`.
--- @return table|nil date The numbers in the order they are typed, { is_year_first }.
--- @return number at Past it.
local function read_date(t, at)
	if not is_digit(t[at]) then return nil, at end
	local window = {}
	for index = at, math.min(#t, at + LONGEST_DATE) do
		local char = t[index]
		-- One byte a character, for the length of what is read to be theirs.
		window[#window + 1] = SPACES[char] and " " or DATE_MARKS[char] or #char == 1 and char or "x"
	end
	local text = table.concat(window)
	for _, pattern in ipairs(DATES) do
		local first, _, second, third, past = text:match(pattern)
		if past == nil then third, past = nil, third end
		if past and not text:find("^[/.-]?%d", past) then
			local is_year_first = #first == LONGEST_YEAR or nil
			return { tonumber(first), tonumber(second), tonumber(third), is_year_first = is_year_first }, at + past - 1
		end
	end
	return nil, at
end





-- ===========================
-- ===========================
-- ======= 2/ Question =======
-- ===========================
-- ===========================

-- What a question may hold at its ends, beside its words.
local OPENING, CLOSING = { ["¿"] = true }, { ["?"] = true, ["？"] = true }

--- The next index from `at`, by `step`, that is neither a space nor one of `signs`.
local function past(t, at, step, signs)
	while SPACES[t[at]] or signs[t[at]] do at = at + step end
	return at
end

--- Whether the sentence or the line before the question ends at `at`.
--- @param is_pointed boolean|nil Whether a day of the month is written « 25. Dezember ».
local function is_ending(t, at, is_pointed)
	if t[at] == "\n" or t[at] == "\r" then return true end
	if is_pointed and t[at] == "." and is_digit(t[at - 1]) then return false end
	-- « 3 p.m. in Paris », « 5 ft. 10 in », « kl. 15 »: the point of a shortened word ends nothing.
	local is_shortened = t[at] == "." and is_letter(t[at - 1])
		and (t[at - 2] == "." or is_digit(t[at + 2]) and not (is_letter(t[at - 2]) and is_letter(t[at - 3])))
	return (ENDINGS[t[at]] and SPACES[t[at + 1]] and not is_shortened) == true
end

--- The bounds of the question: after the last end of a sentence or line.
--- @return number|nil from, number finish
local function bounds(t, is_pointed)
	local equals = past(t, #t, -1, {})
	if t[equals] ~= "=" then return nil, 0 end
	local finish = past(t, equals - 1, -1, CLOSING)
	local from = finish
	while from > 0 and not is_ending(t, from, is_pointed) do
		if finish - from > LONGEST then return nil, 0 end
		from = from - 1
	end
	from = past(t, from + 1, 1, OPENING)
	return from <= finish and from or nil, finish
end

local function fold_char(fold, char)
	if #char == 1 then return char:lower() end
	return fold[char] or char
end

-- A reader takes one kind of token at `at`: reader(self, at) -> number|nil past it.
local Reader = {}
Reader.__index = Reader

--- Appends a token; `tight` says that no space stands before it.
function Reader:add(token)
	token.tight, self.tight = self.tight, true
	self.tokens[#self.tokens + 1] = token
end

--- The word right before, touched.
function Reader:touched_word()
	local previous = self.tokens[#self.tokens]
	return self.tight and previous ~= nil and previous.number == nil
end

--- Adds a number, to the one before when it is a fraction of it: « 1 1/2 », « 2½ ».
function Reader:add_number(typed, value, is_fraction)
	local previous = self.tokens[#self.tokens]
	if is_fraction and previous and previous.number then
		previous.number = previous.number + value
	else
		self:add({ fold = typed, typed = typed, number = value })
	end
end

--- A number written in another base, a color or a throw, « 0xFF », « #ff8800 », « 2d6 ».
function Reader:code(at)
	if not self.reads.codes or is_digit(self.t[at - 1]) or is_letter(self.t[at - 1]) then return nil end
	local code, past_code = Codes.read(self.t, at, self.finish)
	if code == nil then return nil end
	local typed = table.concat(self.t, "", at, past_code - 1)
	self:add({ fold = typed, typed = typed, code = code })
	return past_code
end

function Reader:number(at)
	local t = self.t
	local date, past_date = nil, at
	if self.reads.dates then date, past_date = read_date(t, at) end
	if date then
		self:add({ fold = table.concat(t, "", at, past_date - 1), typed = table.concat(t, "", at, past_date - 1), number = 0, date = date })
		return past_date
	end
	if FRACTIONS[t[at]] then
		self:add_number(t[at], FRACTIONS[t[at]], true)
		return at + 1
	end
	if RAISED[t[at]] then
		self:add_number(RAISED[t[at]], tonumber(RAISED[t[at]]), false)
		return at + 1
	end
	if not (is_digit(t[at]) or (MARKS[t[at]] and is_digit(t[at + 1]))) then return nil end
	local value, after = read_number(t, at, self.decimal)
	if value == nil then self.is_unsure = true end
	local typed = table.concat(t, "", at, after - 1)
	self:add_number(typed, value, typed:find("/", 1, true) ~= nil)
	return after
end

--- Whether a sign belongs to a writing without spaces, from U+3040 (the kana) to
--- U+D7FF (the end of the Hangul).
local function stands_alone(char)
	local first, second = char:byte(1, 2)
	return first == 0xE3 and second >= 0x81 or first >= 0xE4 and first <= 0xEC or first == 0xED and second <= 0x9F
end

--- Whether a character continues a word.
local function is_in_word(char)
	return char == MICRO or is_letter(char) and not BREAKS[char] and not stands_alone(char)
end

function Reader:word(at)
	local t, first, folded = self.t, at, {}
	if t[at] and stands_alone(t[at]) then
		self:add({ fold = t[at], typed = t[at] })
		return at + 1
	end
	while is_in_word(t[at]) do
		folded[#folded + 1] = fold_char(self.fold, t[at])
		at = at + 1
	end
	if at == first then return nil end
	self:add({ fold = table.concat(folded), typed = table.concat(t, "", first, at - 1) })
	return at
end

--- Whether the comma at `at` is one after a number, « à 15 h 30, quelle heure »: never
--- between two numbers, but those of a date, « December 25, 2027 ».
function Reader:is_pause(at)
	if self.reads.dates and self.tight and #self.tokens > 0 and SPACES[self.t[at + 1]] then return true end
	return self.tight and #self.tokens > 0 and SPACES[self.t[at + 1]] and not is_digit(self.t[at + 2])
end

--- What joins or ends the word it touches.
function Reader:past_joint(at)
	local char, after = self.t[at], self.t[at + 1]
	local is_last = SPACES[after] or at == self.finish
	-- « ל-5 »: a Hebrew letter that stands for a word joins its number.
	if char == "-" and is_digit(after) and self.t[at - 1]:byte() == HEBREW then return at + 1 end
	-- « Kazan' », « Turks- og Caicosøerne »
	if BREAKS[char] then return (is_letter(after) or is_last) and at + 1 or nil end
	-- « U.S. », « S:t Lucia »
	if INSIDE[char] and is_letter(after) then return at + 1 end
	-- « en miles, 10 km »: a comma parts two words, never two numbers.
	return (char == "." or char == ",") and is_last and at + 1 or nil
end

--- What parts two words, or ends a shortened one, and is no word: « année-lumière »,
--- « l'heure », « sq. ft », « m^2 ».
function Reader:nothing(at)
	local char, after = self.t[at], self.t[at + 1]
	if char == "^" then return is_digit(after) and at + 1 or nil end
	if char == "," and self:is_pause(at) then return at + 1 end
	-- « am 25. Dezember »
	local previous = self.tokens[#self.tokens]
	if self.reads.dates and char == "." and self.tight and previous and previous.number then return at + 1 end
	return self:touched_word() and self:past_joint(at) or nil
end

function Reader:sign(at)
	local t, char, after = self.t, self.t[at], self.t[at + 1]
	if (char == "-" or char == "=") and after == ">" then
		self:add({ fold = ARROW, typed = ARROW })
		return at + 2
	end
	if MINUSES[char] and is_digit(after) and (#self.tokens == 0 or not self.tight) then
		self:add({ fold = "-", typed = "-", minus = true })
		return at + 1
	end
	local sign = char == "’" and "'" or char
	self:add({ fold = sign, typed = sign })
	return at + 1
end

--- The tokens between two characters.
--- @param reads table|nil As M.read.
--- @return table|nil tokens { fold, typed, number, minus, tight, date, code }; nil when a number is unsure.
function M.tokens(fold, t, decimal, from, finish, reads)
	local at = from or 1
	local reader = setmetatable({ fold = fold, t = t, decimal = decimal, finish = finish or #t, tokens = {}, tight = true,
		reads = reads or {} }, Reader)
	while at <= reader.finish do
		if SPACES[t[at]] then
			at, reader.tight = at + 1, false
		else
			at = reader:code(at) or reader:number(at) or reader:word(at) or reader:nothing(at) or reader:sign(at)
		end
		if reader.is_unsure or at > reader.finish + 1 then return nil end
	end
	return reader.tokens
end

--- The tokens of the question a text ends with.
--- @param fold table text_fold.json's map.
--- @param before string The text up to the cursor.
--- @param decimal string The decimal mark of the user's language, "," or ".".
--- @param digits table words.json's map of the digits of other scripts, « ٣ » to « 3 ».
--- @param reads table|nil What else this kind of question holds: { dates, is_pointed } where
---   « 25/12 » is a date and no fraction; { codes } where « 0xFF » is one number.
--- @return table|nil tokens Nil when the text ends with no question.
function M.read(fold, before, decimal, digits, reads)
	if before:sub(-1) ~= "=" and not before:match("=[^=]*$") then return nil end
	local t = SumText.chars_of(before)
	local from, finish = bounds(t, reads and reads.is_pointed)
	if from == nil then return nil end
	for index = from, finish do t[index] = digits[t[index]] or t[index] end
	return M.tokens(fold, t, decimal, from, finish, reads)
end

--- Whether a text holds a date typed in numbers with its year, « 25/12/2027 ».
function M.holds_date(before)
	return before:find("%d%d?[/.]%d%d?[/.]%d%d%d%d") ~= nil or before:find("%d%d%d%d%-%d%d?%-%d%d?") ~= nil
end

-- What the other ports read in words.json; a test holds the two together.
M.RULE = { longest = LONGEST, thousands = THOUSANDS }

return M

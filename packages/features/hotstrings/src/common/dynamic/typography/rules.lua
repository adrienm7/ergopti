--- _shared/hotstrings/engine/dynamic/typography/rules.lua

--- ==============================================================================
--- MODULE: Typography Rules (shared)
--- DESCRIPTION:
--- One rule per character the typography concerns, and what the next character
--- does to a conversion that was only provisional (design page typography.md).
--- A rule receives the engine of typography/init.lua and the text before the
--- caret as an array of characters, and answers an edit or nil.
--- ==============================================================================

local Text = require("hotstrings.engine.dynamic.typography.text")
local Code = require("hotstrings.engine.dynamic.typography.code")

local M = {}

local is_letter, is_digit = Text.is_letter, Text.is_digit

-- The first byte from U+3000 on: scripts whose words no space separates, and
-- their punctuation.
local FIRST_WIDE_BYTE = 0xE3

local function edit_of(kind, erase, insert)
	return { kind = kind, erase = erase, insert = insert, undoable = true }
end




-- ======================================
-- ======================================
-- ======= 1/ Provisional ===============
-- ======================================
-- ======================================

--- What the next character does to each provisional conversion: true takes it
--- back, an edit completes it, false or nil confirms it.
local SETTLE = {}

function SETTLE.leading(self, held, char)
	local mark = is_digit(char) and self.rules.data.apostrophe
		or is_letter(self, char) and self.profile.leading_apostrophe or ""
	return mark ~= "" and edit_of("apostrophe", held.tail .. char, mark .. char)
end

--- « "" » is no quotation.
function SETTLE.quote(_, _, char)
	return char == '"'
end

--- In Hebrew, a letter shows that the mark stood inside a word.
function SETTLE.closing(self, _, char)
	return is_letter(self, char)
end

function SETTLE.apostrophe(self, _, char)
	return self.rules.code.after_apostrophe[char] == true
end

function SETTLE.ellipsis(self, held, char)
	local code = self.rules.code
	return code.after_ellipsis[char] == true or (is_digit(held.detail) and is_digit(char))
		or (code.spread_openers[held.detail] == true and is_letter(self, char))
end

function SETTLE.sign(self, held, char)
	if char == " " or char == "\t" or Text.LINE_BREAKS[char] or self.rules.no_break[char] then return false end
	if not self.rules.after_sign[held.detail][char] then return true end
	-- « ?! », « ?) »: still a sentence, still provisional.
	self.provisional = { kind = "sign", tail = held.tail .. char, original = held.original .. char,
		detail = held.detail }
	return false
end

--- Confirms, completes or takes back the provisional conversion.
--- @param self table The engine.
--- @param char string The character typed.
--- @param text string The text before it.
--- @return table|nil edit
function M.settle(self, char, text)
	local held = self.provisional
	if held == nil then return nil end
	self.provisional = nil
	if text:sub(-#held.tail) ~= held.tail then return nil end
	local verdict = SETTLE[held.kind](self, held, char)
	if verdict ~= true then return verdict or nil end
	if held.kind == "quote" or held.kind == "closing" then
		self.quote_open = held.kind == "closing"
		self.quote_open_on_line = self.quote_open
	end
	return { kind = "restore", erase = held.tail .. char, insert = held.original .. char, undoable = false }
end




-- ======================================
-- ======================================
-- ======= 2/ Quotes ====================
-- ======================================
-- ======================================

--- `'`: an apostrophe after a letter, provisional at a word start.
local function apostrophe(self, chars, count, start_known)
	local prev = chars[count]
	if Text.opens_word(self, prev, start_known) or prev == "[" then
		self.provisional = { kind = "leading", tail = "'", original = "'", detail = "" }
		return nil
	end
	if not is_letter(self, prev) or Code.is_string_prefix(self, chars, count)
		or Text.is_code_word(self, chars, Text.word_start(self, chars, count), count)
		or Code.closes_straight_quote(self, chars, count) then
		return nil
	end
	local mark = self.rules.data.apostrophe
	self.provisional = { kind = "apostrophe", tail = mark, original = "'", detail = "" }
	return edit_of("apostrophe", "'", mark)
end

--- Whether `"` after this opener belongs to code: a call `name("`, or the value
--- of a command's option, « -m "message" ».
local function opens_code(self, chars, count)
	if chars[count] == "(" then return Text.ends_name(self, chars[count - 1]) end
	if chars[count] ~= " " then return false end
	-- A shell takes any number of spaces between an option and its value.
	local last = count - 1
	while chars[last] == " " do last = last - 1 end
	return table.concat(chars, "", Text.word_start(self, chars, last), last):find("^%-+%a") ~= nil
end

--- The quote that closes the quotation; `erase` is what the user typed for it.
local function closing_quote(self, erase)
	local insert = self.profile.quote_space .. self.profile.quote_close
	if self.profile.quote_in_word then
		self.provisional = { kind = "closing", tail = insert, original = erase, detail = "" }
	end
	return edit_of("quotes", erase, insert)
end

--- `"` where a word can start.
local function opening_quote(self, chars, count, open)
	local profile = self.profile
	if opens_code(self, chars, count) then return nil end
	-- The user puts spaces inside the quotes: this one closes. A quotation
	-- opened in an earlier paragraph closes only where a sentence ends.
	local ends_sentence = self.rules.sentence_ends[chars[count - 1] or ""] == true
	if chars[count] == " " and self.spaced_quote and (open.outer_on_line or (open.outer and ends_sentence)) then
		return closing_quote(self, ' "')
	end
	if open.outer_on_line and profile.inner_open ~= "" then
		return open.inner == 0 and edit_of("quotes", '"', profile.inner_open) or nil
	end
	local insert = profile.quote_open .. profile.quote_space
	self.provisional = { kind = "quote", tail = insert, original = '"', detail = "" }
	return edit_of("quotes", '"', insert)
end

--- `"`: opens or closes according to what precedes it.
local function quote(self, chars, count, start_known)
	local profile, prev = self.profile, chars[count]
	local open = Code.open_quotes(self, chars, count)
	if open.straight_on_line then return nil end
	local opens_glued = profile.glued_quotes and not open.outer and prev ~= nil and prev:byte(1) >= FIRST_WIDE_BYTE
	if opens_glued or Text.opens_word(self, prev, start_known) then
		return opening_quote(self, chars, count, open)
	end
	-- « 'word'" »: single quotes left straight end inside the quotation.
	if not Text.closes_after(self, prev) and not (prev == "'" and open.outer_on_line) then return nil end
	if profile.inner_close ~= "" and open.inner > 0 then return edit_of("quotes", '"', profile.inner_close) end
	return open.outer and closing_quote(self, '"') or nil
end

--- A space of any kind after `«` and its own space: the user's habit, not doubled.
local function after_quote(self, chars, count, typed)
	local profile, prev = self.profile, chars[count]
	if profile.quote_space == "" or not (self.settings.spaces or self.settings.quotes) then return nil end
	if prev == nil or not self.rules.no_break[prev] or chars[count - 1] ~= profile.quote_open then return nil end
	if typed == " " then self.spaced_quote = true end
	return edit_of("spaces", prev .. typed, prev)
end




-- ======================================
-- ======================================
-- ======= 3/ Signs and spaces ==========
-- ======================================
-- ======================================

--- Whether a sign can follow this character: a letter, a digit or one of `set`.
local function ends_prose(self, char, set)
	return is_letter(self, char) or is_digit(char) or set[char or ""] == true
end

--- Whether `sign` typed right after chars[1..last] is punctuation of a prose word.
local function takes_glued_sign(self, chars, last, sign)
	if not ends_prose(self, chars[last], self.rules.before_glued_sign) then return false end
	local first = Text.word_start(self, chars, last)
	if Text.is_code_word(self, chars, first, last) then return false end
	if sign ~= ":" then return true end
	-- A drive letter, an emoji code or an address, a URL scheme.
	local word = table.concat(chars, "", first, last)
	return not word:find("^%a$") and not word:find(":", 1, true)
		and not self.rules.code.url_schemes[word:lower()]
end

--- What the user typed for a sign, the space before it included, or nil when
--- the sign is no punctuation there.
local function typed_sign(self, chars, count, sign)
	if chars[count] == " " then
		return ends_prose(self, chars[count - 1], self.rules.before_spaced_sign) and " " .. sign or nil
	end
	if not takes_glued_sign(self, chars, count, sign) then return nil end
	-- « 12:30 »: a number takes its space only once a space follows the colon.
	local is_number = sign == ":"
		and table.concat(chars, "", Text.word_start(self, chars, count), count):find("^%d+$") ~= nil
	return not is_number and sign or nil
end

--- A sign: the typed space before it becomes the no-break one, or it gets its own.
local function sign_rule(self, chars, count, _, sign)
	local space = self.profile.sign_spaces[sign]
	local typed = space ~= nil and typed_sign(self, chars, count, sign)
	if not typed then return nil end
	self.provisional = { kind = "sign", tail = space .. sign, original = typed, detail = sign }
	return edit_of("spaces", typed, space .. sign)
end

--- `«` typed as such: the space inside it.
local function guillemet_opens(self, _, _, _, char)
	return edit_of("spaces", char, char .. self.profile.quote_space)
end

--- `»` typed as such: the no-break space before it.
local function guillemet_closes(self, chars, count, _, char)
	local prev = chars[count]
	local insert = self.profile.quote_space .. char
	if prev == " " then return edit_of("spaces", " " .. char, insert) end
	if prev == nil or self.rules.no_break[prev] or Text.LINE_BREAKS[prev] then return nil end
	return edit_of("spaces", char, insert)
end




-- ======================================
-- ======================================
-- ======= 4/ Dots and dashes ===========
-- ======================================
-- ======================================

--- The third dot of `...`.
local function dots(self, chars, count)
	if chars[count] ~= "." or chars[count - 1] ~= "." then return nil end
	local last = count - 2
	local prev = chars[last]
	local first = Text.word_start(self, chars, last)
	if chars[first] == "[" and first <= last then first = first + 1 end
	if prev == "." or Text.is_code_word(self, chars, first, last) then return nil end
	local mark = self.rules.data.ellipsis
	-- « [...a, ...b] »: what a comma separates counts as following it.
	local is_after_comma = prev == " " and chars[last - 1] == ","
	self.provisional = { kind = "ellipsis", tail = mark, original = "...",
		detail = is_after_comma and "," or prev or "" }
	return edit_of("ellipsis", "...", mark)
end

--- Whether the text ends with `--` standing between spaces or at a line start.
local function is_dash(chars, count, start_known)
	if chars[count - 1] ~= "-" then return false end
	local prev = chars[count - 2]
	if prev == nil then return start_known end
	return prev == " " or Text.LINE_BREAKS[prev] == true
end

--- A space: doubled after an opening quote, or what settles a glued sign or a dash.
local function space_rule(self, chars, count, start_known)
	local prev = chars[count]
	if prev == nil then return nil end
	if prev == "-" then
		local dash = self.settings.dashes and is_dash(chars, count, start_known)
		return dash and edit_of("dashes", "-- ", self.profile.dash .. " ") or nil
	end
	if self.rules.no_break[prev] then return after_quote(self, chars, count, " ") end
	if not self.settings.spaces or not self.rules.signs[prev] then return nil end
	-- « étape 1: »: the no-break space a glued sign still lacks once its space confirms it.
	local space = self.profile.sign_spaces[prev]
	if space == nil or not takes_glued_sign(self, chars, count - 1, prev) then return nil end
	return edit_of("spaces", prev .. " ", space .. prev .. " ")
end




-- ======================================
-- ======================================
-- ======= 5/ Dispatch ==================
-- ======================================
-- ======================================

--- A brace: no edit, but the text between two of them is code.
local function brace(self, chars, count, _, char)
	chars[count + 1] = char
	self.braces = Code.open_braces(self, chars, count + 1)
end

local function line_break(self)
	self.quote_open_on_line = false
end

--- The rule of each character the settings concern.
--- @param rules table The compiled data.
--- @param settings table The switches.
--- @param profile table The language.
--- @return table character -> rule(self, chars, count, start_known, char)
function M.dispatch(rules, settings, profile)
	local by_char = { [" "] = space_rule, ["{"] = brace, ["}"] = brace, ["\n"] = line_break, ["\r"] = line_break }
	for char in pairs(rules.no_break) do
		by_char[char] = function(self, chars, count) return after_quote(self, chars, count, char) end
	end
	if settings.apostrophe then by_char["'"] = apostrophe end
	if settings.quotes then by_char['"'] = quote end
	if settings.ellipsis then by_char["."] = dots end
	if settings.spaces then
		for sign in pairs(profile.sign_spaces) do by_char[sign] = sign_rule end
		if profile.quote_space ~= "" then
			by_char[profile.quote_open], by_char[profile.quote_close] = guillemet_opens, guillemet_closes
		end
	end
	return by_char
end

return M

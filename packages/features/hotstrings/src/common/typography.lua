--- _shared/hotstrings/engine/typography.lua

--- ==============================================================================
--- MODULE: Typography While Typing (shared)
--- DESCRIPTION:
--- The rules of docs/design/typography.md for the macOS and Linux drivers: given
--- the text before the caret and the character just typed, the edit that makes
--- them typographic. The Windows port (hotstrings/engine/typography/typography.ahk) and the
--- browser port (hotstrings-web typography.ts) replay the same vectors,
--- _shared/tests/corpus/hotstrings/typography_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. Pure: no I/O and no logging. The data is the decoded
---    _shared/hotstrings/data/typography.json, the settings are the caller's.
--- 2. A character outside the few the rules concern costs one lookup, so the
---    text before the caret is asked for (a function) only when a rule reads it.
--- 3. A sign converted from a typed space stays provisional: the next character
---    confirms it or gives the typed text back.
--- 4. hold() keeps the text a buffer reset forgets while the caret stays where
---    it is (a pause in typing), so a quote still finds its opening one.
--- ==============================================================================

local M = {}

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"
-- How many characters before a restored place identify it.
local PLACE_CHARS = 32
local LINE_BREAKS = { ["\n"] = true, ["\r"] = true }
local FENCE = "```"




-- ======================================
-- ======================================
-- ======= 1/ Text helpers ==============
-- ======================================
-- ======================================

--- Splits a text into its characters.
local function split(text)
	local chars, count = {}, 0
	for char in text:gmatch(CODEPOINT) do
		count = count + 1
		chars[count] = char
	end
	return chars, count
end

--- The set of the characters of a text.
local function set_of(text)
	local set = {}
	for char in text:gmatch(CODEPOINT) do set[char] = true end
	return set
end

local function is_digit(char)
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

local function ends_with(text, tail)
	return #text >= #tail and text:sub(#text - #tail + 1) == tail
end

--- Where `needle` last starts in a text, or nil.
local function last_find(text, needle)
	local found, from = nil, 1
	while true do
		local start = text:find(needle, from, true)
		if not start then return found end
		found, from = start, start + 1
	end
end




-- ======================================
-- ======================================
-- ======= 2/ Data and settings =========
-- ======================================
-- ======================================

--- Turns the decoded data into lookup tables. Once per data file.
--- @param data table Decoded typography.json.
--- @return table rules
function M.compile(data)
	assert(type(data) == "table" and type(data.languages) == "table" and type(data.code) == "table",
		"typography: malformed data")
	local rules = { data = data, code = {}, after_sign = {}, letters = {} }
	for _, name in ipairs({ "no_break", "signs", "before_opening", "before_closing", "sentence_ends",
		"before_spaced_sign", "before_glued_sign" }) do
		rules[name] = set_of(assert(data[name], "typography: the data lacks " .. name))
	end
	for sign, followers in pairs(data.after_sign) do rules.after_sign[sign] = set_of(followers) end
	for _, name in ipairs({ "word_chars", "after_apostrophe", "after_ellipsis", "spread_openers" }) do
		rules.code[name] = set_of(assert(data.code[name], "typography: the data lacks code." .. name))
	end
	for _, name in ipairs({ "string_prefixes", "url_schemes" }) do
		local set = {}
		for _, word in ipairs(assert(data.code[name], "typography: the data lacks code." .. name)) do set[word] = true end
		rules.code[name] = set
	end
	return rules
end

local Engine = {}
Engine.__index = Engine

--- Creates the rules with their memory of the current text.
--- @param rules table M.compile's result.
--- @param settings table { language, apostrophe, quotes, spaces, ellipsis, dashes } (hotstrings.typography).
--- @return table engine :typed(), :hold(), :forget(), :undone()
function M.new(rules, settings)
	local profile = rules.data.languages[settings.language]
	if type(profile) ~= "table" then
		error("typography: unknown language " .. tostring(settings.language), 2)
	end
	local concerned = set_of("'\" ?!:;.{}\n\r" .. rules.data.no_break .. "«»")
	local engine = setmetatable({ rules = rules, settings = settings, profile = profile, concerned = concerned }, Engine)
	engine:forget()
	return engine
end




-- ======================================
-- ======================================
-- ======= 3/ Memory ====================
-- ======================================
-- ======================================

--- Forgets everything: the caret went elsewhere.
function Engine:forget()
	self.held = ""
	self.held_is_fresh = false
	self.provisional = nil
	self.last = nil
	self.kept = nil
	self.spaced_quote = false
	self.quote_open = false
	self.quote_open_on_line = false
	self.braces = 0
end

--- Keeps the text a buffer reset is about to forget although the caret does
--- not move.
--- @param buffer string The buffer before the reset.
function Engine:hold(buffer)
	local chars, count = split(self.held .. buffer)
	local first = math.max(1, count - self.rules.data.context_chars + 1)
	self.held = table.concat(chars, "", first, count)
	self.held_is_fresh = true
end

--- Records that Backspace just undid an edit: its place is left alone.
--- @param erase string The text given back, the edit's `erase`.
function Engine:undone(erase)
	if self.last ~= nil and self.last.erase == erase then self.kept = self.last end
	self.last = nil
end

--- Whether an edit starting after `before` touches the place an undo restored.
local function is_kept(self, full, before)
	local kept = self.kept
	if kept == nil then return false end
	local found = last_find(full, kept.before .. kept.erase)
	-- A shorter beginning is the whole text before the place.
	if found == nil or (kept.is_whole and found > 1) then return false end
	return #before < found - 1 + #kept.before + #kept.erase and #full > found - 1 + #kept.before
end

--- What recognises the place of an edit: the end of the text before it and what
--- the edit takes away.
local function place_of(text, erase)
	local chars, count = split(text)
	return { before = table.concat(chars, "", math.max(1, count - PLACE_CHARS + 1), count), erase = erase,
		is_whole = count < PLACE_CHARS }
end




-- ======================================
-- ======================================
-- ======= 4/ Characters, words =========
-- ======================================
-- ======================================

--- Whether a character is a letter of the data's ranges.
local function is_letter(self, char)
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

local function ends_name(self, char)
	return is_letter(self, char) or is_digit(char) or char == "_"
end

--- Where the letters that end at `last` start.
local function letters_start(self, chars, last)
	local first = last + 1
	while first > 1 and is_letter(self, chars[first - 1]) do first = first - 1 end
	return first
end

--- Where the word that ends at `last` starts; every space, no-break ones
--- included, separates words.
local function word_start(self, chars, last)
	local first = last + 1
	while first > 1 do
		local char = chars[first - 1]
		if char == " " or char == "\t" or LINE_BREAKS[char] or self.rules.no_break[char] then break end
		first = first - 1
	end
	return first
end

--- Whether the word chars[first..last] is a path, an address, a file name or
--- an identifier.
local function is_code_word(self, chars, first, last)
	for index = first, last do
		local char = chars[index]
		if self.rules.code.word_chars[char] then return true end
		if index > first then
			if char == "(" and ends_name(self, chars[index - 1]) then return true end
			if char == "." and index < last and ends_name(self, chars[index - 1])
				and ends_name(self, chars[index + 1]) then
				return true
			end
		end
	end
	return false
end

--- Where the line that ends at `last` starts.
local function line_start(chars, last)
	local first = last + 1
	while first > 1 and not LINE_BREAKS[chars[first - 1]] do first = first - 1 end
	return first
end

--- Whether the text reached the length where its beginning is no longer seen.
local function is_truncated(self, count)
	return count >= self.rules.data.context_chars
end

--- Whether a quotation or a leading apostrophe can start after `prev`.
local function opens_word(self, prev, start_known)
	if prev == nil then return start_known end
	return prev == " " or prev == "\t" or LINE_BREAKS[prev] == true or self.rules.no_break[prev] == true
		or self.rules.before_opening[prev] == true
end

--- Whether a quote right after `prev` closes; left alone there, it is an inch mark.
local function closes_after(self, prev)
	return is_letter(self, prev) or is_digit(prev) or (prev ~= nil and self.rules.before_closing[prev] == true)
end




-- ======================================
-- ======================================
-- ======= 5/ Code ======================
-- ======================================
-- ======================================

--- The quotes still open before the caret. `straight`: inside a `"…"` left
--- straight; `straight_on_line`: the line holds one (an inch mark does not count).
local function open_quotes(self, chars, count)
	local profile = self.profile
	-- The opening quote may lie before what a long text still shows.
	local outer = is_truncated(self, count) and self.quote_open
	local outer_on_line = outer and self.quote_open_on_line
	local inner, straight, straight_on_line = 0, false, false
	for index = 1, count do
		local char = chars[index]
		if LINE_BREAKS[char] then
			outer_on_line, inner, straight, straight_on_line = false, 0, false, false
		elseif char == profile.quote_open or char == profile.quote_close then
			outer = char == profile.quote_open
			outer_on_line = outer
		elseif char == profile.inner_open then
			inner = inner + 1
		elseif char == profile.inner_close then
			inner = math.max(0, inner - 1)
		elseif char == '"' and (straight or not closes_after(self, chars[index - 1])) then
			straight = not straight
			straight_on_line = true
		end
	end
	return { outer = outer, outer_on_line = outer_on_line, inner = inner, straight = straight,
		straight_on_line = straight_on_line }
end

--- The `{` still open, for a text that ends with a brace or is short; a smiley's
--- is not one.
local function open_braces(self, chars, count)
	if is_truncated(self, count) then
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
			calls[depth] = index > first and ends_name(self, chars[index - 1])
		elseif chars[index] == ")" and depth > 0 then
			depth = depth - 1
		end
	end
	for index = 1, depth do
		if calls[index] then return true end
	end
	return false
end

--- Whether the caret is in code: braces, a fence, a marked line or a formula.
local function is_code(self, text, chars, count, start_known)
	local braces = is_truncated(self, count) and self.braces or open_braces(self, chars, count)
	if braces > 0 then return true end
	local fences, from = 0, 1
	while true do
		local _, stop = text:find(FENCE, from, true)
		if not stop then break end
		fences, from = fences + 1, stop + 1
	end
	if fences % 2 == 1 then return true end
	if self.settings.quotes and open_quotes(self, chars, count).straight then return true end
	local first = line_start(chars, count)
	local line = table.concat(chars, "", first, count)
	if (first > 1 or start_known) and line:find("^[ \t]*=") then return true end
	for _, marker in ipairs(self.rules.data.code.line_markers) do
		if line:find(marker, 1, true) then return true end
	end
	return is_in_call(self, chars, first, count)
end

--- Whether chars[1..last] ends with the prefix of a string literal (`f`, `rb`).
local function is_string_prefix(self, chars, last)
	local first = letters_start(self, chars, last)
	return self.rules.code.string_prefixes[table.concat(chars, "", first, last):lower()] == true
		and chars[first - 1] ~= self.rules.data.apostrophe
end

--- Whether `'` after the last character closes a `'…'` that was left straight.
local function closes_straight_quote(self, chars, count)
	local open = false
	for index = line_start(chars, count), count do
		if chars[index] == "'" then
			local prev = chars[index - 1]
			if open then
				open = false
			elseif is_letter(self, prev) then
				open = is_string_prefix(self, chars, index - 1)
			else
				open = not is_digit(prev)
			end
		end
	end
	if not open then return false end
	-- « 'tain, j' »: one letter after a space is an elision, not the end of a quotation.
	return count - letters_start(self, chars, count) + 1 > 1 or chars[count - 1] ~= " "
end




-- ======================================
-- ======================================
-- ======= 6/ Rules =====================
-- ======================================
-- ======================================

local function edit_of(kind, erase, insert)
	return { kind = kind, erase = erase, insert = insert, undoable = true }
end

--- Confirms, completes or takes back the provisional conversion.
local function settle(self, char, text)
	local held = self.provisional
	if held == nil then return nil end
	self.provisional = nil
	if not ends_with(text, held.tail) then return nil end
	local code = self.rules.code
	local refuted = false
	if held.kind == "leading" then
		local mark = is_digit(char) and self.rules.data.apostrophe
			or is_letter(self, char) and self.profile.leading_apostrophe or ""
		if mark == "" then return nil end
		return edit_of("apostrophe", held.tail .. char, mark .. char)
	elseif held.kind == "quote" then
		refuted = char == '"'
	elseif held.kind == "apostrophe" then
		refuted = code.after_apostrophe[char] == true
	elseif held.kind == "ellipsis" then
		refuted = code.after_ellipsis[char] == true or (is_digit(held.detail) and is_digit(char))
			or (code.spread_openers[held.detail] == true and is_letter(self, char))
	elseif not (char == " " or char == "\t" or LINE_BREAKS[char] or self.rules.no_break[char]) then
		if (self.rules.after_sign[held.detail] or {})[char] then
			self.provisional = { kind = held.kind, tail = held.tail .. char, original = held.original .. char,
				detail = held.detail }
			return nil
		end
		refuted = true
	end
	if not refuted then return nil end
	return { kind = "restore", erase = held.tail .. char, insert = held.original .. char, undoable = false }
end

--- `'`: an apostrophe after a letter, provisional at a word start.
local function apostrophe(self, chars, count, start_known)
	local prev = chars[count]
	if opens_word(self, prev, start_known) or prev == "[" then
		self.provisional = { kind = "leading", tail = "'", original = "'", detail = "" }
		return nil
	end
	if not is_letter(self, prev) or is_string_prefix(self, chars, count)
		or is_code_word(self, chars, word_start(self, chars, count), count)
		or closes_straight_quote(self, chars, count) then
		return nil
	end
	local mark = self.rules.data.apostrophe
	self.provisional = { kind = "apostrophe", tail = mark, original = "'", detail = "" }
	return edit_of("apostrophe", "'", mark)
end

--- `"`: opens or closes according to what precedes it.
local function quote(self, chars, count, start_known)
	local profile = self.profile
	local prev = chars[count]
	local open = open_quotes(self, chars, count)
	if open.straight_on_line then return nil end
	if opens_word(self, prev, start_known) then
		if prev == "(" and ends_name(self, chars[count - 1]) then return nil end
		-- « -m "message" »: the value of a command's option.
		if prev == " " and table.concat(chars, "", word_start(self, chars, count - 1), count - 1):find("^%-+%a") then
			return nil
		end
		-- The user puts spaces inside the quotes: this one closes. A quotation
		-- opened in an earlier paragraph closes only where a sentence ends.
		local ends_sentence = count > 1 and self.rules.sentence_ends[chars[count - 1]] == true
		if prev == " " and self.spaced_quote and (open.outer_on_line or (open.outer and ends_sentence)) then
			return edit_of("quotes", ' "', profile.quote_space .. profile.quote_close)
		end
		if open.outer_on_line and profile.inner_open ~= "" then
			if open.inner > 0 then return nil end
			return edit_of("quotes", '"', profile.inner_open)
		end
		local insert = profile.quote_open .. profile.quote_space
		self.provisional = { kind = "quote", tail = insert, original = '"', detail = "" }
		return edit_of("quotes", '"', insert)
	end
	if not closes_after(self, prev) then return nil end
	if profile.inner_close ~= "" and open.inner > 0 then return edit_of("quotes", '"', profile.inner_close) end
	return open.outer and edit_of("quotes", '"', profile.quote_space .. profile.quote_close) or nil
end

--- A space of any kind after `«` and its own space: the user's habit, not doubled.
local function after_quote(self, chars, count, typed)
	local profile = self.profile
	local prev = chars[count]
	if profile.quote_space == "" or not (self.settings.spaces or self.settings.quotes) then return nil end
	if prev == nil or not self.rules.no_break[prev] or chars[count - 1] ~= profile.quote_open then return nil end
	if typed == " " then self.spaced_quote = true end
	return edit_of("spaces", prev .. typed, prev)
end

--- Whether `sign` typed right after chars[1..last] is punctuation of a prose word.
local function takes_glued_sign(self, chars, last, sign)
	local prev = chars[last]
	if not (is_letter(self, prev) or is_digit(prev) or (prev ~= nil and self.rules.before_glued_sign[prev])) then
		return false
	end
	local first = word_start(self, chars, last)
	if is_code_word(self, chars, first, last) then return false end
	if sign ~= ":" then return true end
	-- A drive letter, an emoji code or an address, a URL scheme.
	local word = table.concat(chars, "", first, last)
	return not word:find("^%a$") and not word:find(":", 1, true)
		and not self.rules.code.url_schemes[word:lower()]
end

--- A sign: the typed space before it becomes the no-break one, or it gets its own.
local function sign_rule(self, chars, count, sign)
	local space = self.profile.sign_spaces[sign]
	if space == nil then return nil end
	local typed
	if chars[count] == " " then
		local prev = chars[count - 1]
		if not (is_letter(self, prev) or is_digit(prev) or (prev ~= nil and self.rules.before_spaced_sign[prev])) then
			return nil
		end
		typed = " " .. sign
	else
		if not takes_glued_sign(self, chars, count, sign) then return nil end
		-- « 12:30 »: a number takes its space only once a space follows the colon.
		if sign == ":" and table.concat(chars, "", word_start(self, chars, count), count):find("^%d+$") then
			return nil
		end
		typed = sign
	end
	self.provisional = { kind = "sign", tail = space .. sign, original = typed, detail = sign }
	return edit_of("spaces", typed, space .. sign)
end

--- Whether the text ends with `--` standing between spaces or at a line start.
local function is_dash(chars, count, start_known)
	if chars[count - 1] ~= "-" then return false end
	local prev = chars[count - 2]
	if prev == nil then return start_known end
	return prev == " " or LINE_BREAKS[prev] == true
end

--- A space: doubled after an opening quote, or what settles a glued sign or a dash.
local function space_rule(self, chars, count, start_known)
	local prev = chars[count]
	if prev == nil then return nil end
	if prev == "-" then
		if not (self.settings.dashes and is_dash(chars, count, start_known)) then return nil end
		return edit_of("dashes", "-- ", self.rules.data.dash .. " ")
	end
	if self.rules.no_break[prev] then return after_quote(self, chars, count, " ") end
	if not self.settings.spaces or not self.rules.signs[prev] then return nil end
	-- « étape 1: »: the no-break space a glued sign still lacks once its space confirms it.
	local space = self.profile.sign_spaces[prev]
	if space == nil or not takes_glued_sign(self, chars, count - 1, prev) then return nil end
	return edit_of("spaces", prev .. " ", space .. prev .. " ")
end

--- `»`: the no-break space before it.
local function before_quote(self, chars, count, char)
	local prev = chars[count]
	local insert = self.profile.quote_space .. char
	if prev == " " then return edit_of("spaces", " " .. char, insert) end
	if prev == nil or self.rules.no_break[prev] or LINE_BREAKS[prev] then return nil end
	return edit_of("spaces", char, insert)
end

--- The third dot of `...`.
local function dots(self, chars, count)
	if chars[count] ~= "." or chars[count - 1] ~= "." then return nil end
	local last = count - 2
	local prev = chars[last]
	local first = word_start(self, chars, last)
	if chars[first] == "[" and first <= last then first = first + 1 end
	if prev == "." or is_code_word(self, chars, first, last) then return nil end
	local mark = self.rules.data.ellipsis
	-- « [...a, ...b] »: what a comma separates counts as following it.
	local is_after_comma = prev == " " and chars[last - 1] == ","
	self.provisional = { kind = "ellipsis", tail = mark, original = "...",
		detail = is_after_comma and "," or prev or "" }
	return edit_of("ellipsis", "...", mark)
end

--- Remembers whether a quotation is open, for a text longer than the context.
local function note_quote(self, insert)
	if insert == self.profile.quote_open .. self.profile.quote_space then
		self.quote_open, self.quote_open_on_line = true, true
	elseif insert == self.profile.quote_space .. self.profile.quote_close then
		self.quote_open, self.quote_open_on_line = false, false
	else
		return
	end
	self.spaced_quote = false
end

--- The rule of the typed character.
local function convert(self, char, text, start_known)
	if LINE_BREAKS[char] then
		self.quote_open_on_line = false
		return nil
	end
	local chars, count = split(text)
	if char == "{" or char == "}" then
		chars[count + 1] = char
		self.braces = open_braces(self, chars, count + 1)
		return nil
	end
	local on, profile = self.settings, self.profile
	local edit = nil
	if char == "'" then
		edit = on.apostrophe and apostrophe(self, chars, count, start_known) or nil
	elseif char == '"' then
		edit = on.quotes and quote(self, chars, count, start_known) or nil
	elseif char == " " then
		edit = space_rule(self, chars, count, start_known)
	elseif self.rules.no_break[char] then
		edit = after_quote(self, chars, count, char)
	elseif char == "." then
		edit = on.ellipsis and dots(self, chars, count) or nil
	elseif on.spaces and self.rules.signs[char] then
		edit = sign_rule(self, chars, count, char)
	elseif on.spaces and profile.quote_space ~= "" then
		if char == profile.quote_open then
			edit = edit_of("spaces", char, char .. profile.quote_space)
		elseif char == profile.quote_close then
			edit = before_quote(self, chars, count, char)
		end
	end
	if edit == nil then return nil end
	if is_code(self, text, chars, count, start_known) then
		self.provisional = nil
		return nil
	end
	if edit.kind == "quotes" then note_quote(self, edit.insert) end
	return edit
end

--- Answers one typed character.
--- @param char string What the key typed.
--- @param before string|function The buffer before it, or a function giving it.
--- @param before_is_empty boolean Whether that buffer is empty.
--- @param start_known boolean Whether that buffer begins at a word start.
--- @return table|nil edit { kind, erase, insert, undoable }: `erase` ends with
---   the typed character; Backspace must not undo an edit that is not undoable.
function Engine:typed(char, before, before_is_empty, start_known)
	if before_is_empty then
		if not self.held_is_fresh and self.held ~= "" then self:forget() end
		self.held_is_fresh = false
	end
	self.last = nil
	if self.provisional == nil and not self.concerned[char] then return nil end
	local text = type(before) == "function" and before() or before
	if start_known then text = self.held .. text end
	local edit = settle(self, char, text) or convert(self, char, text, start_known)
	if edit == nil or not edit.undoable then return edit end
	local full = text .. char
	local remaining = full:sub(1, #full - #edit.erase)
	if is_kept(self, full, remaining) then
		self.provisional = nil
		return nil
	end
	self.last = place_of(remaining, edit.erase)
	return edit
end

return M

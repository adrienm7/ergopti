--- common/hotstrings/engine/dynamic/typography/init.lua

--- ==============================================================================
--- MODULE: Typography While Typing (shared)
--- DESCRIPTION:
--- The rules of design page typography.md for the macOS and Linux drivers: given
--- the text before the caret and the character just typed, the edit that makes
--- them typographic. The Windows port (hotstrings/engine/dynamic/typography/typography.ahk)
--- and the browser port (hotstrings-web typography/) replay the same vectors,
--- common/tests/corpus/hotstrings/typography.cases.json. The rules of each
--- character are in typography/rules.lua, what they read in text.lua and code.lua.
---
--- FEATURES & RATIONALE:
--- 1. Pure: no I/O and no logging. The data is the decoded
---    common/hotstrings/data/typography.json, the settings are the caller's.
--- 2. A character outside the few the rules concern costs one lookup, so the
---    text before the caret is asked for (a function) only when a rule reads it.
--- 3. A sign converted from a typed space stays provisional: the next character
---    confirms it or gives the typed text back.
--- 4. hold() keeps the text a buffer reset forgets while the caret stays where
---    it is (a pause in typing), so a quote still finds its opening one. It stays
---    kept when Backspace empties the buffer again; a caret that moves calls forget().
--- ==============================================================================

local M = {}

local Text = require("hotstrings.engine.dynamic.typography.text")
local Code = require("hotstrings.engine.dynamic.typography.code")
local Rules = require("hotstrings.engine.dynamic.typography.rules")

-- How many characters before a restored place identify it.
local PLACE_CHARS = 32




-- ======================================
-- ======================================
-- ======= 1/ Data and settings =========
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
		rules[name] = Text.set_of(assert(data[name], "typography: the data lacks " .. name))
	end
	for sign, followers in pairs(data.after_sign) do rules.after_sign[sign] = Text.set_of(followers) end
	for _, name in ipairs({ "word_chars", "after_apostrophe", "after_ellipsis", "spread_openers" }) do
		rules.code[name] = Text.set_of(assert(data.code[name], "typography: the data lacks code." .. name))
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
	local engine = setmetatable({ rules = rules, settings = settings, profile = profile,
		by_char = Rules.dispatch(rules, settings, profile) }, Engine)
	engine.before_opening, engine.before_closing = Text.quote_sides(rules, profile)
	engine:forget()
	return engine
end




-- ======================================
-- ======================================
-- ======= 2/ Memory ====================
-- ======================================
-- ======================================

--- Where `needle` last starts in a text, or nil.
local function last_find(text, needle)
	local found, from = nil, 1
	while true do
		local start = text:find(needle, from, true)
		if not start then return found end
		found, from = start, start + 1
	end
end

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
	-- The first hold after an edit: what an undo of that edit returns to.
	if self.last ~= nil and self.last.held_before == nil then self.last.held_before = self.held end
	local chars, count = Text.split(self.held .. buffer)
	local first = math.max(1, count - self.rules.data.context_chars + 1)
	self.held = table.concat(chars, "", first, count)
	self.held_is_fresh = true
end

--- Records that Backspace just undid an edit: its place is left alone.
--- @param erase string The text given back, the edit's `erase`.
function Engine:undone(erase)
	local last = self.last
	if last ~= nil and last.erase == erase then
		self.kept = last
		-- The driver puts back the text before the edit too: what the layer took
		-- over from it, and the quotation the edit opened or closed, are undone.
		if last.held_before ~= nil then self.held = last.held_before end
		self.quote_open, self.quote_open_on_line = last.quote_open, last.quote_open_on_line
	end
	self.last = nil
end

--- Records that Backspace erased one character before the caret.
--- @param char string|nil The character the driver removed from its own text, nil
---   when its text was already empty and the layer's held text ends on screen.
--- @param left_empty boolean|nil Whether that Backspace emptied the driver's text:
---   the caret is back where the held text ends, which still precedes it.
function Engine:erased(char, left_empty)
	if char ~= nil and left_empty then self.held_is_fresh = true end
	self.provisional = nil
	self.last = nil
	if char == nil then
		local chars, count = Text.split(self.held)
		char = chars[count]
		self.held = table.concat(chars, "", 1, count - 1)
	end
	if char == self.profile.quote_open and char ~= self.profile.quote_close then
		self.quote_open, self.quote_open_on_line = false, false
	end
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
	local chars, count = Text.split(text)
	return { before = table.concat(chars, "", math.max(1, count - PLACE_CHARS + 1), count), erase = erase,
		is_whole = count < PLACE_CHARS }
end




-- ======================================
-- ======================================
-- ======= 3/ Typing ====================
-- ======================================
-- ======================================

--- Remembers whether a quotation is open, for a text longer than the context.
local function note_quote(self, insert)
	-- The two marks may be the same one: only an opening one awaits what follows.
	local held = self.provisional
	if held ~= nil and held.kind == "quote" then
		self.quote_open, self.quote_open_on_line = true, true
	elseif insert == self.profile.quote_space .. self.profile.quote_close then
		self.quote_open, self.quote_open_on_line = false, false
	else
		return
	end
	self.spaced_quote = false
end

--- A closing mark typed by hand ends the quotation too, though no quote rule
--- wrote it. Where one mark both opens and closes, only the rules can tell.
local function note_typed_mark(self, char)
	local mark = self.profile.quote_close
	if char == mark and mark ~= self.profile.quote_open then
		self.quote_open, self.quote_open_on_line = false, false
	end
end

--- The rule of the typed character, unless the caret is in code.
local function convert(self, char, text, start_known)
	local rule = self.by_char[char]
	if rule == nil then return nil end
	local chars, count = Text.split(text)
	local edit = rule(self, chars, count, start_known, char)
	if edit == nil then return nil end
	if Code.is_code(self, text, chars, count, start_known) then
		self.provisional = nil
		return nil
	end
	if edit.kind == "quotes" then note_quote(self, edit.insert) end
	return edit
end

--- The text before the caret: what a reset forgot, then the buffer, until the
--- buffer alone fills the context.
local function with_held(self, buffer)
	if self.held == "" then return buffer end
	local limit = self.rules.data.context_chars
	local _, count = Text.split(buffer)
	return count < limit and self.held .. buffer or buffer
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
	note_typed_mark(self, char)
	if self.provisional ~= nil and not Text.is_single(char) then self.provisional = nil end
	if self.provisional == nil and self.by_char[char] == nil then return nil end
	local buffer = type(before) == "function" and before() or before
	local text = with_held(self, buffer)
	local quote_open, quote_open_on_line = self.quote_open, self.quote_open_on_line
	local edit = Rules.settle(self, char, text) or convert(self, char, text, start_known)
	if edit == nil or not edit.undoable then return edit end
	local full = text .. char
	local remaining = full:sub(1, #full - #edit.erase)
	if is_kept(self, full, remaining) then
		self.provisional = nil
		return nil
	end
	self.last = place_of(remaining, edit.erase)
	self.last.quote_open, self.last.quote_open_on_line = quote_open, quote_open_on_line
	-- After a pause the edit may reach into the held text: the buffer that
	-- follows it then holds that part.
	if #edit.erase > #buffer + #char then self.held = remaining end
	return edit
end

return M

--- _shared/keyboard/engine/wrap_symbol_input.lua

--- ==============================================================================
--- MODULE: Wrap Symbol Input
--- DESCRIPTION:
--- Decides whether the text typed in an « add a wrap symbol » dialog is one
--- symbol: exactly one user-perceived character. An emoji with its skin tone,
--- a ZWJ sequence, a flag, a keycap or a letter with combining accents is one
--- character of several code points; two letters are two.
---
--- FEATURES & RATIONALE:
--- 1. One rule for the dialog and the store: the macOS and Linux dialogs keep
---    OK disabled until it holds, the menus re-check the answer, and the shared
---    preference projection (_shared/menu/engine/wrap_preferences.lua) admits
---    a stored custom pair by it. The Windows port is WrapSymbols_IsSingleSymbol
---    over _TextCaretSteps.
--- 2. The character count is the caret-step rule every driver already shares
---    for its hotstring Undo, pinned by
---    _shared/tests/corpus/hotstrings/caret_steps_vectors.json, which both Lua
---    suites replay against this module too. Control characters are refused:
---    a tab or a line break is no symbol.
--- 3. Pure and dependency-light, so the Linux GTK dialog host can load it.
--- ==============================================================================

local M = {}

local Utf8 = require("core.lifecycle.engine.compat.utf8")

--- Code point ranges that extend the character before them (caret-step rule),
--- sorted; the macOS dialog script receives them as they are.
M.CLUSTER_EXTENDERS = {
	{ 0x0300, 0x036F }, { 0x1AB0, 0x1AFF }, { 0x1DC0, 0x1DFF }, { 0x20D0, 0x20FF },
	{ 0xFE00, 0xFE0F }, { 0xFE20, 0xFE2F }, { 0x1F3FB, 0x1F3FF }, { 0xE0020, 0xE007F },
	{ 0xE0100, 0xE01EF },
}
local ZERO_WIDTH_JOINER = 0x200D
local REGIONAL_INDICATOR_FIRST, REGIONAL_INDICATOR_LAST = 0x1F1E6, 0x1F1FF

--- Whether a code point extends the character before it.
--- @param code integer
--- @return boolean
local function extends_cluster(code)
	if code == ZERO_WIDTH_JOINER then return true end
	for _, range in ipairs(M.CLUSTER_EXTENDERS) do
		if code >= range[1] and code <= range[2] then return true end
	end
	return false
end

--- Counts the user-perceived characters of a text; "\r\n" is one.
--- @param text string
--- @return integer|nil count Nil when the text is not valid UTF-8.
function M.count(text)
	if type(text) ~= "string" or Utf8.len(text) == nil then return nil end
	local count, previous, regional_open, after_joiner = 0, nil, false, false
	for _, code in Utf8.codes(text) do
		local regional = code >= REGIONAL_INDICATOR_FIRST and code <= REGIONAL_INDICATOR_LAST
		local joins = previous ~= nil and (extends_cluster(code) or after_joiner
			or (previous == 0x0D and code == 0x0A) or (regional and regional_open))
		if not joins then count = count + 1 end
		-- A flag is a PAIR of regional indicators: the third starts a new flag.
		regional_open = regional and not (joins and regional_open)
		after_joiner = code == ZERO_WIDTH_JOINER
		previous = code
	end
	return count
end

--- Whether a text holds a C0 or C1 control character.
--- @param text string Valid UTF-8.
--- @return boolean
local function has_control(text)
	for _, code in Utf8.codes(text) do
		if code < 0x20 or (code >= 0x7F and code <= 0x9F) then return true end
	end
	return false
end

--- Whether a text is one wrap symbol: exactly one user-perceived character,
--- with no control character.
--- @param text any
--- @return boolean
function M.is_symbol(text)
	return M.count(text) == 1 and not has_control(text)
end

--- Whether a dialog answer may be accepted: one symbol, or nothing when the
--- dialog asks for an optional closing symbol (empty means symmetric).
--- @param text any
--- @param allow_empty boolean
--- @return boolean
function M.accepts(text, allow_empty)
	if allow_empty and text == "" then return true end
	return M.is_symbol(text)
end

return M

--- layouts/engine/xkb_keymap.lua

--- ==============================================================================
--- MODULE: XKB Keymap Parser (Linux)
--- DESCRIPTION:
--- Turns the text of an XKB keymap — what `xkbcli dump-keymap-x11` and
--- `dump-keymap-wayland` print — into the mapping injection needs: which
--- keycode, at which level, produces which keysym.
---
--- WHY THIS EXISTS:
--- uinput sends KEYCODES. The compositor then applies the user's XKB layout on
--- top, identically under X11 and Wayland, and that layer is the only one there
--- is. So typing a CHARACTER means solving the inverse problem — character to
--- (keycode, level) under the layout that is actually loaded — and there is
--- exactly one authority for what that layout is: the server's own keymap.
---
--- Assuming US, which is what ydotool does, produces gibberish on AZERTY, BÉPO,
--- Dvorak and German the moment a replacement contains anything but a-z. This
--- driver's replacements are overwhelmingly accented French, so that is not an
--- edge case here, it is the common path.
---
--- WHAT IT DELIBERATELY DOES NOT DO:
--- It does not resolve keysyms to characters. A keysym name is an X11 protocol
--- constant, a character is Unicode, and the mapping between them belongs to
--- libxkbcommon — see platform/input/keysym.lua. Keeping the two apart is what lets this
--- half be a pure function over text, testable from a fixture with no display
--- server anywhere.
---
--- FEATURES & RATIONALE:
--- 1. Both `key <X> { [ a, A ] }` and the `symbols[Group1]= [ … ]` long form are
---    parsed. Real dumps contain both, in the same file, and a parser that knows
---    only the short one silently drops every key that carries an explicit type
---    — which on a French layout includes most of the interesting ones.
--- 2. Every group is read, and the caller names the active one. A multi-group
---    keymap is a user who switches layouts with a hotkey; injecting into
---    group 1 while group 2 is active types the wrong characters. parse(text,
---    group) answers for that group, and a key that defines fewer groups wraps
---    the index the way XKB's default (GroupsWrap) does. The default is group 1.
--- 4. The real grammar, not the common spelling: a group list is an item of
---    the key's braces at depth 0 (`[ … ]`, the n-th one being group n, or
---    `symbols[Group2]= [ … ]` / `symbols[2]= [ … ]`), so `type[Group1]=` and
---    `actions[…]` are never read as keysyms; `alias <A> = <B>;` names resolve;
---    and a level holding several keysyms (`{ a, b }`, libxkbcommon 1.8) is one
---    level no single press types, not two levels.
--- 3. The X11-to-evdev offset is applied here, once. XKB keycodes are evdev
---    keycodes plus 8, and that constant re-derived at a call site is a
---    keyboard that types eight keys to the left.
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")
local TextUtils = require("core.text.engine.utils_core")

local Logger = require("core.logger.engine.shim")
local Keysym = require("platform.input.keysym")

local LOG = "layouts.engine.xkb_keymap"




-- ==============================================
-- ==============================================
-- ======= 1/ Constants =========================
-- ==============================================
-- ==============================================

--- XKB keycodes are evdev keycodes offset by 8, because the X11 protocol
--- reserves codes 0-7. The kernel reports 30 for KEY_A and the keymap calls the
--- same key 38.
M.EVDEV_OFFSET = 8

--- The keysym name a keymap uses for "this level produces nothing".
local NO_SYMBOL = "NoSymbol"

--- Levels, and the modifiers that select them on the standard four-level types.
--- Level 5 and above exist (the "level5" types some layouts use) and are
--- deliberately absent: this driver would have to synthesise a modifier it
--- cannot name portably, and returning nothing is better than pressing something
--- arbitrary.
M.LEVEL_MODIFIERS = {
	[1] = {},
	[2] = { "shift" },
	[3] = { "altgr" },
	[4] = { "shift", "altgr" },
}

--- Highest level this module will report.
M.MAX_LEVEL = 4




-- ==============================================
-- ==============================================
-- ======= 2/ Block extraction ==================
-- ==============================================
-- ==============================================

--- Finds the byte after a quoted string without interpreting its contents.
--- @param text string
--- @param start integer Opening quote position.
--- @return integer Position after the closing quote, past the text when unfinished.
local function skip_quoted_string(text, start)
	local i = start + 1
	while i <= #text do
		local c = text:sub(i, i)
		if c == "\\" then
			i = i + 2
		elseif c == '"' then
			return i + 1
		else
			i = i + 1
		end
	end
	return i
end

--- Reads the first brace-balanced body of a text, from a position on.
--- @param text string
--- @param from integer
--- @return string|nil body Without its outer braces.
--- @return integer|nil close Position of the closing brace.
local function braced(text, from)
	local open
	local depth, i = 0, from
	while i <= #text do
		local c = text:sub(i, i)
		if c == '"' then
			i = skip_quoted_string(text, i)
		else
			if c == "{" then
				open = open or i
				depth = depth + 1
			elseif open and c == "}" then
				depth = depth - 1
				if depth == 0 then return text:sub(open + 1, i - 1), i end
			end
			i = i + 1
		end
	end
	return nil
end

--- Extracts the body of a named top-level block, brace-balanced.
---
--- A pattern match cannot do this: every block contains nested braces, so
--- `xkb_symbols "…" {(.-)}` stops at the first inner closing brace and returns
--- the type definitions instead of the symbols. Quoted names and metadata are
--- not structural keywords or braces, including escaped quotes in a string.
--- @param text string Whole keymap dump.
--- @param name string Block name, e.g. "xkb_symbols".
--- @return string|nil The block body without its outer braces.
function M.block(text, name)
	if type(text) ~= "string" then return nil end
	local i = 1
	while i <= #text do
		if text:sub(i, i) == '"' then
			i = skip_quoted_string(text, i)
		elseif text:sub(i, i + #name - 1) == name then
			return (braced(text, i))
		else
			i = i + 1
		end
	end
	return nil
end




-- ==============================================
-- ==============================================
-- ======= 3/ Parsing ===========================
-- ==============================================
-- ==============================================

--- Reads the `<NAME> = N;` table out of the keycodes block.
--- @param text string Whole keymap dump.
--- @return table name → evdev keycode.
function M.parse_keycodes(text)
	local codes = {}
	local body = M.block(text, "xkb_keycodes")
	if not body then
		Logger.warn(LOG, "No xkb_keycodes block — the dump is not a keymap.")
		return codes
	end
	for name, value in body:gmatch("<([^<>%s]+)>%s*=%s*(%d+)%s*;") do
		local evdev = tonumber(value) - M.EVDEV_OFFSET
		if evdev >= 0 then codes[name] = evdev end
	end
	-- An alias names the same key twice (`alias <AC12> = <BKSL>;`); a symbols
	-- block may use either name. Aliases of aliases are resolved too.
	local aliases = {}
	for alias, target in body:gmatch("alias%s+<([^<>%s]+)>%s*=%s*<([^<>%s]+)>%s*;") do aliases[alias] = target end
	for alias in pairs(aliases) do
		local target, seen = aliases[alias], {}
		while codes[target] == nil and aliases[target] ~= nil and not seen[target] do
			seen[target] = true
			target = aliases[target]
		end
		if codes[alias] == nil and codes[target] ~= nil then codes[alias] = codes[target] end
	end
	return codes
end

--- Counts the pairs of a non-array table.
--- @param t table
--- @return integer
local count_pairs = TableUtil.count

--- Splits text at the commas outside quotes, brackets, braces and parentheses.
--- @param text string A part of a block, whose quotes are finished.
--- @return table Array of trimmed items.
local function split_items(text)
	local items, depth, start, i = {}, 0, 1, 1
	while i <= #text do
		local c = text:sub(i, i)
		if c == '"' then
			i = skip_quoted_string(text, i)
		else
			if c == "[" or c == "{" or c == "(" then depth = depth + 1
			elseif c == "]" or c == "}" or c == ")" then depth = depth - 1
			elseif c == "," and depth == 0 then
				items[#items + 1] = TextUtils.trim(text:sub(start, i - 1))
				start = i + 1
			end
			i = i + 1
		end
	end
	items[#items + 1] = TextUtils.trim(text:sub(start))
	return items
end

--- Splits one keysym list — the text between `[` and `]` — into level order.
--- @param list string
--- @return table Array of keysym names; NoSymbol, an empty level and a level of
---   several keysyms (`{ a, b }`) become false.
local function split_levels(list)
	local levels = {}
	for index, entry in ipairs(split_items(list)) do
		-- libxkbcommon 1.13 writes keysyms by number (`0x61`); the readers of
		-- this table compare names, so a numeric keysym takes its canonical name
		-- and stays numeric only where no name is known.
		local numeric = entry:match("^0[xX](%x+)$")
		if numeric then
			local sym = tonumber(numeric, 16)
			entry = sym == 0 and NO_SYMBOL or Keysym.name_of(sym) or entry
		end
		if entry == "" or entry == NO_SYMBOL or entry:sub(1, 1) == "{" then
			levels[index] = false
		else
			levels[index] = entry
		end
	end
	return levels
end

--- Iterates complete real key definitions without reading quoted declarations.
--- @param body string Symbols block body.
--- @return function Iterator yielding the key name and exact braced definition.
local function key_definitions(body)
	local i = 1
	return function()
		while true do
			local c = body:sub(i, i)
			if c == "" then return nil end
			if c == '"' then
				i = skip_quoted_string(body, i)
			else
				local name, open
				if c == "k" and (i == 1 or not body:sub(i - 1, i - 1):match("[%w_]")) then
					name, open = body:match("^key%s+<([%w_+%-]+)>%s*(){", i)
				end
				if name then
					-- A block's braces are balanced, so each key's are.
					local _, close = braced(body, open)
					i = close
					return name, body:sub(open, close)
				end
				i = i + 1
			end
		end
	end
end

--- Reads every group list of one exact key definition.
--- @param definition string `{ … }` of one key, braces included.
--- @return table group index → array of levels.
local function group_lists(definition)
	local groups, implicit = {}, 0
	for _, item in ipairs(split_items(definition:sub(2, -2))) do
		local bare = item:match("^%[(.*)%]$")
		if bare then
			implicit = implicit + 1
			if groups[implicit] == nil then groups[implicit] = split_levels(bare) end
		else
			local index, list = item:match("^symbols%s*%[%s*[Gg]?r?o?u?p?(%d+)%s*%]%s*=%s*%[(.*)%]$")
			index = tonumber(index)
			if index and index >= 1 then groups[index] = split_levels(list) end
		end
	end
	return groups
end

--- Reads every group's keysym lists for every key in the symbols block.
---
--- Two spellings occur in the same dump. The short form is
--- `key <AD01> { [ a, A, ae, AE ] };` (a second bracketed list is group 2) and
--- the long one is `key <TLDE> { type= "FOUR_LEVEL", symbols[Group1]= [ … ] };`.
--- @param text string Whole keymap dump.
--- @return table key name → group index → array of keysym names (false where NoSymbol).
function M.parse_groups(text)
	local keys = {}
	local body = M.block(text, "xkb_symbols")
	if not body then
		Logger.warn(LOG, "No xkb_symbols block — the dump is not a keymap.")
		return keys
	end
	for name, definition in key_definitions(body) do
		local groups = group_lists(definition)
		if next(groups) ~= nil then keys[name] = groups end
	end
	return keys
end

--- The levels a key types in `group`, wrapping a group the key lacks the way
--- XKB's default GroupsWrap does.
--- @param groups table group index → levels, from parse_groups.
--- @param group integer 1-based active group.
--- @return table|nil levels
local function levels_in(groups, group)
	local count = 1
	for index in pairs(groups) do count = math.max(count, index) end
	return groups[((group - 1) % count) + 1]
end

--- Reads the group-1 keysym list for every key in the symbols block.
--- @param text string Whole keymap dump.
--- @return table key name → array of keysym names (false where NoSymbol).
function M.parse_symbols(text)
	local keys = {}
	for name, groups in pairs(M.parse_groups(text)) do
		keys[name] = levels_in(groups, 1)
	end
	return keys
end

--- The name each group of the symbols block declares (`name[Group1]="French";`,
--- or `name[1]=`), for the diagnostics: the count of typable characters alone
--- does not say which layout the session loaded.
--- @param text string Whole keymap dump.
--- @return table group index → layout name; empty when the dump names none.
function M.group_names(text)
	local names = {}
	local body = M.block(text, "xkb_symbols")
	if not body then return names end
	for index, name in body:gmatch('name%s*%[%s*[Gg][Rr][Oo][Uu][Pp](%d+)%s*%]%s*=%s*"([^"]*)"') do
		names[tonumber(index)] = name
	end
	for index, name in body:gmatch('name%s*%[%s*(%d+)%s*%]%s*=%s*"([^"]*)"') do
		names[tonumber(index)] = name
	end
	return names
end

--- Parses a whole keymap dump into the entries injection resolves against.
--- @param text string Output of `xkbcli dump-keymap-{x11,wayland}`.
--- @param group integer|nil 1-based active group (the X11/Wayland layout index
---   plus one); group 1 when nil.
--- @return table Array of { keysym = string, keycode = integer, level = integer }.
function M.parse(text, group)
	group = group or 1
	if type(group) ~= "number" or group < 1 or group % 1 ~= 0 then
		error("xkb_keymap.parse: the group must be a positive integer, got " .. tostring(group), 2)
	end
	local codes = M.parse_keycodes(text)
	local entries = {}

	for key_name, groups in pairs(M.parse_groups(text)) do
		local keycode = codes[key_name]
		local levels = levels_in(groups, group)
		if keycode and levels then
			for level, keysym in ipairs(levels) do
				if keysym and level <= M.MAX_LEVEL then
					entries[#entries + 1] = {
						keysym  = keysym,
						keycode = keycode,
						level   = level,
					}
				end
			end
		end
	end

	Logger.debug(LOG, "Keymap parsed: %d key(s), %d symbol entr(ies).",
		count_pairs(codes), #entries)
	return entries
end

return M

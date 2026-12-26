--- _shared/hotstrings/engine/matcher/longer_match.lua

--- ==============================================================================
--- MODULE: The Longer Hotstring Wins (shared)
--- DESCRIPTION:
--- Tells whether a longer hotstring can still be typed over one that just
--- completed: « ab » waits for the next key while « abc » is possible (maintainer
--- decision 2026-12-24). Both Lua drivers ask it; Windows has the same rule in
--- longer_match.ahk.
---
--- FEATURES & RATIONALE:
--- 1. No clock: the answer depends on the text alone, so the same keys give the
---    same text at any typing speed.
--- 2. Only a hotstring that completes pays: the longer ones that contain it are
---    searched the first time it does, then kept as long as its catalogue.
--- ==============================================================================

local M = {}

local text_utils = require("core.text.engine.utils_core")
local AppGate = require("hotstrings.engine.matcher.app_gate")

-- Between two triggers of the searched text; no trigger holds it, so no match
-- spans two of them.
local SEPARATOR = "\0"

-- French typography puts one of these before « ; : ! ? »: it opens the end
-- character, so an end-character hotstring is still possible after it.
local NO_BREAK_SPACES = { ["\194\160"] = true, ["\226\128\175"] = true }

-- One index per catalogue, gone with it.
local _indexes = setmetatable({}, { __mode = "k" })

--- @param catalogue table The driver's catalogue; its identity names the index.
--- @param each function(visit) Calls visit(mapping) for every mapping of it.
local function index_of(catalogue, each)
	local index = _indexes[catalogue]
	if index then return index end
	local folded, starts, mappings, at = {}, {}, {}, 1
	each(function(mapping)
		local text = text_utils.trig_fold(mapping.trigger)
		folded[#folded + 1], starts[#starts + 1], mappings[#mappings + 1] = text, at, mapping
		at = at + #text + #SEPARATOR
	end)
	index = { text = table.concat(folded, SEPARATOR), folded = folded, starts = starts, mappings = mappings, found = {} }
	_indexes[catalogue] = index
	return index
end

--- The position in `starts` of the trigger that holds a byte.
local function owner_of(starts, byte)
	local low, high = 1, #starts
	while low < high do
		local middle = math.ceil((low + high) / 2)
		if starts[middle] <= byte then low = middle else high = middle - 1 end
	end
	return low
end

--- The longer mappings whose trigger contains another, and how many codepoints
--- each has before it.
local function containing(index, mapping)
	local trigger = text_utils.trig_fold(mapping.trigger)
	local found = index.found[trigger]
	if found then return found end
	found = {}
	local from, to = index.text:find(trigger, 1, true)
	while from do
		local owner = owner_of(index.starts, from)
		local longer = index.mappings[owner]
		if longer.tlen > mapping.tlen then
			local before = index.text:sub(index.starts[owner], from - 1)
			found[#found + 1] = { mapping = longer, folded = index.folded[owner], before = text_utils.utf8_len(before) }
		end
		from, to = index.text:find(trigger, from + 1, true)
	end
	index.found[trigger] = found
	return found
end

--- Whether a mapping fires on its last letter: `auto_expand` in the shared
--- engine's records, `auto` in the macOS registry's.
--- @param mapping table
--- @return boolean
local function is_immediate(mapping)
	return (mapping.auto_expand or mapping.auto) == true
end

--- Whether `typed_len` codepoints can still grow into `longer`, and where its
--- letters end in `cps`. An end-character trigger typed whole still waits for its
--- end character, also past the no-break space typed before it.
--- @return boolean open
--- @return number last
local function still_open(longer, typed_len, cps)
	if typed_len < longer.tlen then return true, #cps end
	if is_immediate(longer) then return false, #cps end
	if typed_len == longer.tlen then return true, #cps end
	return typed_len == longer.tlen + 1 and NO_BREAK_SPACES[cps[#cps]] == true, #cps - 1
end

--- Whether a longer hotstring that covers `mapping` can still complete: what is
--- typed since its first letter is the beginning of it.
--- @param catalogue table The driver's catalogue; its identity names the index.
--- @param each function(visit) Calls visit(mapping) for every mapping of it.
--- @param mapping table The hotstring that completed.
--- @param cps table Array of UTF-8 codepoint strings, up to the caret.
--- @param covered number How many of the last ones are its trigger, its end
---   character and what was typed since.
--- @param start_is_boundary boolean Whether the start of `cps` abuts a terminator.
--- @param allowed function(mapping)|nil A driver's own condition for a longer one.
--- @return boolean
function M.expected(catalogue, each, mapping, cps, covered, start_is_boundary, allowed)
	for _, candidate in ipairs(containing(index_of(catalogue, each), mapping)) do
		local longer, typed_len = candidate.mapping, candidate.before + covered
		local before = #cps - typed_len
		local open, last = still_open(longer, typed_len, cps)
		if open and before >= 0 and (allowed == nil or allowed(longer)) then
			local typed = table.concat(cps, "", before + 1, last)
			local wanted = candidate.folded
			if longer.match_mode == "exact" then wanted = longer.trigger else typed = text_utils.trig_fold(typed) end
			local starts_word = not longer.is_word
			if longer.is_word then
				if before == 0 then starts_word = start_is_boundary == true
				else starts_word = not text_utils.is_hotstring_word_char(cps[before]) end
			end
			if starts_word and wanted:sub(1, #typed) == typed and AppGate.allows(longer, cps, before) then
				return true
			end
		end
	end
	return false
end

--- Whether one mapping wins over another that completes on the same key: the
--- longer trigger, then the higher priority.
--- @param a table
--- @param b table
--- @return boolean|nil nil for a full tie.
function M.outranks(a, b)
	if a.tlen ~= b.tlen then return a.tlen > b.tlen end
	if a.priority ~= b.priority then return a.priority > b.priority end
	return nil
end

return M

--- _shared/hotstrings/engine/matcher/suffix_index.lua

--- ==============================================================================
--- MODULE: Hotstring Suffix Index
--- DESCRIPTION:
--- Narrows one bucket of mappings to those whose trigger the typed text can
--- still end with, by walking the text backwards one character at a time. A
--- bucket keyed by the last character alone holds hundreds of triggers for a
--- common letter; three or four steps here leave none or a few.
---
--- FEATURES & RATIONALE:
--- 1. A filter, never the decision: characters are compared by their simple case
---    fold, which every match mode implies (equal text, equal fold and equal
---    lowercase all give an equal fold), so the result is a superset of the
---    mappings that fire and the matcher's own rules still judge each one.
--- 2. Same order: the result keeps the order of the bucket it was built from,
---    which is the collision order the callers rely on.
--- 3. Built on demand: a branch is split the first time typed text reaches it,
---    so loading a catalogue builds nothing.
--- 4. Immutable input: an index describes the list it was given. Its owner
---    replaces the list when the catalogue changes, and drops the index with it.
--- ==============================================================================

local M = {}

local text_utils = require("core.text.engine.utils_core")

-- A branch this small is returned whole: comparing it costs less than a split.
local LEAF_MAX = 4
-- Folded characters kept, far above what one user types; a paste of a whole
-- script restarts the memo instead of growing it.
local FOLD_MEMO_MAX = 1024

local _fold_memo, _fold_memo_size = {}, 0





-- ==================================
-- ==================================
-- ======= 1/ Text helpers ==========
-- ==================================
-- ==================================

--- The byte where the character ending at `last` starts: a lead byte and the
--- continuation bytes after it, malformed text included.
--- @param text string
--- @param last integer Byte index of the character's end, at least 1.
--- @return integer first
local function character_start(text, last)
	local first = last
	local byte = text:byte(first)
	while first > 1 and byte >= 0x80 and byte < 0xC0 do
		first = first - 1
		byte = text:byte(first)
	end
	return first
end

--- One character's simple case fold.
--- @param character string
--- @return string folded
local function fold(character)
	local folded = _fold_memo[character]
	if folded then return folded end
	if _fold_memo_size >= FOLD_MEMO_MAX then _fold_memo, _fold_memo_size = {}, 0 end
	folded = text_utils.trig_fold(character)
	_fold_memo[character], _fold_memo_size = folded, _fold_memo_size + 1
	return folded
end





-- ==============================
-- ==============================
-- ======= 2/ The index =========
-- ==============================
-- ==============================

--- Splits one branch by the next character of each trigger.
--- @param index table
--- @param node table Branch whose `pending` positions are distributed.
local function split(index, node)
	local ended, branches = nil, {}
	for _, position in ipairs(node.pending) do
		local text, last = index.texts[position], index.ends[position]
		if last == 0 then
			ended = ended or {}
			ended[#ended + 1] = position
		else
			local first = character_start(text, last)
			local key = fold(text:sub(first, last))
			local branch = branches[key]
			if not branch then
				branch = { pending = {} }
				branches[key] = branch
			end
			branch.pending[#branch.pending + 1] = position
			index.ends[position] = first - 1
		end
	end
	node.pending, node.ended, node.branches = nil, ended, branches
end

--- Builds the index of one ordered list of mappings.
--- @param mappings table Array of mappings, in collision order. Never mutated
---        while the index is in use.
--- @param text_of function|nil Returns the text of a mapping that typed text must
---        end with; its trigger by default.
--- @return table index For M.candidates.
function M.new(mappings, text_of)
	local index = { mappings = mappings, texts = {}, ends = {}, root = { pending = {} } }
	for position, mapping in ipairs(mappings) do
		local text = mapping.trigger
		if text_of then text = text_of(mapping) end
		index.texts[position], index.ends[position] = text, #text
		index.root.pending[position] = position
	end
	return index
end

--- Walks an index backwards over a typed text.
--- @param index table Built by M.new.
--- @param last integer Position of the text's end, 0 for an empty text.
--- @param previous function (text, position) -> character, next position.
--- @param typed any The text, in the representation `previous` reads.
--- @return table|nil mappings
local function walk(index, last, previous, typed)
	local node = index.root
	-- Positions of the bucket, merged in ascending order: the collision order.
	local found, sources = nil, 0
	while true do
		if node.pending and #node.pending > LEAF_MAX then split(index, node) end
		local reached = node.pending or node.ended
		if reached then
			found, sources = found or {}, sources + 1
			for _, position in ipairs(reached) do found[#found + 1] = position end
		end
		if node.pending or last == 0 then break end
		local character
		character, last = previous(typed, last)
		node = node.branches[fold(character)]
		if not node then break end
	end
	if not found then return nil end
	if sources > 1 then table.sort(found) end
	for slot, position in ipairs(found) do found[slot] = index.mappings[position] end
	return found
end

--- The character of a string ending at byte `last`, and the byte before it.
local function previous_in_string(text, last)
	local first = character_start(text, last)
	return text:sub(first, last), first - 1
end

--- The character of an array of characters at `last`, and the slot before it.
local function previous_in_array(characters, last)
	return characters[last], last - 1
end

--- The mappings whose text `typed` may end with, in collision order.
--- @param index table Built by M.new.
--- @param typed string
--- @return table|nil mappings A fresh array, or nil when nothing can match.
function M.candidates(index, typed)
	return walk(index, #typed, previous_in_string, typed)
end

--- The same for a text held as an array of characters.
--- @param index table Built by M.new.
--- @param characters table Array of UTF-8 characters.
--- @param last integer Index of the text's last character.
--- @return table|nil mappings A fresh array, or nil when nothing can match.
function M.candidates_before(index, characters, last)
	return walk(index, last, previous_in_array, characters)
end

return M

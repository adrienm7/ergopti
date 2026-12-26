--- hotstrings/engine/matcher/longer_over.lua

--- ==============================================================================
--- MODULE: The Longer Hotstring Takes the Shorter One Back (macOS)
--- DESCRIPTION:
--- A hotstring fires at once; when a longer one that covers it completes on the
--- letters as typed, it erases what the shorter one wrote (maintainer decision
--- 2026-12-24). This keeps those letters while the longer one is possible
--- (longer_match.lua), beside the buffer, which reads the screen.
---
--- FEATURES & RATIONALE:
--- 1. The record holds only while the buffer reads what the last key left: a
---    Backspace, an accepted prediction or any other edit ends it by itself. What
---    empties the buffer ends it through TypedWordOwner.leave.
--- 2. A result that cannot be taken back (an action, a pressed key, a template) is
---    not given at once: it waits here while a longer hotstring is possible, and
---    fires on the key that rules it out.
--- 3. The shared engine keeps the same records (`_raw` and `_held` in
---    matcher/init.lua).
--- ==============================================================================

local M = {}

local LongerMatch = require("hotstrings.engine.matcher.longer_match")
local Cascade = require("hotstrings.engine.matcher.cascade")
local text_utils = require("core.text.engine.utils")

--- @param state table The core state. The registry replaces its tail index on every
---   change of the corpus, so that table names the catalogue.
local function possible(state, record)
	-- A state whose registry was never sorted has no hotstring to wait for.
	if not state.mappings_by_tail_char then return false end
	return LongerMatch.expected(state.mappings_by_tail_char, function(visit)
		for _, mapping in ipairs(state.mappings) do visit(mapping) end
	end, record.mapping, Cascade.codepoints(record.text), record.covered, record.boundary, function(mapping)
		local group = mapping.group and state.groups and state.groups[mapping.group]
		return not group or not not group.enabled
	end)
end

--- Remembers the letters an expansion replaced, if a longer hotstring covers them.
--- Called once the expansion is on its way to the application.
--- @param state table The core state, its buffer already reading the result.
--- @param edit table { mapping, text = the buffer it matched, covered = codepoints of
---   it that the hotstring covers, stable = bytes of it left untouched, shown = the
---   text written after them, boundary = whether `text` starts at a word start }.
function M.note(state, edit)
	local record = state.longer_over
	if not edit.over and record and record.after == edit.text then
		-- Something fired on the shorter one's text: only the screen changed.
		local reached = #edit.text - edit.stable
		-- Reaching past what is on screen leaves nothing of it before the new text.
		record.shown = record.shown:sub(1, -reached - 1) .. edit.shown
		if reached > #record.screen then record.stable = record.stable - (reached - #record.screen) end
		record.screen, record.after = record.shown, state.buffer
		return
	end
	state.longer_over = nil
	record = { mapping = edit.mapping, text = edit.text, covered = edit.covered, stable = edit.stable,
		boundary = edit.boundary, shown = edit.shown, screen = edit.shown, after = state.buffer }
	if possible(state, record) then state.longer_over = record end
end

--- The letters under a buffer, its next key not typed yet.
--- @param state table The core state.
--- @param buffer string
--- @return table|nil record
function M.current(state, buffer)
	local record = state.longer_over
	return record and record.after == buffer and record or nil
end

--- Adds the key just typed to the letters, or forgets them when the buffer no
--- longer reads what the last key left.
--- @param state table The core state, its buffer ending with the key.
--- @param chars string
--- @param char_len number Its codepoints.
--- @return table|nil record
function M.follow(state, chars, char_len)
	local record = state.longer_over
	if not record then return nil end
	if state.buffer ~= record.after .. chars then
		state.longer_over = nil
		return nil
	end
	record.text, record.covered = record.text .. chars, record.covered + char_len
	record.shown = record.shown .. chars
	record.screen, record.after = record.shown, state.buffer
	return record
end

--- Makes a hotstring that cannot be taken back wait for the next key.
--- @param state table The core state, its buffer ending with the hotstring.
--- @param waiting table { mapping, plain = its text in the typed case, covered =
---   codepoints it covers, its end character included, back = what of them is typed
---   back after its output, boundary = whether the buffer starts at a word start }.
--- @return boolean waits False when no longer one is possible: it fires now.
function M.wait(state, waiting)
	waiting.text, waiting.keys = state.buffer, ""
	if state.longer_over or not possible(state, waiting) then return false end
	state.longer_wait = waiting
	return true
end

--- Adds the key just typed to a hotstring that waits, and takes it from the state.
--- @param state table The core state, its buffer ending with the key.
--- @param chars string
--- @param char_len number Its codepoints.
--- @return table|nil waiting nil when none does, or when the text was edited since.
function M.follow_waiting(state, chars, char_len)
	local waiting = state.longer_wait
	state.longer_wait = nil
	if not waiting or state.buffer ~= waiting.text .. chars then return nil end
	waiting.text, waiting.keys = state.buffer, waiting.keys .. chars
	waiting.covered = waiting.covered + char_len
	return waiting
end

--- Puts a hotstring back to wait while a longer one is still possible.
--- @param state table
--- @param waiting table What follow_waiting gave.
--- @return boolean
function M.waits_on(state, waiting)
	if not possible(state, waiting) then return false end
	state.longer_wait = waiting
	return true
end

--- Forgets the letters once no longer hotstring can complete on them.
--- @param state table
function M.drop_when_impossible(state)
	if state.longer_over and not possible(state, state.longer_over) then state.longer_over = nil end
end

--- What a longer hotstring that starts at `start` has to erase and write back, the
--- typed key not being on screen.
--- @param record table
--- @param start number First byte of it in record.text.
--- @param chars string The typed key.
--- @return number erase Codepoints on screen after what stays.
--- @return number first First byte of record.text to write.
function M.reach(record, start, chars)
	local first = math.min(record.stable + 1, start)
	local erase = text_utils.utf8_len(record.shown) - text_utils.utf8_len(chars)
		+ text_utils.utf8_len(record.text:sub(first, record.stable))
	return erase, first
end

return M

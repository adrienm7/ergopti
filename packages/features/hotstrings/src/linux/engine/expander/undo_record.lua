--- hotstrings/engine/expander/undo_record.lua

--- ==============================================================================
--- MODULE: Undo Record Of An Expansion (Linux)
--- DESCRIPTION:
--- What the daemon keeps of the expansion it just typed, for the very next key: a
--- Backspace gives the typed text back (hotstrings.backspace_restore_enabled), and
--- the driver's own space after a magic-key expansion is still to be decided
--- (hotstrings/engine/expander/magic_key_space.lua). The daemon drops the record on
--- any other event.
--- ==============================================================================

local MagicKey = require("hotstrings.engine.magic_key")
local MagicKeySpace = require("hotstrings.engine.expander.magic_key_space")

local M = {}

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

--- The buffer before the trigger: it still ends with the code points replaced.
--- @param buffer string
--- @param erased integer Code points the expansion erased.
--- @return string
local function buffer_before(buffer, erased)
	local characters = {}
	for character in buffer:gmatch(CODEPOINT) do characters[#characters + 1] = character end
	return table.concat(characters, "", 1, math.max(0, #characters - (tonumber(erased) or 0)))
end

--- The record of a committed result.
--- @param result table The match result, its buffer effect not applied yet.
--- @param context table { restores = whether a Backspace may undo it, buffer, boundary
---   = what the engine's buffer reads and whether it starts a word, destination,
---   committed_ms }.
--- @return table|nil undo
function M.of(result, context)
	local undo = nil
	if context.restores and not result.no_undo then
		undo = {
			-- What the user typed, casing included, not the stored trigger.
			trigger = result.typed_trigger,
			replacement = result.replacement,
			is_private = result.is_private,
			-- A strict-mode erase: its undo gives the typed text back.
			erased = result.erased,
			destination = context.destination,
			-- The terminator typed back after the replacement: the character an
			-- immediate Backspace actually removes.
			replayed = result.replay_terminator,
			-- The magic key in effect when the trigger was typed: a trigger it ended
			-- comes back without it, even if the key changes meanwhile.
			magic_key = MagicKey.get(),
			-- The commit time the undo window counts from.
			committed_ms = context.committed_ms,
			-- The undo gives these back with the restored text, so the trigger key
			-- typed again expands at once (decision of 2026-11-20).
			buffer_before = buffer_before(context.buffer, result.backspace_count),
			boundary_before = context.boundary,
			-- A correction of the dictionary layer: the word typed is kept once it is undone.
			dictionary = result.dictionary,
		}
	end
	return result.magic_key_space and MagicKeySpace.note(undo, context.destination) or undo
end

--- Tells the layers that typed the expansion it was taken back: typography
--- leaves the text restored as it is, and the dictionary keeps the word typed.
--- @param undo table The record of M.of().
--- @param restored string The text typed back.
function M.undone(undo, restored)
	require("hotstrings.engine.dynamic.typography.layer").undone(restored)
	require("dictionary.engine.dictionary_layer").undone(undo.dictionary)
end

return M

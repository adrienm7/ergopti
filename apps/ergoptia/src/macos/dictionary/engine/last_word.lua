--- dictionary/engine/last_word.lua

--- ==============================================================================
--- MODULE: Dictionary Correction At An End Of Word (macOS)
--- DESCRIPTION:
--- When the keymap asks the dictionary layer to correct the word it just
--- finished: after an end character no hotstring took, and before the shortcut
--- that sends, whose Return no end-character path reads. The expander types the
--- correction, then the key held back (try_dictionary_correction). Neither while
--- the user asked to leave their text alone (hotstrings/engine/matcher/quiet_typing.lua).
--- ==============================================================================

local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")

local M = {}

local HELD = { "cmd", "ctrl", "shift", "alt" }

--- What an end of word is for the expander.
--- @param chars string The end character.
--- @param flags table|nil The modifiers held with it.
--- @return table { sends = whether it is Return, chord = whether a shortcut sends, which types nothing, leaves = whether
---   Backspace can no longer bring the word back: a shortcut leaves the field unknown, Tab moves to another one, mods = the modifiers Return is pressed again with, nil for another key }
function M.key_of(chars, flags)
	if chars ~= "\r" and chars ~= "\n" then return { sends = false, chord = false, leaves = chars == "\t" } end
	local mods = {}
	for _, name in ipairs(HELD) do
		if flags ~= nil and flags[name] then mods[#mods + 1] = name end
	end
	local chord = flags ~= nil and (flags.cmd or flags.ctrl) and true or false
	return { sends = true, chord = chord, leaves = chord, mods = mods }
end

--- The questions over the keymap's owners.
--- @param keymap table { state, registry, expander, bridge, layer }
--- @return table { after_character(chars, char_len, flags), before_sending(flags) }, each true when the key is held back
---   and pressed once the word is corrected
function M.new(keymap)
	local state = keymap.state
	--- Types a correction of the word that ends `before`, then the key.
	local function correct(before, chars, char_len, flags)
		local correction = keymap.layer.correction_for(before, state.start_is_word_boundary, chars)
		return correction ~= nil and keymap.expander.try_dictionary_correction(correction, chars, char_len, flags)
	end
	return {
		after_character = function(chars, char_len, flags)
			if QuietTyping.is_on() then return false end
			-- Never under a hotstring preview the user was shown.
			if not keymap.registry.is_terminator(chars) or keymap.bridge.is_hotstring_preview_visible() then return false end
			return correct(state.buffer:sub(1, #state.buffer - #chars), chars, char_len, flags)
		end,
		before_sending = function(flags)
			if flags.alt or QuietTyping.is_on() or keymap.bridge.is_hotstring_preview_visible() then return false end
			-- A trigger is typed as meant, though the shortcut fires no hotstring.
			local word = state.buffer:match("[^%s]+$")
			if word ~= nil and keymap.registry.is_known_trigger(word) then return false end
			return correct(state.buffer, "\r", 1, flags)
		end,
	}
end

return M

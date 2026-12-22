--- hotstrings/engine/dynamic/typography/typography_output.lua

--- ==============================================================================
--- MODULE: Typography Output (macOS)
--- DESCRIPTION:
--- Asks the shared layer (hotstrings/engine/dynamic/typography/layer.lua) for the edit of
--- the character just typed and has the keymap's expander send it. The keymap asks last,
--- when no hotstring, repeat or dictionary correction took the character.
--- ==============================================================================

local Layer = require("hotstrings.engine.dynamic.typography.layer")

local M = {}

--- The display name of the application in front, as the excluded lists name it.
local function front_application()
	local _, name = require("platform.input.text_sender").focusedAppIdentity()
	return name
end

--- Types the typographic form of the character just typed.
--- @param state table The keymap's core state; its buffer ends with `chars`.
--- @param chars string The character, not on screen yet.
--- @param send function(edit, chars) -> boolean The expander's sender (apply_typography).
--- @return boolean consumed Whether the key is consumed, its edit sent.
function M.try(state, chars, send)
	local edit = Layer.typed(chars, {
		before = function() return state.buffer:sub(1, #state.buffer - #chars) end,
		before_is_empty = #state.buffer <= #chars,
		start_known = state.start_is_word_boundary == true,
		application = front_application,
	})
	return edit ~= nil and send(edit, chars)
end

return M

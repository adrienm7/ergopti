--- hotstrings/engine/matcher/magic_key_space.lua

--- ==============================================================================
--- MODULE: Magic Key Space (macOS)
--- DESCRIPTION:
--- Types the space that follows a hotstring the magic key expanded, and lets the
--- next key take it back (hotstrings.magic_key_space_enabled). The rule is the
--- shared one (hotstrings/engine/matcher/automatic_space.lua).
---
--- FEATURES & RATIONALE:
--- 1. The space ends the text of the expansion's own injection plan: one tagged
---    transaction types both, so no key lands between them and the ledger counts
---    the space as the driver's own character.
--- 2. What the next key may do to it lives in the keymap's Backspace undo record,
---    so every click, focus change, reset and key that ends the undo ends it too.
--- 3. The next key is held back by the event tap: Space is consumed as it is, and
---    a sign of the word is typed once the space is erased.
--- 4. Off costs one boolean per expansion. The characters are read from disk the
---    first time a space is wanted.
--- ==============================================================================

local M = {}

local Rule = require("hotstrings.engine.matcher.automatic_space")
local InjectionPlan = require("hotstrings.engine.matcher.injection_plan")
local MagicAction = require("hotstrings.engine.matcher.magic_action")
local Terminators = require("hotstrings.engine.expander.terminators")
local Typography = require("hotstrings.engine.dynamic.typography.layer")
local LlmContext = require("ai.engine.api.context")
local Logger = require("core.logger.engine.logger")
local Keycodes = require("platform.input.keycodes")
local km_utils = require("hotstrings.engine.expander.utils")
local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")
local text_utils = require("core.text.engine.utils")

local LOG = "keymap.magic_key_space"

-- What Return and the keypad's Enter type.
local ENTER = { ["\r"] = true, ["\n"] = true }

local _rules = nil





-- =====================================
-- =====================================
-- ======= 1/ After an expansion =======
-- =====================================
-- =====================================

--- Reads one shared JSON file.
local function read_json(path)
	local text = require("core.fs.adapters.file_system").read(require("core.fs.engine.paths").shared(path))
	return assert(require("core.text.engine.json").decode(assert(text, path .. " is unreadable")), path .. " is not JSON")
end

--- The shared rule on its data, read once.
local function rules()
	_rules = _rules or Rule.open(read_json, "macos")
	return _rules
end

--- The display name of the application in front, as the shared lists name it.
local function front_application()
	local _, name = require("platform.input.text_sender").focusedAppIdentity()
	return name
end

--- The space to type after a text the magic key expanded.
--- @param state table The keymap's core state.
--- @param text string What the expansion types.
--- @return string space Empty when the setting is off, no space is wanted there, or
---   the text is left alone, or the field could not be read and may hold a password.
function M.after(state, text)
	if state.magic_key_space_enabled ~= true or QuietTyping.is_on() or km_utils.window_mode_admits() == true then return "" end
	return rules():follows(text, front_application()) and rules().space or ""
end

--- Gives an expansion's injection plan its space.
--- @param state table The keymap's core state.
--- @param injection table The plan of injection_plan.lua, changed in place.
--- @param mapping table The mapping that fires.
--- @param fired_by string What ends with the key that fired it: the matched buffer
---   of an immediate hotstring, the end character of the other ones.
--- @return string space What was added, empty for nothing.
function M.extend(state, injection, mapping, fired_by)
	if state.magic_key_space_enabled ~= true then return "" end
	-- What an action or a pressed key leaves before the caret is unknown, and a
	-- magic key kept on screen was typed as a character.
	if mapping.action or mapping.plain_repl ~= mapping.repl or injection.tail ~= nil then return "" end
	local magic = state.magic_key
	local cased = MagicAction.cased_magic(magic)
	if fired_by:sub(-#magic) ~= magic and not (cased and fired_by:sub(-#cased) == cased)
		and not Terminators.matches_magic_event(fired_by, magic) then return "" end
	local space = M.after(state, injection.text)
	injection.text, injection.buffer_suffix = injection.text .. space, injection.buffer_suffix .. space
	return space
end

--- Gives the keymap its setting and what its dynamic hotstrings ask.
--- @param keymap table The keymap module.
--- @param state table Its core state.
function M.install(keymap, state)
	--- Whether hotstrings.magic_key_space_enabled is on.
	function keymap.is_magic_key_space_enabled() return state.magic_key_space_enabled == true end

	--- Sets hotstrings.magic_key_space_enabled; false for a value that is no boolean.
	function keymap.set_magic_key_space_enabled(enabled)
		if type(enabled) ~= "boolean" then
			Logger.error(LOG, "Magic key space refused: '%s' is not a boolean.", tostring(enabled))
			return false
		end
		state.magic_key_space_enabled = enabled
		Logger.debug(LOG, "Space after a magic-key expansion: %s.", tostring(enabled))
		return true
	end

	--- The space to type after a dynamic text, empty for none.
	function keymap.magic_key_space_after(text) return M.after(state, text) end

	--- Records that the injection just made ended with that space.
	function keymap.note_magic_key_space() M.note(state) end
end

--- Records that the driver's space is right before the caret, on the record of
--- the expansion's undo when one is kept.
--- @param state table The keymap's core state.
function M.note(state)
	state.undoable = state.undoable or { space_only = true }
	state.undoable.magic_key_space = true
end





-- =================================
-- =================================
-- ======= 2/ The next key =========
-- =================================
-- =================================

--- Whether the space is right before the key going down. Return with a modifier is
--- another command than the end of the line.
--- @param undo table|nil The undo record of the key before.
--- @param key_code integer
--- @param flags table
--- @return boolean
function M.precedes(undo, key_code, flags)
	return undo ~= nil and undo.magic_key_space == true
		and not (key_code == Keycodes.RETURN and (flags.shift or flags.alt))
end

--- What typography makes of the character once the space is gone.
--- @param state table
--- @param chars string
--- @param before string The buffer before the space.
--- @return string reached What precedes the space and goes with it.
--- @return string insert
local function typographic(state, chars, before)
	local edit = Typography.typed(chars, {
		before = function() return before end,
		before_is_empty = before == "",
		start_known = state.start_is_word_boundary == true,
		application = front_application,
	})
	if edit == nil then return "", chars end
	return edit.erase:sub(1, #edit.erase - #chars), edit.insert
end

--- Decides the space by the character typed right after it, not yet on screen.
--- @param state table The keymap's core state; its buffer ends with `chars`.
--- @param replace function The expander's perform_text_replacement.
--- @param chars string
--- @return boolean consumed Whether the key is consumed.
function M.typed(state, replace, chars)
	local space = rules().space
	local typed = text_utils.utf8_len(chars)
	local kept = state.buffer:sub(1, #state.buffer - #chars)
	-- A pause or a final hotstring empties the buffer while the space stays.
	local before = kept:sub(-#space) == space and kept:sub(1, #kept - #space) or ""
	local language = require("hotstrings.engine.dynamic.typography.typography_settings").current().language
	local ends_line = ENTER[chars] == true
	local effect = ends_line and Rule.TAKE_BACK or rules():next(chars, before, language)
	if effect == Rule.KEEP then return false end
	if effect == Rule.SWALLOW then
		state.buffer = kept
		if state.llm_context_text ~= nil then LlmContext.replace_tail(state, typed, "") end
		Logger.debug(LOG, "The space after the magic key stands for the one typed.")
		return true
	end
	local reached, insert = "", chars
	if not ends_line then reached, insert = typographic(state, chars, before) end
	local deletes = text_utils.utf8_len(reached .. space)
	local taken = replace(deletes,
		function()
			-- Enter is a key, typed once the Backspace has landed.
			if ends_line then return 0, "", "", 0 end
			return km_utils.emit_text(insert)
		end,
		function()
			state.buffer = before:sub(1, #before - #reached) .. insert
			if state.llm_context_text ~= nil then LlmContext.replace_tail(state, deletes + typed, insert) end
		end,
		false, false, "hotstring", "magic_key_space", false,
		ends_line and InjectionPlan.replay_spec(chars) or nil)
	if taken ~= true then return false end
	Logger.debug(LOG, "The space after the magic key was taken back.")
	return true
end

--- Follows a Backspace that removes the space: the expansion is what precedes the
--- caret again, and the next Backspace may undo it.
--- @param undo table The keymap's undo record.
--- @param now_ms number The Backspace's time, on the clock of the undo window.
--- @return table|nil undo What the next Backspace undoes, nil for nothing.
function M.backspaced(undo, now_ms)
	if undo.space_only then return nil end
	local space = rules().space
	undo.magic_key_space, undo.committed_ms = nil, now_ms
	undo.typed = undo.typed:sub(1, -#space - 1)
	undo.buffer_after = undo.buffer_after:sub(1, -#space - 1)
	return undo
end

--- Forgets the characters read (tests).
function M._reset_for_tests()
	_rules = nil
end

return M

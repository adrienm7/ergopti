--- keyboard/adapters/capsword_keys.lua

--- ==============================================================================
--- MODULE: CapsWord Key Reading (macOS)
--- DESCRIPTION:
--- Reads one key-down as the shared CapsWord policy asks about it: the text it
--- types, the neutral name of a key that types none, and the modifiers held
--- with it. The key is the one that reached macOS, so a tap-hold, a navigation
--- layer key or a Karabiner remap is judged by its output.
---
--- FEATURES & RATIONALE:
--- 1. Option Chooses a Character: held with a key that types, it is the layout's
---    AltGr level; held with a key that types nothing (Option+Left), it makes a
---    shortcut.
--- 2. A Command Tap Is Marked: Karabiner posts a tagged F20 before a tap that
---    sends a chord. That chord belongs to the tap-hold, not to the hand, unless
---    it deletes.
--- 3. Silent Here: the keys Karabiner reserves to speak to the driver, a dead key,
---    the repeats of a held key and the chords the driver posts itself (a paste
---    that inserts an expansion) end nothing.
--- ==============================================================================

local M = {}

local ControlSentinels = require("hotstrings.engine.expander.control_sentinels")
local Keycodes         = require("platform.input.keycodes")
local Policy           = require("keyboard.engine.caps_word_auto_off")

-- macOS virtual key codes of the keys that type nothing, or that type a
-- delimiter, by the policy's neutral name (Carbon HIToolbox kVK_*).
local NAME_OF = {
	[Keycodes.BACKSPACE] = "backspace", [Keycodes.FORWARD_DELETE] = "delete",
	[Keycodes.ESCAPE] = "escape", [Keycodes.TAB] = "tab",
	[Keycodes.RETURN] = "enter", [Keycodes.ENTER] = "enter", [49] = "space",
	[Keycodes.LEFT_ARROW] = "left", [Keycodes.RIGHT_ARROW] = "right",
	[Keycodes.DOWN_ARROW] = "down", [Keycodes.UP_ARROW] = "up",
	[115] = "home", [119] = "end", [116] = "page_up", [121] = "page_down", [114] = "insert",
	[122] = "f1", [120] = "f2", [99] = "f3", [118] = "f4", [96] = "f5", [97] = "f6",
	[98] = "f7", [100] = "f8", [101] = "f9", [109] = "f10", [103] = "f11", [111] = "f12",
}

-- The function keys Karabiner reserves to reach the driver (F13 to F18). They
-- stand for a command: the window switch of a tap, or a script chord.
local COMMAND_KEYS = {
	[Keycodes.F13_KARABINER_RETURN] = true, [Keycodes.F14_KARABINER_BACKSPACE] = true,
	[Keycodes.F15_KARABINER_ESCAPE] = true, [Keycodes.F17_CYCLE_WINDOWS] = true,
	[Keycodes.F18_KARABINER_DELETE] = true,
}

-- Raised by the marker of a command tap, taken by the key-down that follows it.
local _command_tap = false

--- Notes that Karabiner is about to post a tap-hold's own command.
function M.note_command_tap()
	_command_tap = true
end

--- Forgets a marker whose command never came (a new session).
function M.reset()
	_command_tap = false
end

--- Whether a key-down speaks to the driver or comes from it: a signal, the repeat
--- of a held key, a chord the driver posts itself.
--- @param event table hs.eventtap.event of a key-down.
--- @param code integer Its key code.
--- @return boolean
local function is_not_the_hand(event, code)
	return ControlSentinels.is_sentinel(code) or code == Keycodes.F16_LLM_CHAIN_SIGNAL
		or event:getProperty(hs.eventtap.event.properties.keyboardEventAutorepeat) == 1
		or require("diagnostics.adapters.event_provenance").is_owned(event)
end

--- The policy's modifiers of a key-down. Option chooses the character of a key
--- that types, and makes a shortcut of one that does not.
--- @param flags table
--- @param types boolean Whether the key types.
--- @return table mods
local function modifiers_of(flags, types)
	local option = flags.alt == true
	return { ctrl = flags.ctrl == true, meta = flags.cmd == true, shift = flags.shift == true,
		altgr = types and option, alt = not types and option }
end

--- Whether a key ends CapsWord, judged as one key of the hand.
--- @return string|nil cause
local function key_cause(policy, code, flags)
	local name = NAME_OF[code]
	local types = name == nil or Policy.is_terminator_key(name)
	local mods = modifiers_of(flags, types)
	-- A bare delimiter key is the text it types, judged by the caller.
	if types then return Policy.ends_on_chord(policy, mods) and "shortcut" or nil end
	return Policy.ends_on_keystroke(policy, name, mods) and "key " .. name or nil
end

--- Whether a key-down ends the running CapsWord.
--- @param policy table Compiled CapsWord policy.
--- @param event table hs.eventtap.event of a key-down.
--- @return string|nil cause What ends CapsWord, for the log; nil when it goes on.
function M.ending_cause(policy, event)
	local flags = event:getFlags()
	-- Typed text first: a delimiter ends the word whoever types it, the driver's
	-- own output included. Under Ctrl or Cmd the key types nothing.
	if not flags.ctrl and not flags.cmd and Policy.ends_on_text(policy, event:getCharacters()) then
		return "delimiter typed"
	end
	local code = event:getKeyCode()
	if is_not_the_hand(event, code) then return nil end
	local command = COMMAND_KEYS[code] or (_command_tap and not Policy.is_deletion_key(NAME_OF[code]))
	_command_tap = false
	if command then return Policy.ends_on_command(policy) and "tap-hold command" or nil end
	return key_cause(policy, code, flags)
end

return M

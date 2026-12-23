--- platform/input/evdev_codes.lua

--- ==============================================================================
--- MODULE: evdev Key Codes (Linux)
--- DESCRIPTION:
--- The kernel keycodes this driver reasons about by identity rather than by the
--- character they produce: modifiers, and the control keys the domain wants
--- named.
---
--- WHY THIS EXISTS:
--- Capture used to scrape text, so the hook recognised keys by the STRING
--- `libinput` and `evtest` printed — "KEY_LEFTSHIFT", "KEY_BACKSPACE". Reading
--- the device directly means there is no string: the kernel reports a number.
--- Those numbers were already written down once, as file-locals inside a reader
--- loop nothing called, and would otherwise be written down a second time here.
---
--- FEATURES & RATIONALE:
--- 1. Identity, not layout. `_shared/layouts/data/keycodes/evdev.json` maps codes to the
---    characters a layout produces and is the single source for that. This file
---    is the disjoint question — which physical key is this — and the two must
---    not be conflated: a modifier has no character, and asking the layout table
---    about one is how a phantom typed character gets invented.
--- 2. Names come back out. The domain callbacks and the keystats want
---    "backspace", not 14, and the heatmap wants the code. Both directions live
---    here so neither is re-derived at a call site.
--- 3. Values are from input-event-codes.h and are kernel ABI. They do not change
---    between architectures or distributions, which is why they can be constants
---    rather than a probe.
--- ==============================================================================

local M = {}




-- ==============================================
-- ==============================================
-- ======= 1/ Modifiers =========================
-- ==============================================
-- ==============================================

M.KEY_LEFTSHIFT  = 42
M.KEY_RIGHTSHIFT = 54
M.KEY_LEFTCTRL   = 29
M.KEY_RIGHTCTRL  = 97
M.KEY_LEFTALT    = 56
M.KEY_RIGHTALT   = 100   -- AltGr
M.KEY_LEFTMETA   = 125
M.KEY_RIGHTMETA  = 126

-- The keys that act on the clipboard without a letter.
M.KEY_INSERT = 110
M.KEY_COPY   = 133
M.KEY_PASTE  = 135
M.KEY_CUT    = 137
M.KEY_CAPSLOCK   = 58
M.KEY_NUMLOCK    = 69
M.KEY_SCROLLLOCK = 70
-- A key no layout binds to an action, tapped inside a modifier chord so that
-- releasing the modifier is not read as a lone Alt tap (which opens the menu
-- bar in Firefox and other apps with access keys).
M.KEY_F24        = 194

--- The key a synthetic keystroke holds to reach a layout level, by the level
--- vocabulary of the keymap (infra/xkb_keymap LEVEL_MODIFIERS): Shift for
--- level 2, AltGr for 3, both for 4. The injector and the shortcut chords
--- press the same keys, so a level cannot mean one key to one and another to
--- the other.
M.LEVEL_MODIFIER_CODE = {
	shift = M.KEY_LEFTSHIFT,
	altgr = M.KEY_RIGHTALT,
}

--- Which modifier a code belongs to, or nil when it is not one.
--- Keyed by code so the hook answers "is this a modifier" in one lookup instead
--- of a chain of comparisons that has to be kept in sync in three places.
--- The role is the key's USUAL one: the keyboard hook asks the live XKB keymap
--- which role a modifier key really has (Right Alt is plain Alt_R on a US
--- layout), and uses this table only under a capture double or, with an
--- error logged, when XKB cannot answer.
M.MODIFIER_OF = {
	[M.KEY_LEFTSHIFT]  = "shift",
	[M.KEY_RIGHTSHIFT] = "shift",
	[M.KEY_LEFTCTRL]   = "ctrl",
	[M.KEY_RIGHTCTRL]  = "ctrl",
	[M.KEY_LEFTALT]    = "alt",
	-- AltGr is NOT Alt, and conflating them was a real defect: AltGr selects
	-- level 3 of the layout, so it PRODUCES characters (é, €, «) while Alt starts
	-- a shortcut. A driver that treats them alike either suppresses the accented
	-- characters or lets Alt+key pollute the typing buffer.
	[M.KEY_RIGHTALT]   = "altgr",
	[M.KEY_LEFTMETA]   = "meta",
	[M.KEY_RIGHTMETA]  = "meta",
}




-- ==============================================
-- ==============================================
-- ======= 2/ Named control keys ================
-- ==============================================
-- ==============================================

--- Codes named individually because something synthesises them rather than only
--- recognising them. The injector emits Backspace to erase a trigger, so it
--- needs the number, and a second literal 14 in that file is the duplication
--- this module exists to prevent. The four arrows are named for the prediction
--- engine, which moves the tooltip's active prediction with them: Up and Left
--- to the previous one, Down and Right to the next.
M.KEY_BACKSPACE = 14
M.KEY_TAB       = 15
M.KEY_ENTER     = 28
M.KEY_ESC       = 1
M.KEY_UP        = 103
M.KEY_DOWN      = 108
M.KEY_LEFT      = 105
M.KEY_RIGHT     = 106

--- The pointer buttons the domain names (CapsWord ends on a click of a chosen
--- button), and the BTN_DIGI range a touchpad reports a finger contact in
--- (BTN_TOUCH, BTN_TOOL_FINGER, BTN_TOOL_DOUBLETAP...). Every other code of
--- the pointer button range (infra/input_event) is "another" button.
M.BTN_LEFT       = 0x110
M.BTN_RIGHT      = 0x111
M.BTN_MIDDLE     = 0x112
M.BTN_DIGI_FIRST = 0x140
M.BTN_DIGI_LAST  = 0x14f

--- The digit-row keys, KEY_1 to KEY_0, by the prediction slot each numbers (0
--- is slot 10). The validation chord names the physical key, as the macOS
--- keycodes do: Shift+1 is slot 1 although Shift makes that key type "!".
M.DIGIT_ROW_SLOT = {
	[2] = 1, [3] = 2, [4] = 3, [5] = 4, [6] = 5,
	[7] = 6, [8] = 7, [9] = 8, [10] = 9, [11] = 10,
}

--- Codes the domain wants by name. A key absent from this table and absent from
--- the layout produces nothing, which is correct: it is a key this driver has no
--- opinion about, and under a grab it is still re-emitted untouched.
M.CONTROL_NAME_OF = {
	[M.KEY_BACKSPACE] = "backspace",
	[M.KEY_TAB]       = "tab",
	[M.KEY_ENTER]     = "enter",
	[96]  = "enter",       -- keypad Enter, same meaning to the domain
	[M.KEY_ESC]       = "escape",
	[M.KEY_UP]        = "up",
	[M.KEY_DOWN]      = "down",
	[M.KEY_LEFT]      = "left",
	[M.KEY_RIGHT]     = "right",
	[102] = "home",
	[107] = "end",
	[104] = "pageup",
	[109] = "pagedown",
	[110] = "insert",
	[111] = "delete",
	[59]  = "f1",
	[60]  = "f2",
	[61]  = "f3",
	[62]  = "f4",
	[63]  = "f5",
	[64]  = "f6",
	[65]  = "f7",
	[66]  = "f8",
	[67]  = "f9",
	[68]  = "f10",
	[87]  = "f11",
	[88]  = "f12",
}

--- The KEY_* spelling of a code, for log lines and for the physical-key callback
--- that used to receive one from the text parser. Built from the two tables
--- above rather than written a third time.
local _key_name_of = nil

--- Returns the KEY_* name for a code, or nil when this driver has no name for it.
--- @param code integer evdev keycode.
--- @return string|nil
function M.key_name(code)
	if not _key_name_of then
		_key_name_of = {}
		for c, modifier in pairs(M.MODIFIER_OF) do
			-- Recover the constant's own spelling: MODIFIER_OF collapses left and
			-- right into one word, and the physical-key callback wants them apart.
			_key_name_of[c] = "KEY_" .. modifier:upper()
		end
		_key_name_of[M.KEY_LEFTSHIFT]  = "KEY_LEFTSHIFT"
		_key_name_of[M.KEY_RIGHTSHIFT] = "KEY_RIGHTSHIFT"
		_key_name_of[M.KEY_LEFTCTRL]   = "KEY_LEFTCTRL"
		_key_name_of[M.KEY_RIGHTCTRL]  = "KEY_RIGHTCTRL"
		_key_name_of[M.KEY_LEFTALT]    = "KEY_LEFTALT"
		_key_name_of[M.KEY_RIGHTALT]   = "KEY_RIGHTALT"
		_key_name_of[M.KEY_LEFTMETA]   = "KEY_LEFTMETA"
		_key_name_of[M.KEY_RIGHTMETA]  = "KEY_RIGHTMETA"
		_key_name_of[M.KEY_CAPSLOCK]   = "KEY_CAPSLOCK"
		for c, name in pairs(M.CONTROL_NAME_OF) do
			if not _key_name_of[c] then _key_name_of[c] = "KEY_" .. name:upper() end
		end
	end
	return _key_name_of[code]
end

return M

--- clipboard/adapters/owed_restore.lua

--- ==============================================================================
--- MODULE: Owed Clipboard Restore (Linux)
--- DESCRIPTION:
--- Holds the one clipboard a delivered paste borrowed and has not put back yet.
--- The keyboard is released as soon as the application took the pasted text;
--- the application may still ask for it again (another format, a second read),
--- so the user's own clipboard goes back a little later, from a timer.
---
--- FEATURES & RATIONALE:
--- 1. One restore at most: owing a second one settles the first.
--- 2. Nobody meets the pasted payload meanwhile. Every use the driver makes of
---    the clipboard settles first (clipboard/adapters/clipboard.lua), and so
---    does the press of a key the user copies or pastes with, before that key
---    reaches the application.
--- 3. Without an event loop to call back, the restore runs at once.
--- ==============================================================================

local M = {}

local EvdevCodes = require("platform.input.evdev_codes")
local TimerScheduler = require("core.events.timer_scheduler")

-- The keys a clipboard shortcut starts with: Ctrl and Super before their letter,
-- Insert (Shift+Insert), and the clipboard's own keys.
local CLIPBOARD_KEYS = {
	[EvdevCodes.KEY_LEFTCTRL] = true, [EvdevCodes.KEY_RIGHTCTRL] = true,
	[EvdevCodes.KEY_LEFTMETA] = true, [EvdevCodes.KEY_RIGHTMETA] = true,
	[EvdevCodes.KEY_INSERT] = true, [EvdevCodes.KEY_COPY] = true,
	[EvdevCodes.KEY_PASTE] = true, [EvdevCodes.KEY_CUT] = true,
}

-- The restore still owed: { restore, timer }.
local _owed = nil

--- Runs the owed restore now, if there is one.
function M.settle()
	local owed = _owed
	if not owed then return end
	_owed = nil
	TimerScheduler.cancel(owed.timer)
	owed.restore()
end

--- Owes a restore for later.
--- @param restore function Puts the borrowed clipboard back; called exactly once.
--- @param after_ms number How long the application may still ask for the text.
function M.owe(restore, after_ms)
	M.settle()
	local owed = { restore = restore }
	_owed = owed
	owed.timer = TimerScheduler.after(after_ms / 1000, function()
		if _owed ~= owed then return end
		_owed = nil
		restore()
	end)
	if owed.timer.armed ~= true then M.settle() end
end

--- Settles before a key the user copies or pastes with. Called for every
--- physical press; with nothing owed, almost always, it reads one local.
--- @param code integer evdev key code.
function M.before_press(code)
	if _owed and CLIPBOARD_KEYS[code] then M.settle() end
end

return M

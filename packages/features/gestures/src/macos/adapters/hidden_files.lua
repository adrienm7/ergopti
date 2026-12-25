--- gestures/adapters/hidden_files.lua

--- ==============================================================================
--- MODULE: Hidden Files (macOS)
--- DESCRIPTION:
--- Shows or hides the hidden files with the Finder's own shortcut, Command,
--- Shift and the full stop, which open and save dialogs answer too. Its stored
--- setting is only read when the Finder starts, and restarting the Finder would
--- interrupt a copy.
--- ==============================================================================

local M = {}

local hs = hs
local SyntheticInput = require("platform.input.synthetic_input")

--- The key carrying the full stop on the current input source. French and Belgian
--- keyboards type it with Shift on the semicolon key, and Shift is held anyway.
--- @return string|nil key Nil when no key types it.
function M.key()
	for _, key in ipairs({ ".", ";" }) do
		if type(hs.keycodes.map[key]) == "number" then return key end
	end
	return nil
end

--- Presses the shortcut.
--- @return boolean pressed
function M.press()
	local key = M.key()
	return key ~= nil and SyntheticInput.emit_key_stroke({ "cmd", "shift" }, key, 0) == true
end

return M

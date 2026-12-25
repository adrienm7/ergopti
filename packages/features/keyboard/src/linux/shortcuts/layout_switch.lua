--- shortcuts/engine/layout_switch.lua

--- ==============================================================================
--- MODULE: The System's Layout Switch Keys (Linux)
--- DESCRIPTION:
--- Reads which modifier pairs XKB switches the keyboard layout with (its `grp:`
--- options). XKB switches at the second key's press, so the daemon could only
--- keep it from doing so by holding every Ctrl+Shift back: a shortcut on such a
--- pair is said to do both, in its editor and in the menu.
---
--- FEATURES & RATIONALE:
--- 1. Read once and kept: the desktop's query tools cost tens of milliseconds,
---    and the menu asks at every build. The editor reads it again when it opens.
--- ==============================================================================

local M = {}

-- The pairs of each option, in the order of shortcut_sequences.json release_keys.
local PAIRS_OF_OPTION = {
	["grp:ctrl_shift_toggle"] = { { "left_ctrl", "left_shift" }, { "left_ctrl", "right_shift" } },
	["grp:lctrl_lshift_toggle"] = { { "left_ctrl", "left_shift" } },
	["grp:lctrl_lshift_toggle_rctrl_rshift_toggle"] = { { "left_ctrl", "left_shift" } },
	["grp:shifts_toggle"] = { { "left_shift", "right_shift" } },
}

local _pairs = nil

--- The pairs an option list switches the layout with.
--- @param options string Comma-separated XKB options.
--- @return table pairs Array of { key, key }.
function M.pairs_of(options)
	local found = {}
	for option in options:gmatch("[^,%s]+") do
		for _, pair in ipairs(PAIRS_OF_OPTION[option] or {}) do found[#found + 1] = pair end
	end
	return found
end

--- The pairs the session switches its layout with.
--- @param again boolean|nil Whether to ask the desktop again.
--- @return table pairs Array of { key, key }.
function M.current(again)
	if again or _pairs == nil then
		_pairs = M.pairs_of(require("layouts.adapters.keyboard_layout").session_options())
	end
	return _pairs
end

--- Whether a bound release uses a pair the system switches the layout with.
--- @param bound table Array of { key, key }.
--- @return boolean
function M.meets(bound)
	if #bound == 0 then return false end
	for _, pair in ipairs(M.current()) do
		for _, own in ipairs(bound) do
			if own[1] == pair[1] and own[2] == pair[2] then return true end
		end
	end
	return false
end

return M

--- _shared/layouts/engine/layers/control_signals.lua

--- ==============================================================================
--- MODULE: Native Remap Control Signal Policy
--- DESCRIPTION:
--- Owns the named modifier tags shared by Karabiner emission and Quartz event
--- consumption. Exact tags separate CapsWord edges from one-shot Shift.
--- ==============================================================================

local M = {}
local TAGS = {
	one_shot_shift = { { key = "left_control", flag = "ctrl" }, { key = "left_option", flag = "alt" } },
	capsword_activated = { { key = "left_control", flag = "ctrl" }, { key = "left_option", flag = "alt" },
		{ key = "left_shift", flag = "shift" } },
	capsword_deactivated = { { key = "left_control", flag = "ctrl" }, { key = "left_option", flag = "alt" },
		{ key = "left_command", flag = "cmd" } },
	-- A tap-hold key's own command is about to be sent: the driver's word reset
	-- tells it from the keyboard's own chords (hotstrings.tap_hold_resets_word).
	tap_hold_command = { { key = "left_control", flag = "ctrl" }, { key = "left_option", flag = "alt" },
		{ key = "left_command", flag = "cmd" }, { key = "left_shift", flag = "shift" } },
}

--- Returns a fresh Karabiner output-modifier list for one owned signal.
--- @param signal string Canonical signal name.
--- @return table modifiers Detached native names.
function M.modifiers_for(signal)
	local tags = assert(TAGS[signal], "unknown remap control signal")
	local result = {}
	for _, tag in ipairs(tags) do result[#result + 1] = tag.key end
	return result
end

-- The flags a tag is read against. Caps Lock is a lock, not a key the tag
-- presses, and macOS sets the Fn flag (kCGEventFlagMaskSecondaryFn) on every
-- function-key event, the F20 sentinel included: read against Fn, every tag
-- failed on a real Mac, so a one-shot Shift tap armed nothing and was taken
-- for a navigation-layer entry. No tag uses either flag.
local TAG_FLAGS = { "ctrl", "alt", "cmd", "shift" }
do
	local readable = {}
	for _, flag in ipairs(TAG_FLAGS) do readable[flag] = true end
	for signal, tags in pairs(TAGS) do
		for _, tag in ipairs(tags) do
			assert(readable[tag.flag], "control signal " .. signal .. " uses a flag its decode ignores")
		end
	end
end

--- Decodes exactly one known modifier tag, ignoring Caps Lock and Fn.
--- @param flags table|nil Quartz modifier flags.
--- @return string|nil signal
function M.decode(flags)
	if type(flags) ~= "table" then return nil end
	for signal, tags in pairs(TAGS) do
		local expected, matches = {}, true
		for _, tag in ipairs(tags) do
			if flags[tag.flag] ~= true then matches = false end
			expected[tag.flag] = true
		end
		for _, flag in ipairs(TAG_FLAGS) do
			if flags[flag] == true and not expected[flag] then matches = false end
		end
		if matches then return signal end
	end
	return nil
end

--- Returns the owned one-shot Shift output modifiers.
--- @return table modifiers
function M.one_shot_modifiers()
	return M.modifiers_for("one_shot_shift")
end

--- Whether an event carries exactly the one-shot Shift tag.
--- @param flags table|nil Quartz modifier flags.
--- @return boolean
function M.is_one_shot(flags)
	return M.decode(flags) == "one_shot_shift"
end

return M

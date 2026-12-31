--- tests/support/menu/tray_engine_doubles.lua

--- ==============================================================================
--- MODULE: Tray Engine Doubles
--- DESCRIPTION:
--- The runtime owners the real macOS tray reads while it builds, as doubles:
--- the remap bridge, the gesture engine and the shortcut engine. Every getter
--- answers a neutral value; a test hands in the fields it observes or varies.
--- ==============================================================================

local M = {}

--- A double carrying `fields`, with the caller's own fields over them.
--- @param fields table Neutral surface.
--- @param overrides table|nil Fields of one test.
--- @return table double
local function double(fields, overrides)
	for name, value in pairs(overrides or {}) do fields[name] = value end
	return fields
end

-- What each remap getter answers: every key passes through, the timings are the
-- double's own defaults. get_tap_timeout answers nil and is written out.
local REMAP_ANSWERS = {
	get_enabled = true, get_tap_holds_enabled = true, get_combo_symmetric = false,
	get_tap_action = "none", get_hold_action = "none", get_dance_slot = "none",
	get_combo_combo_action = "none", get_combo_tap_action = "none", get_combo_hold_action = "none",
	get_tap_hold_timeout = 200, get_sticky_timeout = 1000,
	get_lone_modifier_tap_max_ms = 1000, get_simultaneous_threshold = 50,
}

--- A platform.remap double: every getter answers, every engine call raises.
--- @param overrides table|nil
--- @return table
function M.remap(overrides)
	local remap = {
		DEFAULT_TAP_HOLD_TIMEOUT_MS = 200,
		DEFAULT_STICKY_TIMEOUT_MS = 1000,
		DEFAULT_SIMULTANEOUS_THRESHOLD_MS = 50,
		AVAILABLE_ACTIONS = {
			{ id = "none", label = "None", category = "Special", holdable = true, tappable = true },
		},
		TAP_HOLD_KEYS = { { id = "return_or_enter", label = "Enter" } },
		MOD_COMBOS = {},
		NON_CANONICAL_COMBOS = {},
		get_tap_timeout = function() return nil end,
		regenerate = function() error("building the tray must not regenerate") end,
	}
	for getter, answer in pairs(REMAP_ANSWERS) do remap[getter] = function() return answer end end
	return double(remap, overrides)
end

--- The remap double with a held modifier and a chord to draw.
--- @return table
function M.drawn_remap()
	return M.remap({
		AVAILABLE_ACTIONS = {
			{ id = "none", label = "None", category = "Special", holdable = true, tappable = true },
			{ id = "ctrl", label = "Ctrl", category = "Modifiers", holdable = true, tappable = false },
		},
		TAP_HOLD_KEYS = { { id = "left_shift", label = "Left Shift" }, { id = "return_or_enter", label = "Enter" } },
		MOD_COMBOS = { { id = "shift_pair", label = "Shift pair", group = "Shift",
			from = { simultaneous = { { key_code = "left_shift" }, { key_code = "right_shift" } } } } },
		get_hold_action = function() return "ctrl" end,
	})
end

--- The gesture engine surface the gestures submenu reads.
--- @param overrides table|nil
--- @return table
function M.gestures(overrides)
	return double({
		get_sg_names = function() return {} end,
		get_action = function() return "none" end,
		get_action_label = function() return "none" end,
		get_action_parameter = function() return nil end,
		get_mode = function() return "single" end,
		get_sensitivity = function() return 1 end,
	}, overrides)
end

--- The shortcut engine surface the shortcuts submenu reads.
--- @param overrides table|nil
--- @return table
function M.shortcuts(overrides)
	return double({
		list_shortcuts = function() return {} end,
		is_enabled = function() return true end,
		set_wrap_pairs_getter = function() end,
		is_paused = function() return false end,
	}, overrides)
end

return M

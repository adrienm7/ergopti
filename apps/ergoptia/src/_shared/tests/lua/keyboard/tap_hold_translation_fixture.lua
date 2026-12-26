--- _shared/tests/lua/keyboard/tap_hold_translation_fixture.lua

--- ==============================================================================
--- MODULE: Tap-Hold File Translation Fixture
--- DESCRIPTION:
--- A small, controlled layout and macOS context for the contracts of
--- tap_hold.engine.shared_file, so each case states the whole expected result
--- and no shipped data can change it.
--- ==============================================================================

local SharedFile = require("tap_hold.engine.shared_file")

local M = {}

--- The decoded layout data, a fresh table at each call.
function M.layout()
	return {
		layout = { file_name = "tap_hold.toml", tap_hold_section = "tap_hold", combos_section = "mod_combos",
			karabiner_section = "karabiner", meta_section = "_meta" },
		modifiers = { order = { "ctrl", "shift", "alt", "alt_gr", "cmd" },
			hs_names = { ctrl = "ctrl", shift = "shift", option = "alt", cmd = "cmd" },
			hs_hold_actions = { altgr = "alt_gr" } },
		thumb_positions = { left_command = "left_alt" },
		tap_dance = { max_tap_count = 3, tap_field = "tap_action_{n}", hold_field = "hold_after_taps_{n}",
			at_once_keys = { "backspace" }, risky_keys = { "space" }, superseded_by = { copy = { "cut" } } },
	}
end

--- The macOS data of the context, a fresh table at each call.
function M.data()
	local function key(id, code) return { id = id, from = { key_code = code } } end
	local function combo(id, first, second)
		return { id = id, from = { simultaneous = { { key_code = first }, { key_code = second } } } }
	end
	return {
		catalogue = { { id = "caps_lock", key = "caps_lock" }, { id = "left_command", key = "left_command" },
			{ id = "left_control", key = "left_ctrl" }, { id = "escape", key = "escape" } },
		catalogue_ids = { "caps_lock", "left_command", "left_alt", "left_ctrl", "escape", "alt_gr", "tab" },
		tap_hold_keys = { key("caps_lock", "caps_lock"), key("left_command", "left_command"),
			key("left_control", "left_control"), key("escape", "escape") },
		mod_combos = { combo("caps_and_control", "caps_lock", "left_control"),
			combo("command_and_caps", "left_command", "caps_lock") },
		actions = {
			{ id = "nav", hold_layer = "nav" }, { id = "nav_twin", hold_layer = "nav" },
			{ id = "ctrl", modifiers = { "ctrl" } }, { id = "ctrl_twin", modifiers = { "ctrl" } },
			{ id = "hyper", modifiers = { "cmd", "option", "shift" } }, { id = "altgr" }, { id = "enter" },
		},
		aliases = { lctrl = "ctrl" },
		spellings = { mac_copy = "copy" },
	}
end

--- The parsed layout.
function M.spec()
	return SharedFile.parse_spec(M.layout())
end

--- The macOS context.
function M.context()
	return SharedFile.hs_context(M.spec(), M.data())
end

--- Whether a value is a table of named fields, as the driver's test is.
function M.is_table(value)
	return type(value) == "table" and value[1] == nil
end

return M

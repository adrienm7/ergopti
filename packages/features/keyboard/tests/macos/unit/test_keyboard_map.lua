--- tests/unit/keyboard/test_keyboard_map.lua

--- ==============================================================================
--- MODULE: My Keyboard (macOS)
--- DESCRIPTION:
--- keyboard/ui/keyboard_map.lua gives the page what the engines hold:
--- each owner is asked through the getter its own menu uses, a pause and each
--- feature's switch turn its rows off, and the characters come from the
--- emulation, else from the system's layout.
--- ==============================================================================

local helpers = require("tests.helpers")

local Contract = require("tests.lua.keyboard.keyboard_map_contract")
Contract.register(helpers)

local LABELS = { backspace = "⌫ Backspace", caps_word = "CapsWord", copy = "Copy", none = "∅" }

--- Every owner the window reads, stubbed.
local function stubs(opts)
	return {
		["keyboard.engine"] = {
			AVAILABLE_ACTIONS = { { id = "hold_nav", label = "Layer", hold_layer = "nav" }, { id = "hold_ctrl", label = "Ctrl held" } },
			TAP_HOLD_KEYS = { { id = "left_command" }, { id = "caps_lock" } },
			MOD_COMBOS = {
				{ id = "a", from = { simultaneous = { { key_code = "left_command" }, { key_code = "caps_lock" } } } },
				{ id = "b", from = { simultaneous = { { key_code = "caps_lock" }, { key_code = "left_command" } } } },
				{ id = "hidden", menu_hidden = true, from = { simultaneous = { { key_code = "tab" }, { key_code = "fn" } } } },
			},
			NON_CANONICAL_COMBOS = { a = true },
			get_tap_holds_enabled = function() return true end,
			get_key_combinations_enabled = function() return opts.pairs_on ~= false end,
			get_mod_combos_enabled = function() return true end,
			get_combo_symmetric = function() return true end,
			get_tap_action = function(id) return id == "left_command" and "backspace" or "none" end,
			get_hold_action = function(id) return id == "left_command" and "hold_nav" or "hold_ctrl" end,
			get_combo_tap_action = function(id) return id == "a" and "caps_word" or "none" end,
			get_combo_hold_action = function(id) return id == "a" and "hold_nav" or "none" end,
			get_combo_combo_action = function() return "copy" end,
			get_dance_slot = function(id, field)
				return id == "left_command" and ({ tap_action_2 = "copy", hold_after_taps_1 = "hold_nav" })[field] or "none"
			end,
			get_nav_layer = function() return { KeyA = "copy" } end,
		},
		["gestures.engine"] = {
			get_action_label = function(action) return LABELS[action] end,
			is_enabled = function() return true end,
			get_all_actions = function() return { swipe_3_up = "copy", swipe_3_down = "none" } end,
		},
		["shortcuts.engine.keyboard_shortcuts"] = {
			is_started = function() return true end,
			get_assignments = function() return { primary_g = "copy" } end,
			physical_slot_descriptor = function() return nil end,
			physical_code = function(keycode) return ({ [0] = "KeyA", [36] = "Enter", [50] = "Backquote" })[keycode] end,
		},
		["shortcuts.engine.script_control"] = {
			is_paused = function() return opts.paused == true end,
			get_shortcut_actions = function() return { script_altgr_enter = "backspace" } end,
			slots = function() return { { id = "script_altgr_enter" } } end,
			-- Resuming runs during the pause.
			slot_runs = function() return true end,
		},
		["shortcuts.engine.tap_keys"] = {
			keys = function() return { { id = "number_row_left", hs = { 50, 10 } } } end,
			get_action = function() return "copy" end,
		},
		["shortcuts.engine.sequences"] = {
			list = function()
				return { { id = "double-shift", kind = "taps", count = 2, steps = { { modifiers = { "shift" } } },
					action = "caps_word", scope = "all", apps = {}, enabled = true, refused = false } }
			end,
		},
		["layouts.engine.registry.emulation"] = {
			levels = function() return opts.levels end,
			status = function() return { id = "ergopti" } end,
		},
	}
end

--- The window's snapshot.
local function snapshot()
	local previous_keycodes = hs.keycodes
	hs.keycodes = { map = { [0] = "q", [36] = "return" }, currentLayout = function() return "French" end }
	package.loaded["keyboard.ui.keyboard_map"] = nil
	local ok, result = pcall(function() return require("keyboard.ui.keyboard_map").snapshot() end)
	package.loaded["keyboard.ui.keyboard_map"] = nil
	hs.keycodes = previous_keycodes
	if not ok then error(result, 0) end
	return result
end

Contract.register_window(helpers, {
	os = "macos", stubs = stubs, snapshot = snapshot, primary = "cmd", tap_holds = 5,
	system = { code = "KeyA", text = "q" },
	check_system = function(found) helpers.assert_nil(found.levels.base.Enter, "a named key types no character") end,
})

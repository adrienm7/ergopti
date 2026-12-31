--- tests/unit/menu/structure/test_keyboard_map.lua

--- ==============================================================================
--- MODULE: My Keyboard (Linux)
--- DESCRIPTION:
--- keyboard/ui/keyboard_map.lua gives the page what this daemon's engines hold:
--- each owner is asked through the getter its own menu uses, a pause and each
--- feature's switch turn its rows off, and the characters come from the
--- emulation, else from the session's keymap.
--- ==============================================================================

local helpers = require("tests.helpers")

local Contract = require("tests.lua.keyboard.keyboard_map_contract")
Contract.register(helpers)

local LABELS = { backspace = "⌫ Backspace", caps_word = "CapsWord", copy = "Copy", none = "∅" }

--- Every owner the window reads, stubbed.
local function stubs(opts)
	return {
		["tap_hold.engine.manager"] = {
			is_initialized = function() return true end,
			feature_enabled = function() return true end,
			key_catalog = function() return { { id = "left_alt" }, { id = "caps_lock" } } end,
			keys = function() return { left_alt = { tap_action = "backspace", hold_layer = "nav",
				tap_action_2 = "copy", hold_after_taps_1 = "nav" } } end,
			hold_options = function() return { { id = "nav", kind = "layer" }, { id = "ctrl", kind = "modifier" } } end,
			nav_layer = function() return { KeyA = "copy" } end,
			tap_dance_fields = function() return Contract.dance().fields end,
		},
		["gestures.engine.manager"] = {
			get_action_label = function(action) return LABELS[action] end,
			is_enabled = function() return true end,
			get_all_actions = function() return { swipe_3_up = "copy", swipe_3_down = "none" } end,
			slot_label = function(slot) return "gesture " .. slot end,
		},
		["shortcuts.engine.key_combinations"] = {
			is_enabled = function() return opts.pairs_on ~= false end,
			get_action = function(pair) return pair == "left_alt_then_caps_lock" and "caps_word" or "none" end,
			get_hold = function(pair) return pair == "left_alt_then_caps_lock" and "nav" or "none" end,
			-- Symmetric: the pair in the other order owns the chord.
			chord_pair = function() return "caps_lock_then_left_alt" end,
			get_chord = function() return "copy" end,
		},
		["shortcuts.engine.keyboard_shortcuts"] = {
			get_assignments = function() return { primary_g = "copy" } end,
			physical_slot_descriptor = function() return nil end,
			physical_code = function(evdev) return ({ [16] = "KeyQ", [26] = "BracketLeft", [41] = "Backquote" })[evdev] end,
		},
		["shortcuts.engine.script_chords"] = {
			slots = function() return { { id = "script_altgr_enter" } } end,
			get_action = function() return "backspace" end,
			-- Resuming runs during the pause.
			slot_runs = function() return true end,
		},
		["shortcuts.engine.tap_keys"] = {
			keys = function() return { { id = "number_row_left", linux = 41 } } end,
			get_action = function() return "copy" end,
		},
		["shortcuts.engine.sequences"] = {
			list = function()
				return { { id = "double-shift", kind = "taps", count = 2, steps = { { modifiers = { "shift" } } },
					action = "caps_word", scope = "all", apps = {}, enabled = true, refused = false } }
			end,
		},
		["shortcuts.engine.manager"] = { is_enabled = function() return true end },
		["layouts.engine.registry.emulation"] = {
			levels = function() return opts.levels end,
			status = function() return { id = "ergopti" } end,
		},
		["layouts.adapters.keyboard_layout"] = {
			base_symbol = function(evdev)
				return ({ [16] = { text = "a", dead = false }, [26] = { text = "^", dead = true } })[evdev]
			end,
			layout_name = function() return "French" end,
		},
	}
end

--- The window's snapshot.
local function snapshot(opts)
	local Map = helpers.load_module("keyboard.ui.keyboard_map")
	return Map.snapshot({ is_paused = function() return opts.paused == true end })
end

helpers.describe("my keyboard without the tap-hold engine", function()
	helpers.it("shows the rest, and nothing the engine would run", function()
		local owners, saved = stubs({}), {}
		-- The engine did not start: each of its other getters refuses the call.
		owners["tap_hold.engine.manager"] = setmetatable({ is_initialized = function() return false end }, {
			__index = function(_, name) error("tap-hold manager used before init(): " .. name) end })
		for name, owner in pairs(owners) do saved[name], package.loaded[name] = package.loaded[name] or false, owner end
		local ok, map = pcall(snapshot, {})
		for name, owner in pairs(saved) do package.loaded[name] = owner or nil end
		helpers.assert_true(ok, tostring(map))
		helpers.assert_true(#map.rows > 0, "the shortcuts still show")
		local drawn = require("core.text.engine.json").encode(map.rows)
		for _, family in ipairs({ "tap_hold", "pair", "layer" }) do
			helpers.assert_eq(drawn:find('"family":"' .. family .. '"', 1, true), nil, family)
		end
	end)
end)

Contract.register_window(helpers, {
	os = "linux", stubs = stubs, snapshot = snapshot, primary = "ctrl", tap_holds = 4,
	system = { code = "KeyQ", text = "a" },
	check_system = function(found) helpers.assert_eq(found.levels.base.BracketLeft.dead, "^") end,
})

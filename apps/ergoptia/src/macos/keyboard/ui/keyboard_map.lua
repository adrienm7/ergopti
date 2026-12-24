--- keyboard/ui/keyboard_map.lua

--- ==============================================================================
--- MODULE: My Keyboard Window
--- DESCRIPTION:
--- « My keyboard » on macOS: gives the shared page (_shared/ui/keyboard_map)
--- what the engines hold in memory, through the shared snapshot
--- (_shared/keyboard/engine/keyboard_map.lua), and opens a setting's own editor
--- when the page asks.
---
--- FEATURES & RATIONALE:
--- 1. Every row comes from the owner that runs it, and nothing is read from a
---    file again: the settings the Karabiner rules were last built from.
--- 2. The snapshot is built when the page asks: a closed window costs nothing.
--- 3. The layout in use is the emulation's, level by level; without it, the
---    characters of the system's layout, on its first level alone.
--- ==============================================================================

local M = {}

local Defaults = require("keyboard.engine.runtime.defaults")
local I18n = require("core.i18n.engine.i18n")
local KeyboardMap = require("keyboard.engine.keyboard_map")
local KeyNames = require("platform.input.keycodes.key_names")
local SessionWindow = require("core.ui.ui.session_window")
local SystemLayout = require("keyboard.adapters.system_layout")

local OS = "macos"
-- The virtual keycodes of a Mac keyboard's own keys (HIToolbox Events.h).
local LAST_KEYCODE = 127

local window = SessionWindow.new({ app_id = KeyboardMap.APP_ID, bridge = KeyboardMap.BRIDGE_NAME,
	name = "keyboard map", receive = KeyboardMap.RECEIVE })




-- ==================================
-- ==================================
-- ======= 1/ The layout ============
-- ==================================
-- ==================================

--- The layout typing uses now: its name and what its keys type.
--- @return string name
--- @return table levels emulation_levels M.of's shape.
local function layout()
	local Emulation = require("layouts.engine.registry.emulation")
	local KeyboardShortcuts = require("shortcuts.engine.keyboard_shortcuts")
	local base = {}
	for keycode = 0, LAST_KEYCODE do
		local character, code = SystemLayout.key(keycode), KeyboardShortcuts.physical_code(keycode)
		-- A named key reads by its name there (« return »), never by one character.
		if type(character) == "string" and utf8.len(character) == 1 and code ~= nil then base[code] = character end
	end
	return KeyboardMap.over_system(SystemLayout.name(), base, Emulation.status().id, Emulation.levels())
end




-- ==================================
-- ==================================
-- ======= 2/ The settings ==========
-- ==================================
-- ==================================

--- A hold action as the shared snapshot takes one: the layer it opens, or itself.
local function hold_of(definitions, action)
	local definition = definitions[action]
	if definition ~= nil and definition.hold_layer ~= nil then return { layer = definition.hold_layer } end
	return { action = action }
end

--- The tap-hold keys and the navigation layer their holds open.
local function add_tap_holds(map, remap, definitions, live)
	local on = live and remap.get_tap_holds_enabled() == true
	for _, key in ipairs(remap.TAP_HOLD_KEYS) do
		local hold = hold_of(definitions, remap.get_hold_action(key.id))
		local fields = { tap_action = remap.get_tap_action(key.id), hold_layer = hold.layer, hold_action = hold.action }
		for _, field in ipairs(Defaults.tap_dance_fields.all) do fields[field] = remap.get_dance_slot(key.id, field) end
		map:tap_hold(key.id, fields, on)
	end
	map:layer(remap.get_nav_layer(), on)
end

--- The ordered pairs of keys and the pairs pressed together.
local function add_pairs(map, remap, definitions, live)
	local on = live and remap.get_key_combinations_enabled() == true
	local chords_on = remap.get_mod_combos_enabled() == true
	local symmetric = remap.get_combo_symmetric() == true
	for _, combo in ipairs(remap.MOD_COMBOS) do
		local keys = not combo.menu_hidden and type(combo.from) == "table" and combo.from.simultaneous
		if type(keys) == "table" and keys[1] and keys[2] then
			-- Under symmetry one of the two orders owns the chord of both.
			local owned = chords_on and not (symmetric and remap.NON_CANONICAL_COMBOS[combo.id])
			map:pair(keys[1].key_code, keys[2].key_code, {
				tap = remap.get_combo_tap_action(combo.id),
				hold = hold_of(definitions, remap.get_combo_hold_action(combo.id)),
				chord = owned and remap.get_combo_combo_action(combo.id) or nil,
			}, on)
		end
	end
end

--- The shortcuts, the chords that manage the app and the number-row tap keys.
local function add_shortcuts(map, live)
	local KeyboardShortcuts = require("shortcuts.engine.keyboard_shortcuts")
	local ScriptControl = require("shortcuts.engine.script_control")
	local TapKeys = require("shortcuts.engine.tap_keys")
	local on = live and KeyboardShortcuts.is_started() == true
	map:shortcuts(KeyboardShortcuts.get_assignments(), on, KeyboardShortcuts.physical_slot_descriptor)
	local chords = ScriptControl.get_shortcut_actions()
	for _, slot in ipairs(ScriptControl.slots()) do
		-- A chord that leaves the pause runs while it lasts.
		map:script(slot.id, chords[slot.id], ScriptControl.slot_runs(slot.id, not live))
	end
	map:tap_keys(TapKeys, on, function(key) return KeyboardShortcuts.physical_code(key.hs[1]) end)
end

--- What every key does now.
--- @return table snapshot
function M.snapshot()
	local remap, gestures = require("keyboard.engine"), require("gestures.engine")
	local live = require("shortcuts.engine.script_control").is_paused() ~= true
	local definitions = {}
	for _, action in ipairs(remap.AVAILABLE_ACTIONS) do definitions[action.id] = action end
	local name, levels = layout()
	local map = KeyboardMap.new({
		os = OS, paused = not live, layout = name, levels = levels,
		label = function(action)
			return definitions[action] and definitions[action].label or gestures.get_action_label(action)
		end,
		hold_label = function(modifiers) return KeyNames.combo_label(modifiers, OS, I18n.get) end,
		dance = { fields = Defaults.tap_dance_fields, hold_of = function(action) return hold_of(definitions, action) end },
	})
	add_tap_holds(map, remap, definitions, live)
	add_pairs(map, remap, definitions, live)
	add_shortcuts(map, live)
	map:sequences(require("shortcuts.engine.sequences").list())
	map:gestures(gestures.get_all_actions(), live and gestures.is_enabled() == true,
		function(slot) return I18n.get("gesture.slots." .. slot) end)
	return map:snapshot()
end




-- ==================================
-- ==================================
-- ======= 3/ The window ============
-- ==================================
-- ==================================

--- Opens or focuses the window (the menu's row and the open_keyboard_map action).
--- @return boolean opened
function M.open()
	return window:open(function()
		return { session = KeyboardMap.session({
			snapshot = M.snapshot,
			edit_layer = function() return require("core.ui.ui.window_toggle").press("studio_nav") end,
			edit_sequences = function() return require("shortcuts.ui.sequences_editor").open() end,
		}) }
	end)
end

--- The open window, for core.ui.ui.window_toggle (nil when closed).
--- @return userdata|nil view
function M.window() return window:view() end

--- Closes the open window.
--- @return boolean closed
function M.close() return window:dismiss() end

return M

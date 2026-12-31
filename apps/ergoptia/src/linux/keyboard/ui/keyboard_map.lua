--- keyboard/ui/keyboard_map.lua

--- ==============================================================================
--- BRIDGE HANDLER: My Keyboard
--- DESCRIPTION:
--- « My keyboard » on Linux: gives the shared page (common/ui/keyboard_map)
--- what the engines of this daemon hold in memory, through the shared snapshot
--- (common/keyboard/engine/keyboard_map.lua), and opens a setting's own editor
--- when the page asks. Bridge name: "keyboard_map_bridge".
---
--- FEATURES & RATIONALE:
--- 1. Every row comes from the owner that runs it, so the window never shows a
---    setting the daemon refused, and nothing is read from a file again.
--- 2. The snapshot is built when the page asks: a closed window costs nothing.
--- 3. The layout in use is the emulation's, level by level; without it, the
---    characters of the session's keymap, on its first level alone.
--- ==============================================================================

local M = {}

local I18n = require("core.i18n.engine.i18n")
local KeyboardMap = require("keyboard.engine.keyboard_map")
local KeyNames = require("platform.input.keycodes.key_names")
local SessionWindow = require("core.ui.ui.session_window")
local Shared = require("tap_hold.engine.key_combinations")

M.bridge_name = KeyboardMap.BRIDGE_NAME

local OS = "linux"

local window = SessionWindow.new({ app_id = KeyboardMap.APP_ID, name = "keyboard map", receive = KeyboardMap.RECEIVE })




-- ==================================
-- ==================================
-- ======= 1/ The settings ==========
-- ==================================
-- ==================================

--- The tap-hold keys and the navigation layer their holds open.
local function add_tap_holds(map, tap_holds, live)
	local on = live and tap_holds.feature_enabled() == true
	local keys = tap_holds.keys()
	for _, entry in ipairs(tap_holds.key_catalog()) do
		if keys[entry.id] then map:tap_hold(entry.id, keys[entry.id], on) end
	end
	map:layer(tap_holds.nav_layer(), on)
end

-- The tap-dance fields of a keyboard without the tap-hold engine: no key has any.
local NO_DANCE = { fields = { max_count = 1, taps = {}, holds = {} }, hold_of = function() return {} end }

--- What a hold after some taps does: a layer, modifiers or an action.
local function dance_hold_of(tap_holds)
	local kinds = {}
	for _, option in ipairs(tap_holds.hold_options()) do kinds[option.id] = option.kind end
	return function(value) return { [kinds[value] or "action"] = value } end
end

--- The ordered pairs of keys and the pairs pressed together.
local function add_pairs(map, tap_holds, live)
	local Combinations = require("shortcuts.engine.key_combinations")
	local on = live and Combinations.is_enabled() == true
	local layers = {}
	for _, option in ipairs(tap_holds.hold_options()) do layers[option.id] = option.kind == "layer" end
	local keys = tap_holds.key_catalog()
	for _, first in ipairs(keys) do
		for _, second in ipairs(keys) do
			if first.id ~= second.id then
				local pair = Shared.pair(first.id, second.id)
				local hold = Combinations.get_hold(pair)
				map:pair(first.id, second.id, {
					tap = Combinations.get_action(pair),
					hold = layers[hold] and { layer = hold } or { modifier = hold },
					-- A chord has one entry for its two orders.
					chord = Combinations.chord_pair(pair) == pair and Combinations.get_chord(pair) or nil,
				}, on)
			end
		end
	end
end

--- The shortcuts, the chords that manage the app and the number-row tap keys.
local function add_shortcuts(map, live)
	local KeyboardShortcuts = require("shortcuts.engine.keyboard_shortcuts")
	local ScriptChords = require("shortcuts.engine.script_chords")
	local TapKeys = require("shortcuts.engine.tap_keys")
	local on = live and require("shortcuts.engine.manager").is_enabled() == true
	map:shortcuts(KeyboardShortcuts.get_assignments(), on, KeyboardShortcuts.physical_slot_descriptor)
	for _, slot in ipairs(ScriptChords.slots()) do
		-- A chord that leaves the pause runs while it lasts.
		map:script(slot.id, ScriptChords.get_action(slot.id), ScriptChords.slot_runs(slot.id, not live))
	end
	map:tap_keys(TapKeys, on, function(key) return KeyboardShortcuts.physical_code(key.linux) end)
end

--- What every key does now.
--- @param state table The daemon's state; is_paused says whether it is paused.
--- @return table snapshot
function M.snapshot(state)
	local TapHolds, Gestures = require("tap_hold.engine.manager"), require("gestures.engine.manager")
	local paused = type(state.is_paused) == "function" and state.is_paused() == true
	-- Without the engine no tap-hold and no key combination runs: neither is drawn.
	local remaps = TapHolds.is_initialized()
	local name, levels = require("keyboard.ui.typed_layout").now()
	local map = KeyboardMap.new({
		os = OS, paused = paused, layout = name, levels = levels,
		label = Gestures.get_action_label,
		hold_label = function(modifiers) return KeyNames.combo_label(modifiers, OS, I18n.get) end,
		dance = remaps and { fields = TapHolds.tap_dance_fields(), hold_of = dance_hold_of(TapHolds) } or NO_DANCE,
	})
	if remaps then
		add_tap_holds(map, TapHolds, not paused)
		add_pairs(map, TapHolds, not paused)
	end
	add_shortcuts(map, not paused)
	map:sequences(require("shortcuts.engine.sequences").list())
	map:gestures(Gestures.get_all_actions(), not paused and Gestures.is_enabled() == true,
		Gestures.slot_label)
	return map:snapshot()
end




-- ==================================
-- ==================================
-- ======= 2/ The window ============
-- ==================================
-- ==================================

--- Opens the window, or brings the open one to the front.
--- @return boolean opened
function M.open()
	return window:open(function()
		local owner = {}
		owner.session = KeyboardMap.session({
			snapshot = function() return M.snapshot(owner.state or {}) end,
			edit_layer = function()
				return require("layouts.ui.layout_manager.bridge").open_editor_window(
					require("core.ui.ui.webview_manager"), { nav = true })
			end,
			edit_sequences = function() return require("shortcuts.ui.sequences_editor").open() end,
		})
		return owner
	end)
end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message.
--- @param state table|nil The daemon's state.
--- @param context table Native manager context with epoch and close capability.
--- @return nil Responses use the page's callback.
function M.on_message(payload, state, context)
	if window.active then window.active.state = state end
	return window:on_message(payload, context)
end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function M.on_window_closed(epoch)
	window:on_window_closed(epoch)
end

--- Test seam: forgets the session.
function M._reset()
	window:reset()
end

return M

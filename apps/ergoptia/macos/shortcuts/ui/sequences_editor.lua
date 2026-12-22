--- shortcuts/ui/sequences_editor.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Editor Window (macOS)
--- DESCRIPTION:
--- Presents the shared editor of the double taps and sequences
--- (_shared/ui/shortcut_sequences_editor) in an owned WebView and binds it to
--- the shared session (_shared/shortcuts/engine/sequences/editor.lua): this host
--- reads and writes config.toml through the preferences owner, opens the shared
--- action picker and has the running shortcuts read the file after each change.
---
--- FEATURES & RATIONALE:
--- 1. A write is conditional on the bytes it was computed from, so an edit made
---    elsewhere in between is never overwritten.
--- 2. An action that needs a value stays listed and greyed, with the reason:
---    this window has no place to ask for it.
--- 3. Works while paused, as every configuration window does (EDD-1).
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.logger")
local ui_builder = require("core.ui.ui.builder")
local Editor = require("shortcuts.engine.sequences.editor")
local Sequences = require("shortcuts.engine.sequences")
local Driver = require("shortcuts.engine.sequences.driver")
local Display = require("shortcuts.engine.sequences.display")
local Manifest = require("menu.engine.manifest_reader")
local I18n = require("core.i18n.engine.i18n")
local SessionWindow = require("core.ui.ui.session_window")
local LOG = Editor.APP_ID
local DRIVER = "macos"
local window = SessionWindow.new({
	app_id = Editor.APP_ID, bridge = Editor.BRIDGE_NAME, receiver = "receiveShortcutSequences",
	name = "shortcut sequence editor", builder = ui_builder, logger = Logger,
	geometry = function() return ui_builder.get_app_geometry("shortcut_sequences_editor") end,
})

--- Writes rows to config.toml, then has the running shortcuts read them.
--- @param updates table
--- @return boolean committed
local function write(updates)
	local Preferences = require("settings.engine.preferences.preferences")
	local called, committed = pcall(function()
		local _, source = Sequences.read_config()
		return Preferences.publish_owned(require("settings.engine.paths").get("ConfigTomlPath"),
			Preferences.prepare_shortcut_updates(source, updates), source)
	end)
	if not called or committed ~= true then
		Logger.error(LOG, "The shortcut sequences could not be saved: %s.", tostring(committed))
		return false
	end
	Sequences.reload()
	return true
end

--- Opens the shared action picker for a trigger.
local function pick(trigger, current, on_picked)
	local gestures = require("gestures.engine")
	local items = require("layouts.ui.menu.keyboard_slots").build_action_items(gestures)
	-- Greys the actions whose requirement is absent (the AI switched off).
	require("shortcuts.ui.menu.utils").picker_parameter_fields(gestures, items)
	for _, item in ipairs(items) do
		if item.type == "action" and gestures.get_action_parameter_spec(item.id) then
			item.parameter, item.parameterValue = nil, nil
			item.disabled, item.hint = true, I18n.get("shortcut_sequences.editor.needs_value")
		end
	end
	return require("shortcuts.ui.action_picker").open({
		title = Display.trigger(DRIVER, trigger, I18n.get), current = current, items = items,
	}, function(action)
		if type(action) ~= "string" or gestures.get_action_parameter_spec(action) then return false end
		return on_picked(action)
	end) == true
end

--- What the tap-holds take from the lone modifier taps.
local function claimed()
	local Keyboard = require("keyboard.engine")
	return Driver.claimed_modifiers(Sequences.modifiers(), Keyboard.claims_tap, function(key)
		local tap = Keyboard.get_tap_action(key)
		if tap == "none" then return nil end
		return require("tap_hold.ui.menu_tap_holds").action_label(Keyboard, tap)
	end)
end

--- The ports of one editor session.
local function ports(owner)
	local own = {
		read = function() return (Sequences.read_config()) end,
		write = write,
		pick = pick,
		label = function(action) return require("gestures.engine").get_action_label(action) end,
		claimed = claimed,
		push = function(state) window:send(owner, state) end,
	}
	for name, port in pairs(Driver.editor_ports(DRIVER, Sequences, Manifest)) do own[name] = port end
	return own
end

--- Opens or focuses the editor window.
--- @return boolean opened
function M.open()
	return window:open(function(owner) return Editor.new(ports(owner)) end)
end

return M

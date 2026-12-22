--- shortcuts/ui/sequences_editor.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Editor Window (Linux)
--- DESCRIPTION:
--- Presents the shared editor of the double taps and sequences
--- (_shared/ui/shortcut_sequences_editor) and binds it to the shared session
--- (_shared/shortcuts/engine/sequences/editor.lua): this host reads and writes
--- config.toml, opens the shared action picker and has the running shortcuts
--- read the file again after each change.
---
--- FEATURES & RATIONALE:
--- 1. A write is conditional on the bytes it was computed from, so an edit made
---    elsewhere in between is never overwritten.
--- 2. An action that needs a value stays listed and greyed, with the reason:
---    this window has no place to ask for it.
--- 3. Works while paused, as every configuration window does (EDD-1).
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local SessionWindow = require("core.ui.ui.session_window")
local Editor = require("shortcuts.engine.sequences.editor")
local Sequences = require("shortcuts.engine.sequences")
local Driver = require("shortcuts.engine.sequences.driver")
local Display = require("shortcuts.engine.sequences.display")
local Manifest = require("menu.engine.manifest_reader")
local I18n = require("core.i18n.engine.i18n")

-- The manager opens a page only for the bridge its host names.
local M = { bridge_name = Editor.BRIDGE_NAME }
local LOG = Editor.APP_ID
local DRIVER = "linux"

local window = SessionWindow.new({
	app_id = Editor.APP_ID, receiver = "receiveShortcutSequences", name = "shortcut sequence editor",
	manager = function() return require("core.ui.ui.webview_manager") end,
})

--- Writes rows to config.toml, then has the running shortcuts read them.
--- @param updates table
--- @return boolean committed
local function write(updates)
	local Writer = require("core.text.engine.toml_codec.writer")
	local path = require("settings.engine.paths").config("config.toml")
	local content, status = Writer.read_classified(path)
	if status ~= "ok" and status ~= "absent" then return false end
	local committed, detail = Writer.batch_write(path, updates, nil, { status = status, content = content })
	if committed ~= true then
		Logger.error(LOG, "The shortcut sequences could not be saved: %s.", tostring(detail))
		return false
	end
	Sequences.reload()
	return true
end

--- The picker's items, an action that needs a value greyed with the reason.
local function picker_items(Gestures)
	local items = Gestures.get_picker_items()
	for _, item in ipairs(items) do
		if item.type == "action" and Gestures.get_action_parameter_spec(item.id) then
			item.disabled, item.hint = true, I18n.get("shortcut_sequences.editor.needs_value")
		end
	end
	return items
end

--- What the tap-holds take from the lone modifier taps.
local function claimed(gestures)
	local TapHold = require("tap_hold.engine.manager")
	if not TapHold.is_initialized() then
		return Driver.claimed_modifiers(Sequences.modifiers(), function() return false end)
	end
	return Driver.claimed_modifiers(Sequences.modifiers(), TapHold.claims_tap, function(key)
		local tap = TapHold.get_tap_action(key)
		if tap == nil or tap == "" then return nil end
		return require("tap_hold.ui.menu_tap_holds")._tap_hold_action_label(tap, gestures)
	end)
end

--- The ports of one editor session.
local function ports(owner)
	local Gestures = require("gestures.engine.manager")
	local own = {
		read = Sequences.read_config,
		write = write,
		pick = function(trigger, current, on_picked)
			return require("menu.ui.builder.dialogs").open_action_picker(Display.trigger(DRIVER, trigger, I18n.get), current,
				require("shortcuts.engine.sequences.config").binding_id(trigger), function(action)
					if Gestures.get_action_parameter_spec(action) then return false end
					return on_picked(action)
				end, picker_items(Gestures)) == true
		end,
		label = function(action) return Gestures.get_action_label(action) end,
		claimed = function() return claimed(Gestures) end,
		push = function(state) window:send(owner, state) end,
	}
	local function layout_pairs() return require("shortcuts.engine.layout_switch").current(true) end
	for name, port in pairs(Driver.editor_ports(DRIVER, Sequences, Manifest, layout_pairs)) do own[name] = port end
	return own
end

--- Opens the editor, or brings forward the one already open.
--- @return boolean opened
function M.open()
	return window:open(function(owner) return Editor.new(ports(owner)) end)
end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message.
--- @param _state table|nil Unused daemon state.
--- @param context table Native manager context with epoch and close capability.
function M.on_message(payload, _state, context) window:on_message(payload, context) end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function M.on_window_closed(epoch) window:on_closed(epoch) end

--- Test seam: forgets the session.
function M._reset() window:reset() end

return M

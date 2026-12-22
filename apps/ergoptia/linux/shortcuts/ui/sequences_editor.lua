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

local M = {}
local Logger = require("core.logger.engine.shim")
local Json = require("core.text.engine.json")
local Editor = require("shortcuts.engine.sequences.editor")
local Sequences = require("shortcuts.engine.sequences")
local Driver = require("shortcuts.engine.sequences.driver")
local Display = require("shortcuts.engine.sequences.display")
local Manifest = require("menu.engine.manifest_reader")
local I18n = require("core.i18n.engine.i18n")
local LOG = Editor.APP_ID
local APP = Editor.APP_ID
local DRIVER = "linux"

local active = nil

--- Ends a window's session.
local function retire(owner)
	if active == owner then active = nil end
	owner.session:close()
end

--- Hands the state to the owned page.
local function push(owner, state)
	if active ~= owner then return end
	local encoded = Json.encode(state)
	if type(encoded) ~= "string" then error("the sequence editor state could not be encoded") end
	require("core.ui.ui.webview_manager").eval_js(APP,
		"if(window.receiveShortcutSequences)window.receiveShortcutSequences(" .. encoded .. ")")
end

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

--- The ports of one editor session.
local function ports(owner)
	local Gestures = require("gestures.engine.manager")
	return {
		driver = DRIVER,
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
		slots = Driver.assigned_slots,
		claimed = function()
			local TapHold = require("tap_hold.engine.manager")
			if not TapHold.is_initialized() then return Driver.claimed_modifiers(Sequences.modifiers(), function() return false end) end
			return Driver.claimed_modifiers(Sequences.modifiers(), TapHold.claims_tap, function(key)
				local tap = TapHold.get_tap_action(key)
				if tap == nil or tap == "" then return nil end
				return require("tap_hold.ui.menu_tap_holds")._tap_hold_action_label(tap, Gestures)
			end)
		end,
		manifest_default = Manifest.default_for,
		manifest_rows = Manifest.declared_section_entries,
		presets = function(key) return Manifest.find_declared_entry_by_path(key).preset_values end,
		suspend = Sequences.suspend,
		push = function(state) push(owner, state) end,
	}
end

--- Opens the editor, or brings forward the one already open.
--- @return boolean opened
function M.open()
	local manager = require("core.ui.ui.webview_manager")
	if active and active.opening then return false end
	if active and manager.current_epoch(APP) == active.epoch then return manager.show(APP) == true end
	if active then retire(active) end
	local owner = { opening = true }
	owner.session = Editor.new(ports(owner))
	active = owner
	Logger.start(LOG, "Opening the shortcut sequence editor…")
	local ok, opened = pcall(manager.show, APP)
	if not ok or opened ~= true then
		retire(owner)
		Logger.error(LOG, "The shortcut sequence editor could not open: %s.", tostring(opened))
		return false
	end
	if active ~= owner then return false end
	owner.opening = false
	owner.epoch = owner.epoch or manager.current_epoch(APP)
	if owner.epoch == nil then
		retire(owner)
		Logger.error(LOG, "The shortcut sequence editor has no native page ownership.")
		return false
	end
	Logger.success(LOG, "Shortcut sequence editor opened.")
	return true
end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message.
--- @param _state table|nil Unused daemon state.
--- @param context table Native manager context with epoch and close capability.
--- @return nil Responses use the page's receiveShortcutSequences callback.
function M.on_message(payload, _state, context)
	local owner = active
	local manager = require("core.ui.ui.webview_manager")
	local epoch = type(context) == "table" and context.epoch or nil
	if not owner or epoch == nil or manager.current_epoch(APP) ~= epoch then return nil end
	-- WebKit can deliver ready while show() is still creating the native view.
	if owner.epoch == nil then owner.epoch = epoch end
	if owner.epoch ~= epoch then return nil end
	local reply, close = owner.session:handle(payload)
	if active ~= owner or manager.current_epoch(APP) ~= epoch then return nil end
	if close then
		if type(context.close_owned_window) == "function" and context.close_owned_window() == true then
			retire(owner)
			Logger.info(LOG, "Shortcut sequence editor closed.")
		else
			Logger.warn(LOG, "The shortcut sequence editor close was refused.")
		end
		return nil
	end
	if type(reply) == "table" then push(owner, reply) end
	return nil
end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function M.on_window_closed(epoch)
	if active and active.epoch == epoch then retire(active) end
end

--- Test seam: forgets the window.
function M._reset() active = nil end

return M

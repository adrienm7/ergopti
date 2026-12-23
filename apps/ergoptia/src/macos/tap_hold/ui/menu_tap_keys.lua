--- tap_hold/ui/menu_tap_keys.lua

--- ==============================================================================
--- MODULE: Menu Tap Keys
--- DESCRIPTION:
--- Renders the three number-row tap keys in the Shortcuts submenu: one row per
--- key, named by the character the current input source puts on it, followed by
--- its action; a click opens the shared action picker.
---
--- FEATURES & RATIONALE:
--- 1. Live names: each rebuild asks the input source what the key types, and an
---    input-source switch rebuilds the menu (one broker subscription, taken at the
---    first render), so the row never shows a legend the keyboard no longer has.
--- 2. Row data only: the manifest renderer owns the hs.menubar shape.
--- 3. The action picker and the parameter prompt are the keyboard slots' own, so
---    a tap key offers exactly the catalogue a keyboard slot does.
--- ==============================================================================

local M = {}
local ParameterLabel = require("shortcuts.engine.actions.parameter_label")

local i18n              = require("core.i18n.engine.i18n")
local LabelValue = require("core.i18n.engine.label_value")
local Logger            = require("core.logger.engine.logger")
local DeferredWork      = require("core.timing.engine.deferred_work")
local InputSourceBroker = require("layouts.adapters.input_source_broker")
local ActionPicker      = require("shortcuts.ui.action_picker")
local ShortcutUtils     = require("shortcuts.ui.menu.utils")
local KeyboardSlots     = require("layouts.ui.menu.keyboard_slots")
local TapKeys           = require("shortcuts.engine.tap_keys")
local SettingEditors = require("keyboard.engine.setting_editors")
local Bindings          = require("shortcuts.engine.bindings")

local LOG = "menu.tap_keys"

-- The broker subscriber id; one subscription for the process.
local SUBSCRIBER_ID = "menu.tap_keys"

-- The latest menu rebuild function, read by the input-source callback.
local _update_menu = nil
local _subscribed = false
-- What the last rendered rows depend on: the input source and the key names.
local _rendered_signature = nil




-- ==========================================
-- ==========================================
-- ======= 1/ Picker flow ===================
-- ==========================================
-- ==========================================

--- Opens the action picker for one tap key and applies the choice.
--- @param id string
--- @param name string The key's live name, for the picker title.
--- @param ctx table The menu context (gestures, updateMenu).
local function choose_action_for(id, name, ctx)
	local items = KeyboardSlots.build_action_items(ctx.gestures)
	local editor = ShortcutUtils.picker_parameter_fields(ctx.gestures, items, TapKeys.binding_id(id))
	ActionPicker.open({
		title   = name,
		current = TapKeys.get_action(id),
		items   = items,
		send_vocabulary   = editor.send_vocabulary,
		parameter_strings = editor.parameter_strings,
		prompt_choices    = editor.prompt_choices,
		default_count     = editor.default_count,
		vision_choices    = editor.vision_choices,
		language_choices  = editor.language_choices,
		edit_current_label = editor.edit_current_label,
	}, function(action_id, picked)
		if type(action_id) ~= "string" then return end
		local function bind()
			if TapKeys.set_action(id, action_id, ctx.gestures.is_assignable) ~= true then
				Logger.error(LOG, "Tap key edit refused for '%s'.", tostring(id))
				return false
			end
			if Bindings.reconcile_tap_keys() ~= true then
				Logger.error(LOG, "Tap key dispatcher reconciliation refused for '%s'.", tostring(id))
				return false
			end
			if type(ctx.updateMenu) == "function" then ctx.updateMenu() end
			return true
		end
		local spec = ctx.gestures.get_action_parameter_spec(action_id)
		if not spec then return bind() end
		-- Asked after the picker window has closed, unless the picker's editor
		-- collected it, under the binding the key dispatches with, and bound only
		-- once the value is stored.
		return DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
			local committed = ShortcutUtils.prompt_action_parameter(ctx.gestures, TapKeys.binding_id(id), action_id, spec,
				picked, {
					publishes_assignment = true, section = require("settings.engine.keys").KEY.SHORTCUTS_TAP_KEYS, key = id,
					read = function() return TapKeys.get_action(id) end,
					apply = function(on_error, publication_observer)
						if TapKeys.set_action(id, action_id, ctx.gestures.is_assignable, on_error, publication_observer) ~= true then return false end
						return Bindings.reconcile_tap_keys() == true
					end,
					restore = function(previous, on_error, publication_observer)
						if TapKeys.set_action(id, previous, ctx.gestures.is_assignable, on_error, publication_observer) ~= true then return false end
						return Bindings.reconcile_tap_keys() == true
					end,
				}, ctx.commit_program_parameter)
			if committed and type(ctx.updateMenu) == "function" then ctx.updateMenu() end
			return committed
		end, "menu_tap_keys.action_parameter")
	end)
end




-- ==========================================
-- ==========================================
-- ======= 2/ Rows ==========================
-- ==========================================
-- ==========================================

--- Identifies what the rendered menu shows of the input source: its id (the
--- layout submenu ticks it) and the character each tap key types.
--- @return string signature
local function input_source_signature()
	local ok, source_id = pcall(hs.keycodes.currentSourceID)
	local parts = { ok and tostring(source_id) or "?" }
	for _, key in ipairs(TapKeys.keys()) do parts[#parts + 1] = TapKeys.display_name(key.id, i18n) end
	return table.concat(parts, "\0")
end

--- Rebuilds the menu when the input source changes, so the key names follow it.
--- macOS also notifies without a change: the 2026-10-30 field report shows 26
--- notifications in 3.5 min all naming the same layout, and each one rebuilt
--- the whole menu (300 to 650 ms on the main thread). Only a change of what the
--- menu shows asks for a rebuild. Subscribed once; the callback reads the
--- latest rebuild function.
local function watch_input_source()
	if _subscribed then return end
	Logger.start(LOG, "Watching input-source changes for the tap-key names…")
	local ok = InputSourceBroker.subscribe(SUBSCRIBER_ID, function()
		if type(_update_menu) ~= "function" then return end
		if _rendered_signature ~= nil and input_source_signature() == _rendered_signature then
			Logger.debug(LOG, "Input-source notification without a visible change — menu kept.")
			return
		end
		_update_menu()
	end)
	if ok ~= true then
		Logger.error(LOG, "Input-source watch refused — tap-key names refresh on the next menu build only.")
		return
	end
	_subscribed = true
	Logger.success(LOG, "Watching input-source changes for the tap-key names.")
end

--- The list provider for the manifest's "tap_keys" entry.
--- @param ctx table The menu context.
--- @param disabled boolean|nil Whether the rows render greyed out.
--- @return table rows
function M.provide_rows(ctx, disabled)
	local gestures = ctx.gestures
	if type(gestures) ~= "table" or type(gestures.is_assignable) ~= "function"
		or type(gestures.get_action_label) ~= "function" then
		Logger.error(LOG, "The gesture registry is unavailable — the tap keys cannot be listed.")
		return {}
	end
	_update_menu = ctx.updateMenu
	watch_input_source()
	TapKeys.ensure_loaded(gestures.is_assignable)
	_rendered_signature = input_source_signature()
	local rows = {}
	for _, key in ipairs(TapKeys.keys()) do
		local action = TapKeys.get_action(key.id)
		local action_label = action ~= "none" and gestures.get_action_label(action)
			or i18n.get("menu.shortcuts.tap_keys.unassigned")
		action_label = ParameterLabel.for_binding(action_label, gestures, TapKeys.binding_id(key.id), action)
		local name = TapKeys.display_name(key.id, i18n)
		local function pick() choose_action_for(key.id, name, ctx) end
		SettingEditors.offer({ family = "tap_key", id = key.id }, pick)
		rows[#rows + 1] = {
			label    = LabelValue.compose(i18n.get, name, action_label),
			disabled = disabled or nil,
			action   = pick,
		}
	end
	return rows
end

return M

--- shortcuts/ui/script_action_picker.lua

--- ==============================================================================
--- MODULE: Script Chord Action Picker (macOS)
--- DESCRIPTION:
--- Chooses what a script chord runs (AltGr with Enter, Backspace, Delete or
--- Escape), and asks for the parameter the action needs.
--- ==============================================================================

local M = {}

local ActionPicker = require("shortcuts.ui.action_picker")
local DeferredWork = require("core.timing.engine.deferred_work")
local KeyboardSlots = require("layouts.ui.menu.keyboard_slots")
local Logger = require("core.logger.engine.logger")
local ShortcutUtils = require("shortcuts.ui.menu.utils")

local LOG = "menu_shortcuts.script_actions"

--- Opens the shared action picker for one slot, as Windows does and as
--- this driver's keyboard slots and tap keys do. The slot row used to
--- open a submenu holding the whole action catalogue, 840 rows for each
--- of the four slots: 3,368 of the Shortcuts submenu's 3,537 rows, about
--- 30 ms and 4.5 MB of every tray rebuild and as many NSMenu items in
--- every push (2026-11-06 field report, menu_item.shortcuts up to 342 ms).
--- @param ctx table Menu context.
--- @param script_control table The chords' owner.
--- @param slot_id string Script chord slot id.
--- @param slot_label string Localized slot name, the picker's title.
function M.open(ctx, script_control, slot_id, slot_label)
	local gestures, state = ctx.gestures, ctx.state
	local prefix = script_control.SCRIPT_BINDING_PREFIX
	local items = KeyboardSlots.build_action_items(gestures)
	local binding = type(prefix) == "string" and prefix .. slot_id or nil
	local editor = ShortcutUtils.picker_parameter_fields(gestures, items, binding)
	ActionPicker.open({
		title   = slot_label,
		current = state.script_control_shortcuts[slot_id] or "none",
		items   = items,
		send_vocabulary   = editor.send_vocabulary,
		parameter_strings = editor.parameter_strings,
		prompt_choices    = editor.prompt_choices,
		default_count     = editor.default_count,
		vision_choices    = editor.vision_choices,
		language_choices  = editor.language_choices,
		edit_current_label = editor.edit_current_label,
	}, function(a, picked)
		if type(a) ~= "string" then return end
		local function assign()
			if a == "run_program" then ctx.updateMenu(); return true end
			if type(ctx.commit_script_action) ~= "function"
				or ctx.commit_script_action(slot_id, a) ~= true then return false end
			ctx.updateMenu()
			return true
		end

		-- open_url / search_web do nothing without their parameter:
		-- prompting under the PREFIXED binding dispatch reads
		-- (script__<slot>) keeps the configured key from staying
		-- silently inert. Deferred so the modal opens after the
		-- picker has closed; a value its editor collected is stored
		-- without asking.
		local spec = gestures and type(gestures.get_action_parameter_spec) == "function"
			and gestures.get_action_parameter_spec(a) or nil
		if spec then
			if type(prefix) ~= "string" then
				Logger.error(LOG, "The script binding prefix is missing — refusing to "
					.. "store '%s' under a binding key dispatch will not read.", tostring(a))
				return false
			end
			return DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
				local mutation = {
					section = require("settings.engine.keys").KEY.SHORTCUTS_SCRIPT_CONTROL, key = slot_id,
					read = function()
						if type(script_control.get_shortcut_actions) ~= "function" then return nil end
						local actions = script_control.get_shortcut_actions()
						return type(actions) == "table" and (actions[slot_id] or "none") or nil
					end,
					read_menu = function() return state.script_control_shortcuts[slot_id] or "none" end,
					apply = function()
						if type(script_control.set_shortcut_action) ~= "function"
							or script_control.set_shortcut_action(slot_id, a) ~= true then return false end
						state.script_control_shortcuts[slot_id] = a
						return true
					end,
					restore = function(previous)
						state.script_control_shortcuts[slot_id] = previous
						return script_control.set_shortcut_action(slot_id, previous) == true
					end,
				}
				local transaction = ctx.commit_program_parameter
				if ShortcutUtils.prompt_action_parameter(gestures, prefix .. slot_id, a, spec, picked, mutation, transaction) then
					ctx.updateMenu()
				end
			end, "menu_shortcuts.action_parameter")
		end

		return assign()
	end)
end

return M

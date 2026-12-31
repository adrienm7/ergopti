--- gestures/ui/menu/gestures.lua

--- ==============================================================================
--- MODULE: Menu Gestures
--- DESCRIPTION:
--- Orchestrates the gestures submenu interface.
---
--- FEATURES & RATIONALE:
--- 1. Manifest-Driven: Structure (slot groups, separators, action buttons) is
---    read from ``common/menu_manifest.json`` via ``infra/manifest_menu``.
---    Dynamic blocks (slot items) and the scope rows' behavior (scope_restore,
---    scope_clear) are supplied as handlers so runtime state stays in Lua.
--- ==============================================================================

local M = {}

local gestures_mod  = require("gestures.engine")
local Sensitivity = require("gestures.engine.sensitivity")
local Manifest = require("menu.engine.manifest_reader")
local MenuUtils = require("menu.ui.builder.utils")
local dialog        = require("core.ui.engine.dialog_util")
local i18n          = require("core.i18n.engine.i18n")
local WindowTitles  = require("core.ui._generated.window_titles")
local LabelValue = require("core.i18n.engine.label_value")
local ManifestMenu  = require("menu.engine.manifest_menu")
local SettingEditors = require("keyboard.engine.setting_editors")
local ActionPicker  = require("shortcuts.ui.action_picker")
local shortcut_utils = require("shortcuts.ui.menu.utils")
local Logger         = require("core.logger.engine.logger")
local DeferredWork   = require("core.timing.engine.deferred_work")
local ParameterLabel = require("shortcuts.engine.actions.parameter_label")

local LOG = "menu.gestures"
local gesture_toggle_debt = nil





-- ================================
-- ================================
-- ======= 1/ Default State =======
-- ================================
-- ================================

M.DEFAULT_STATE = {
	gestures = gestures_mod.DEFAULT_STATE.gestures
}





-- ====================================
-- ====================================
-- ======= 2/ Menu Construction =======
-- ====================================
-- ====================================

--- Returns the translated label for a gesture slot identifier.
--- Falls back to the raw slot id when the key is missing from the locale file.
--- @param slot string Internal slot id, e.g. ``"tap_3"`` or ``"swipe_2_left"``.
--- @return string
local function slot_label(slot)
	return i18n.get("gesture.slots." .. slot)
end


--- Builds the gestures sub-menu.
--- @param ctx table Context containing state, updateMenu, save_prefs, etc.
--- @return table|nil The menu definition table.
function M.build(ctx)
	local receive = ManifestMenu.group_receiver("top_level", "gestures")
	if not receive then return nil end
	local gestures = ctx.gestures
	if not gestures then return nil end

	local state  = ctx.state
	local paused = ctx.paused

	--- Applies one exact gesture lifecycle edge and restores the previously
	--- committed posture when the edge mutates native state before refusing.
	--- @param enabled boolean Desired feature posture.
	--- @param previous boolean Previously published posture.
	--- @return boolean committed
	local function apply_gesture_posture(enabled, label)
		-- No `and … or`: a missing `enable_all` must be refused, never become `disable_all`.
		local lifecycle
		if enabled then lifecycle = gestures.enable_all else lifecycle = gestures.disable_all end
		if type(lifecycle) ~= "function" then
			Logger.error(LOG, "Gesture toggle refused because its lifecycle contract is incomplete.")
			return false
		end
		local apply_ok, result_or_err = xpcall(lifecycle, debug.traceback)
		if apply_ok and result_or_err == true then return true end
		Logger.error(LOG, "Gesture runtime %s did not commit: %s.",
			tostring(label), tostring(result_or_err))
		return false
	end

	local function commit_gestures_runtime(enabled, previous)
		if apply_gesture_posture(enabled, "toggle") == true then return true end
		if apply_gesture_posture(previous, "rollback") ~= true then
			gesture_toggle_debt = { restore_enabled = previous }
		end
		return false
	end

	local function settle_gesture_toggle_debt()
		local debt = gesture_toggle_debt
		if not debt then return true end
		if apply_gesture_posture(debt.restore_enabled, "rollback retry") ~= true then
			return false
		end
		if gesture_toggle_debt == debt then gesture_toggle_debt = nil end
		return true
	end

	--- Applies one per-slot value and rolls it back if persistence refuses.
	--- @param getter_name string Runtime getter name.
	--- @param setter_name string Runtime setter name.
	--- @param slot string Gesture slot identifier.
	--- @param value any Desired runtime value.
	--- @param label string Diagnostic setting label.
	--- @return boolean committed
	local function commit_gesture_row_value(getter_name, setter_name, slot, value, label)
		local getter = gestures[getter_name]
		local setter = gestures[setter_name]
		if type(getter) ~= "function" or type(setter) ~= "function" then
			Logger.error(LOG, "Gesture %s mutation refused because its runtime contract is incomplete.",
				tostring(label))
			return false
		end

		local read_ok, previous = xpcall(getter, debug.traceback, slot)
		if not read_ok or previous == nil then
			Logger.error(LOG, "Gesture %s posture could not be read for '%s': %s.",
				tostring(label), tostring(slot), tostring(previous))
			return false
		end

		local click_change
		if setter_name == "set_action" and previous ~= value then
			if type(gestures.begin_click_binding_change) ~= "function"
				or type(gestures.finish_click_binding_change) ~= "function" then return false end
			click_change = gestures.begin_click_binding_change(slot, previous)
			if not click_change then return false end
		end
		local function restore_previous()
			local rollback_ok, rollback_result = xpcall(setter, debug.traceback, slot, previous, click_change ~= nil)
			-- A setter can throw after changing its state (for example while logging).
			-- Release the binding only after observing restoration, before logging.
			local observed, current = xpcall(getter, debug.traceback, slot)
			if click_change and observed and current == previous then
				gestures.finish_click_binding_change(click_change, false)
			end
			if not rollback_ok or rollback_result ~= true or not observed or current ~= previous then
				Logger.error(LOG, "Gesture %s rollback did not commit for '%s': %s.",
					tostring(label), tostring(slot), tostring(rollback_result))
			end
		end
		local apply_ok, apply_result = xpcall(setter, debug.traceback, slot, value, click_change ~= nil)
		if not apply_ok or apply_result ~= true then
			restore_previous()
			Logger.error(LOG, "Gesture %s mutation did not commit for '%s': %s.",
				tostring(label), tostring(slot), tostring(apply_result))
			return false
		end

		local save_ok, save_result = xpcall(ctx.save_prefs, debug.traceback)
		if not save_ok or save_result ~= true then
			restore_previous()
			Logger.error(LOG, "Gesture %s preference publication did not commit for '%s': %s.",
				tostring(label), tostring(slot), tostring(save_result))
			return false
		end

		if click_change and gestures.finish_click_binding_change(click_change, true) ~= true then
			Logger.error(LOG, "Gesture click cleanup remains pending for %s.", slot)
		end
		ctx.updateMenu()
		return true
	end

	--- The category switch: the gestures submenu's first row (the manifest's
	--- gestures_toggle). It used to be the parent row's action, which AppKit
	--- never sends for an item that opens a submenu, so Gestures could not be
	--- switched on from the menu bar at all.
	---
	--- While the script is paused the switch records the user's choice and the
	--- gesture runtime applies it on resume (EDD-1: a pause stops typing, not
	--- configuration). The engine fires only when the feature flag is on AND
	--- ScriptControl suspension is off, so the paused path goes through
	--- gestures.set_enabled_under_suspension(), which never starts the runtime:
	--- resume() does, from the flag this switch wrote.
	--- @return boolean|nil committed
	local function toggle_gestures()
		local under_pause = paused == true
			or (type(gestures.is_suspended) == "function" and gestures.is_suspended() == true)
		if under_pause and type(gestures.set_enabled_under_suspension) ~= "function" then
			Logger.error(LOG, "Gestures switch refused: the pause contract is incomplete.")
			return false
		end
		local function apply(enabled, label)
			if not under_pause then return apply_gesture_posture(enabled, label) end
			local apply_ok, result_or_err = xpcall(
				gestures.set_enabled_under_suspension, debug.traceback, enabled)
			if apply_ok and result_or_err == true then return true end
			Logger.error(LOG, "Gesture switch under pause %s did not commit: %s.",
				tostring(label), tostring(result_or_err))
			return false
		end
		if settle_gesture_toggle_debt() ~= true then return false end
		local previous = state.gestures == true
		local desired = not previous
		if desired then
			-- Show warning when activating gestures
			local warnMsg = i18n.get("dialog.gestures.warning_msg")
			local res = dialog.block_alert(i18n.get("dialog.gestures.warning_title"), warnMsg, i18n.get("button.activate"), i18n.get("button.cancel"), "warning")
			if res ~= i18n.get("button.activate") then return end
		end
		if under_pause then
			if apply(desired, "toggle") ~= true then
				if apply(previous, "rollback") ~= true then
					Logger.error(LOG, "Gesture switch under pause left its previous posture unrestored.")
				end
				return false
			end
		elseif commit_gestures_runtime(desired, previous) ~= true then
			return false
		end
		state.gestures = desired
		local save_ok, save_result = xpcall(ctx.save_prefs, debug.traceback)
		if not save_ok or save_result ~= true then
			state.gestures = previous
			if apply(previous, "preference rollback") ~= true and not under_pause then
				gesture_toggle_debt = { restore_enabled = previous }
			end
			Logger.error(LOG, "Gesture preference publication did not commit: %s.",
				tostring(save_result))
			return false
		end
		ctx.notify_feature(i18n.get("menu.gestures.notify_title"), state.gestures)
		ctx.updateMenu()
		return true
	end




	-- =================================
	-- ===== 2.1) Helper Functions =====
	-- =================================

	--- Builds the ordered item list for the shared picker from the SG names.
	--- Each entry is either a heading ({type="heading", level, text}) or an action
	--- ({type="action", id, label}); the number of leading "#" on a header encodes
	--- its level (h1/h2/…) so the picker can render a foldable hierarchy + TOC.
	--- Separators and the "none" sentinel (the picker injects its own disabled row)
	--- are dropped.
	--- @param names table Ordered list of action names and sentinels.
	--- @return table items Array of heading/action tables.
	local function build_items(names)
		local items = {}
		if type(names) == "table" then
			for _, aname in ipairs(names) do
				if aname == "-" or aname == "--" or aname == "none" then
					-- skip separators + the none sentinel (the picker adds its own)
				elseif aname:sub(1, 1) == "#" then
					local hashes = aname:match("^#+")
					table.insert(items, { type = "heading", level = #hashes, text = aname:sub(#hashes + 1) })
				else
					local lbl = type(gestures.get_action_label) == "function"
						and gestures.get_action_label(aname) or aname
					table.insert(items, { type = "action", id = aname, label = lbl })
				end
			end
		end
		return items
	end

	--- Opens the shared webview picker to pick an action for a gesture slot.
	--- Applies the chosen action, saves prefs, and handles conflict dialogs.
	--- @param slot string The internal slot identifier.
	--- @param names table Ordered names list from get_sg_names().
	--- @param current string|nil Currently assigned action name.
	local function open_action_chooser(slot, names, current)
		local items = build_items(names)
		local editor = shortcut_utils.picker_parameter_fields(gestures, items, slot)
		local function show_conflict(conflict)
			if type(conflict) ~= "table" then return end
			return require("gestures.ui.conflict_notice").show(conflict)
		end
		ActionPicker.open({
			title   = slot_label(slot),
			current = current or "none",
			items   = items,
			send_vocabulary   = editor.send_vocabulary,
			parameter_strings = editor.parameter_strings,
			prompt_choices    = editor.prompt_choices,
			default_count     = editor.default_count,
			vision_choices    = editor.vision_choices,
			edit_current_label = editor.edit_current_label,
		}, function(a, picked)
			local function apply_action()
				if not commit_gesture_row_value("get_action", "set_action", slot, a, "action") then return false end
				local conflict = type(gestures.on_action_changed) == "function" and gestures.on_action_changed(slot, a) or nil
				ctx.updateMenu()
				return conflict
			end
			local spec = type(gestures.get_action_parameter_spec) == "function" and gestures.get_action_parameter_spec(a) or nil
			if spec then
				return DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
					local click_change
					local called, committed = xpcall(shortcut_utils.prompt_action_parameter, debug.traceback,
						gestures, slot, a, spec, picked, {
						section = "gestures", key = slot,
						read = function() return gestures.get_action(slot) end,
						apply = function()
							local previous = gestures.get_action(slot)
							if previous ~= a then
								click_change = gestures.begin_click_binding_change(slot, previous)
								if not click_change then return false end
							end
							return gestures.set_action(slot, a, click_change ~= nil) == true
						end,
						restore = function(previous) return gestures.set_action(slot, previous, click_change ~= nil) == true end,
						recovery_settled = function()
							if not click_change then return true end
							if gestures.finish_click_binding_change(click_change, false) ~= true then return false end
							click_change = nil
							return true
						end,
					}, ctx.commit_program_parameter)
					if click_change and called and committed == true then
						if gestures.finish_click_binding_change(click_change, true) ~= true then
							Logger.error(LOG, "Gesture click cleanup remains pending for %s.", slot)
						end
						click_change = nil
					end
					if not called then Logger.error(LOG, "Gesture parameter transaction raised: %s.", tostring(committed)) end
					if called and committed then
						local conflict = type(gestures.on_action_changed) == "function" and gestures.on_action_changed(slot, a) or nil
						ctx.updateMenu()
						show_conflict(conflict)
					end
				end, "menu_gestures.action_parameter")
			end
			local conflict = apply_action()
			if conflict == false then return false end
			show_conflict(conflict)
		end)
	end

	--- Generates a menu item for a specific gesture slot.
	--- @param slot string The internal slot identifier.
	--- @return table The slot menu definition.
	local function slotItem(slot)
		local current     = type(gestures.get_action) == "function" and gestures.get_action(slot) or nil
		local currentMode = type(gestures.get_mode) == "function" and gestures.get_mode(slot) or "x1"
		-- A swipe's step and its manifest default; a tap has neither.
		local currentSens = type(gestures.get_sensitivity) == "function" and gestures.get_sensitivity(slot) or nil
		local defaultSens = slot:match("^swipe_") and Manifest.default_for("gestures.sensitivities." .. slot) or nil

		local slotLbl   = slot_label(slot)
		local actionLbl = type(gestures.get_action_label) == "function" and gestures.get_action_label(current)
			or (current or "none")
		local parameter = type(gestures.get_action_parameter) == "function" and gestures.get_action_parameter(slot, current) or ""
		if type(gestures.get_action_parameter_spec) ~= "function"
			or gestures.get_action_parameter_spec(current) ~= "program" then
			actionLbl = ParameterLabel.for_spec(actionLbl, type(gestures.get_action_parameter_spec) == "function"
				and gestures.get_action_parameter_spec(current) or nil, parameter)
		end

		-- The picker's names are read when it opens: building them for every slot
		-- on every rebuild translated the whole catalogue once per slot.
		local function names()
			return type(gestures.get_sg_names) == "function" and gestures.get_sg_names() or gestures.SG_NAMES
		end

		-- A slot whose macOS gesture is on is grayed with a short suffix and the
		-- engine holds it back (never a double action); the Infos dialog says
		-- where to turn the macOS gesture off. The row stays short on purpose.
		local system_state = type(gestures.system_slot_state) == "function"
			and gestures.system_slot_state(slot) or "free"
		local held_suffix = (system_state == "taken" and i18n.get("menu.gestures.slot_taken_by_macos"))
			or (system_state == "unverified" and i18n.get("menu.gestures.slot_unverified_macos"))
			or nil
		local rowLabel = LabelValue.compose(i18n.get, slotLbl, actionLbl)
			.. (held_suffix and (" — " .. held_suffix) or "")
		local rowDisabled = not state.gestures or held_suffix ~= nil or nil

		-- Provider data from here down: `label` / `action` / `items`, which the
		-- renderer materializes. These rows used to be built in this driver's own
		-- dialect and translated one by one on the way out, so the tree was still
		-- assembled here and every row of it counted as built outside the renderer.
		local modeSubmenu
		if slot:match("swipe") then
			modeSubmenu = ManifestMenu.template_rows("gesture_slot_mode_commands", {
				[require("settings._generated.keys").COMMAND.GESTURE_MODE_SINGLE] = function()
					return commit_gesture_row_value("get_mode", "set_mode", slot, "x1", "mode")
				end,
				[require("settings._generated.keys").COMMAND.GESTURE_MODE_INCREMENTAL] = function()
					return commit_gesture_row_value("get_mode", "set_mode", slot, "incremental", "mode")
				end,
			}, {
				["gesture_mode_is_single"] = function() return currentMode == "x1" end,
				["gesture_mode_is_incremental"] = function() return currentMode == "incremental" end,
			})
		end

		local sensSubmenu = {}
		if slot:match("swipe") then
			sensSubmenu = ManifestMenu.template_rows("gesture_sensitivity_head")
			if not sensSubmenu then return nil end
		end
		local sensitivities = Sensitivity.options()
		for _, s in ipairs(sensitivities) do
			local label = string.format("%.1f", s)
			if s == defaultSens then label = label .. " " .. i18n.get("menu.gestures.default_sensitivity") end

			table.insert(sensSubmenu, {
				label = label,
				checked = (currentSens == s) or nil,
				action = function()
					return commit_gesture_row_value(
						"get_sensitivity", "set_sensitivity", slot, s, "sensitivity")
				end
			})
		end

		local mode_display = currentMode == "incremental"
			and i18n.get("menu.gestures.mode_incremental")
			or  i18n.get("menu.gestures.mode_single")

		local function pick() open_action_chooser(slot, names(), current) end
		SettingEditors.offer({ family = "gesture", slot = slot }, pick)
		local slot_commands = {
			[require("settings._generated.keys").COMMAND.GESTURE_SLOT_CHANGE_ACTION] = function()
				-- A refused schedule is reported; an accepted one only opens the
				-- picker later, so it is not a publication receipt.
				if DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"),
					pick, "menu_gestures.action_chooser") ~= true then return false end
			end,
		}
		local slot_getters = {
			["gesture_slot_choice_ready"] = function() return state.gestures == true end,
			["gesture_mode_current_label"] = function() return mode_display end,
			["gesture_sensitivity_current_label"] = function() return currentSens and string.format("%.1f", currentSens) or "" end,
			["gesture_mode_incremental_ready"] = function() return currentMode == "incremental" end,
		}

		-- Swipe slots expose an action-picker entry + mode + sensitivity in a sub-menu.
		if slot:match("swipe") then
			local swipeSubmenu = ManifestMenu.template_rows("gesture_swipe_slot_menu", slot_commands, slot_getters, {
				["gesture_mode_options"] = modeSubmenu,
				["gesture_sensitivity_options"] = sensSubmenu,
			})
			if not swipeSubmenu then return nil end
			return {
				label    = rowLabel,
				disabled = rowDisabled,
				items    = swipeSubmenu,
			}
		end

		-- Tap slots: only the action matters, open the chooser directly.
		local change_action_rows = ManifestMenu.template_rows("gesture_change_action", slot_commands, slot_getters)
		if not change_action_rows then return nil end
		return {
			label    = rowLabel,
			disabled = rowDisabled,
			items    = change_action_rows,
		}
	end

	-- Dynamic handlers — each appends its items to the list it receives.

	-- `command` since 2026-08-07: the renderer builds the row and its label from
	-- the declaration, so this supplies only what the click does.
	--- A pause does not refuse it: a pause stops typing, not configuration (EDD-1).
	local function apply_scope(mode)
		if type(ctx.apply_gesture_scope) ~= "function" then return false end
		if gesture_toggle_debt ~= nil then
			Logger.warn(LOG, "Gesture scope refused while the previous toggle rollback remains pending.")
			return false
		end
		return ctx.apply_gesture_scope(mode) == true
	end
	local function cmd_scope_clear() return apply_scope("clear") end

	--- The slots the recommended defaults just assigned that macOS still
	--- takes: the restore never touches the macOS settings, so such a slot
	--- stays grayed and never fires until the user turns the macOS gesture off.
	--- @return boolean claimed
	local function recommended_slot_claimed()
		if type(gestures.system_slot_state) ~= "function" then return false end
		for slot in pairs(gestures.RECOMMENDED_GESTURES or {}) do
			local action = gestures.get_action(slot)
			if action ~= nil and action ~= "none" and gestures.system_slot_state(slot) ~= "free" then
				return true
			end
		end
		return false
	end

	--- Restores the recommended assignments, then shows the Trackpad settings
	--- dialog when macOS still takes one of them (field report 2026-11-05: the
	--- restore said nothing, and the restored slot stayed grayed).
	--- @return boolean committed
	local function cmd_scope_restore()
		if apply_scope("recommended") ~= true then return false end
		if not recommended_slot_claimed() then return true end
		DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
			local settings = i18n.get("menu.gestures.open_settings")
			local clicked = dialog.block_alert(i18n.get("menu.gestures.notify_title"),
				i18n.get("menu.gestures.recommended_reason_macos"), settings, i18n.get("button.ok"), "informational")
			if clicked == settings and gestures.open_system_gestures() ~= true then
				Logger.error(LOG, "Trackpad settings could not open after the recommended restore.")
			end
		end, "menu_gestures.recommended_claimed")
		return true
	end

	--- Shows the recommended-defaults rule and the macOS reason behind the
	--- menu's « Infos… » row: several sentences do not fit a menu row.
	--- The text tells to turn macOS gestures off in Trackpad settings, so the
	--- alert offers the system gesture settings row's own command
	--- beside OK, the default. Windows offers its auto-configure and tutorial
	--- rows there instead; macOS has neither, since it reads the trackpad itself.
	--- @return boolean shown
	local function cmd_recommended_info()
		local settings = i18n.get("menu.gestures.system_settings")
		local clicked = dialog.block_alert(WindowTitles.compose(i18n.get("menu.gestures.info_title_macos")),
			i18n.get("menu.gestures.recommended_note") .. "\n\n"
				.. i18n.get("menu.gestures.recommended_reason_macos") .. "\n\n"
				.. i18n.get("menu.gestures.recommended_reason_macos_two_fingers"),
			i18n.get("button.ok"), settings, "informational")
		if clicked == settings and gestures.open_system_gestures() ~= true then
			Logger.error(LOG, "Trackpad settings could not open from the gesture info dialog.")
		end
		return true
	end

	-- Build a slot group from the manifest gesture_slots table.
	-- One provider per finger count. The slot ids come from the manifest's own
	-- `gesture_slots` table, so these rows were already manifest DATA appended by
	-- hand — the shared renderer materializes them now.
	local function slots_provider(finger_count)
		return function()
			local root = ManifestMenu.get_root()
			local slots = (type(root) == "table"
				and type(root.gesture_slots) == "table"
				and root.gesture_slots[tostring(finger_count)]) or {}
			local rows = {}
			for _, slot_id in ipairs(slots) do
				rows[#rows + 1] = slotItem(slot_id)
			end
			return rows
		end
	end

	local dyn_handlers = {
	}

	local providers = {
		gestures_accessibility = require("menu.ui.builder.accessibility_rows").provider("gestures_menu", "gestures_accessibility"),
		["system_gesture_status"] = function()
			local conflicts = gestures.system_gesture_conflicts()
			local rows = {}
			for _, conflict in ipairs(conflicts) do
				rows[#rows + 1] = { label = conflict.label, action = gestures.open_system_gestures }
			end
			local pinch = gestures.system_pinch_enabled()
			local open_settings = gestures.open_system_gestures
			local children = ManifestMenu.template_rows("gesture_system_macos_children", {
				[require("settings._generated.keys").COMMAND.GESTURE_SYSTEM_OPEN_ENABLED_PINCH] = function(...) return open_settings(...) end,
				[require("settings._generated.keys").COMMAND.GESTURE_SYSTEM_OPEN_DISABLED_PINCH] = function(...) return open_settings(...) end,
				[require("settings._generated.keys").COMMAND.GESTURE_SYSTEM_OPEN_UNKNOWN_PINCH] = function(...) return open_settings(...) end,
				[require("settings._generated.keys").COMMAND.GESTURE_SYSTEM_REFRESH] = function()
					return gestures.refresh_system_gestures(ctx.updateMenu)
				end,
			}, {
				["gesture_system_pinch_is_enabled"] = function() return pinch ~= nil and not not pinch end,
				["gesture_system_pinch_is_disabled"] = function() return pinch ~= nil and not pinch end,
				["gesture_system_pinch_is_unknown"] = function() return pinch == nil end,
			}, {
				["gesture_system_cached_conflicts"] = function() return rows end,
			})
			if type(children) ~= "table" then return {} end
			local status = ManifestMenu.template_rows("gesture_system_status_macos_frame", {}, {
				["gesture_system_is_clear"] = function() return #conflicts == 0 end,
				["gesture_system_has_conflicts"] = function() return #conflicts > 0 end,
				["gesture_system_conflict_count"] = function() return tostring(#conflicts) end,
			}, {
				["gesture_system_clear_children"] = function() return children end,
				["gesture_system_conflict_children"] = function() return children end,
			})
			if type(status) ~= "table" or #status ~= 1 then return {} end
			return status
		end,
		["gesture_slots_2"] = slots_provider(2),
		["gesture_slots_3"] = slots_provider(3),
		["gesture_slots_4"] = slots_provider(4),
		["gesture_slots_5"] = slots_provider(5),
	}

	-- A macOS gesture turned on or off since the last read grays or restores its
	-- slot: the recheck asks for the next build.
	if type(gestures.set_system_gestures_listener) == "function" and type(ctx.updateMenu) == "function" then
		gestures.set_system_gestures_listener(ctx.updateMenu)
	end

	local render_ctx = {}
	for key, value in pairs(ctx or {}) do render_ctx[key] = value end
	render_ctx.state_getters = {
		-- The switch's tick answers the stored preference. While paused the
		-- switch records it and the runtime applies it on resume.
		gestures_enabled = function() return state.gestures == true end,
	}

	-- The scope's restore and clear are `command` rows of the first group: the
	-- renderer builds them from the declaration, right after the switch, and
	-- this driver registers only the behavior.
	render_ctx.commands = {}
	render_ctx.commands[require("settings._generated.keys").COMMAND.GESTURES_TOGGLE] = toggle_gestures
	render_ctx.commands[require("settings._generated.keys").COMMAND.SCOPE_RESTORE] = cmd_scope_restore
	render_ctx.commands[require("settings._generated.keys").COMMAND.SCOPE_CLEAR] = cmd_scope_clear
	render_ctx.commands[require("settings._generated.keys").COMMAND.SYSTEM_GESTURE_SETTINGS] = gestures.open_system_gestures
	render_ctx.commands[require("settings._generated.keys").COMMAND.GESTURE_RECOMMENDED_INFO] = cmd_recommended_info

	local gm = ManifestMenu.build("gestures_menu", "Gestures", dyn_handlers, nil, render_ctx, providers)
	local item = receive(gm, { gestures_enabled = function() return state.gestures or nil end })
	-- A pause does not gray the parent: a pause stops typing, not configuration
	-- (EDD-1, maintainer decision 2026-11-12).
	return require("menu.ui.builder.accessibility_rows").decorate(item)
end

return M

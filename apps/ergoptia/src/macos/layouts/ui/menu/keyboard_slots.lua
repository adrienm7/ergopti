--- layouts/ui/menu/keyboard_slots.lua

--- ==============================================================================
--- MODULE: Menu Keyboard Slots
--- DESCRIPTION:
--- Renders the configurable keyboard-shortcut groups in the Shortcuts submenu:
--- one submenu per modifier group, opening with the group's restore and clear,
--- then listing every slot the user has assigned, plus a row that offers the
--- unassigned ones.
---
--- The module underneath (shortcuts/engine/keyboard_shortcuts.lua) has always
--- bound, persisted and released these shortcuts; what it never had was a way to
--- create one. Its whole configuration surface — get_action, get_slot_label,
--- get_assignments — had zero readers, and its only writer was a reset routine
--- clearing settings that could not exist. This file is the missing half.
---
--- FEATURES & RATIONALE:
--- 1. Two pickers, not one dialog: choosing WHICH chord and choosing WHAT it does
---    are separate questions, and the shared webview picker already answers both
---    shapes. Adding a binding asks for the chord first because that is the choice
---    the user arrives with.
--- 2. Assigned rows only: the group lists what is bound, not the 40 slots that
---    could be. A submenu of forty mostly-empty rows is a list nobody reads.
--- 3. Unbinding is picking "none": the action picker injects its own disabled row,
---    so removal needs no separate affordance and cannot drift from assignment.
--- ==============================================================================

local M = {}
local ParameterLabel = require("shortcuts.engine.actions.parameter_label")

local hs           = hs
local i18n         = require("core.i18n.engine.i18n")
local LabelValue = require("core.i18n.engine.label_value")
local Logger       = require("core.logger.engine.logger")
local DeferredWork = require("core.timing.engine.deferred_work")
local ActionPicker = require("shortcuts.ui.action_picker")
local ShortcutUtils = require("shortcuts.ui.menu.utils")
local KbShortcuts  = require("shortcuts.engine")
local InputSourceConflict = require("shortcuts.engine.input_source_conflict")
local ManifestMenu = require("menu.engine.manifest_menu")
local SettingEditors = require("keyboard.engine.setting_editors")
local Labels       = require("menu.engine.labels")
local ShellRunner  = require("core.process.adapters.shell_runner")
local dialog       = require("core.ui.engine.dialog_util")

local LOG = "menu.keyboard_slots"

-- The picker's own sentinel for "no action". Declared once because the add-flow
-- and the edit-flow both have to recognise it, and a second spelling would make
-- one of them silently bind an action literally named "none".
local NONE_ID = "none"




-- ==========================================
-- ==========================================
-- ======= 1/ Picker Item Building ==========
-- ==========================================
-- ==========================================

--- Builds the picker item list of the actions a slot may be given.
--- Reuses the gesture registry's ordered names so the keyboard slots and the
--- gesture slots offer exactly the same catalogue, in the same order.
--- @param gestures table The gestures module from the menu context.
--- @return table items Array of heading/action tables for the shared picker.
local function build_action_items(gestures)
	local items = {}
	local names = type(gestures) == "table" and type(gestures.get_sg_names) == "function"
		and gestures.get_sg_names() or nil
	if type(names) ~= "table" then
		Logger.error(LOG, "The gesture registry offered no action names — the picker would be empty.")
		return items
	end

	for _, name in ipairs(names) do
		if name == "-" or name == "--" or name == NONE_ID then
			-- Separators and the none sentinel are the picker's own to draw
		elseif name:sub(1, 1) == "#" then
			local hashes = name:match("^#+")
			items[#items + 1] = { type = "heading", level = #hashes, text = name:sub(#hashes + 1) }
		else
			local label = type(gestures.get_action_label) == "function" and gestures.get_action_label(name) or name
			items[#items + 1] = { type = "action", id = name, label = label }
		end
	end
	return items
end

-- The tap-key rows (tap_hold/ui/menu_tap_keys.lua) offer the same catalogue.
M.build_action_items = build_action_items

--- Builds the picker item list of the slots a group can still offer.
--- Already-assigned slots are excluded: this list answers "which chord shall I
--- add", and offering a bound one would silently overwrite it from a row that
--- looked like a fresh binding.
--- @param prefix string The group's slot prefix.
--- @return table items
local function build_free_slot_items(prefix)
	local taken = {}
	for _, slot in ipairs(KbShortcuts.assigned_keyboard_slots(prefix)) do taken[slot.id] = true end

	local items = {}
	for _, slot in ipairs(KbShortcuts.available_keyboard_slots(prefix)) do
		if not taken[slot.id] then
			items[#items + 1] = { type = "action", id = slot.id, label = KbShortcuts.get_keyboard_slot_label(slot.id) }
		end
	end
	return items
end




-- ==========================================
-- ==========================================
-- ======= 2/ Picker Flows ==================
-- ==========================================
-- ==========================================

--- Warns, with a button to the fix, when macOS's own input-source shortcut
--- still owns the chord just bound: the system takes the press first, so the
--- slot would never fire and nothing would say why.
--- @param slot_id string
function M.warn_if_input_source_conflict(slot_id)
	local mods, key = KbShortcuts.get_keyboard_slot_chord(slot_id)
	if not mods then return false end
	return InputSourceConflict.check(mods, key, function(ids)
		if #ids == 0 then return end
		Logger.warn(LOG, "Slot '%s' is also macOS's input-source shortcut (symbolic hotkey %s) — it will not fire.",
			slot_id, table.concat(ids, ", "))
		DeferredWork.after(require("core.timing.engine.timings").sec("ui", "slot_conflict_notice_delay_ms"), function()
			local open_label = i18n.get("button.open_settings")
			local ok, clicked = pcall(dialog.block_alert,
				i18n.get("dialog.keyboard_shortcut.input_source_conflict_title"),
				string.format(i18n.get("dialog.keyboard_shortcut.input_source_conflict_body"),
					KbShortcuts.get_keyboard_slot_label(slot_id)),
				open_label, i18n.get("button.ok"), "warning")
			if not ok then
				Logger.error(LOG, "Input-source conflict dialog raised: %s.", tostring(clicked))
			elseif clicked == open_label then
				ShellRunner.open(InputSourceConflict.SETTINGS_URL)
			end
		end, "menu_keyboard_slots.input_source_conflict")
	end)
end

--- Opens the action picker for one slot and applies the choice.
--- @param slot_id string
--- @param ctx table The menu context (needs gestures and updateMenu).
local function choose_action_for(slot_id, ctx)
	local items = build_action_items(ctx.gestures)
	local editor = ShortcutUtils.picker_parameter_fields(ctx.gestures, items,
		KbShortcuts.keyboard_binding_id(slot_id))
	ActionPicker.open({
		presentation_id = "keyboard_slot_action",
		presentation_suffix = KbShortcuts.get_keyboard_slot_label(slot_id),
		current = KbShortcuts.get_keyboard_action(slot_id),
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
			if KbShortcuts.set_keyboard_action(slot_id, action_id) ~= true then
				Logger.error(LOG, "Keyboard shortcut edit refused for slot '%s'.", tostring(slot_id))
				return false
			end
			if type(ctx.updateMenu) == "function" then ctx.updateMenu() end
			if action_id ~= NONE_ID then M.warn_if_input_source_conflict(slot_id) end
			return true
		end
		-- An action with a parameter (wrap_selection's pair, open_url's link) does
		-- nothing without it: ask first, under the binding the slot dispatches
		-- with, and bind only a configured action; a value the picker's editor
		-- collected is stored without asking. Deferred so the prompt opens after
		-- the picker window has closed.
		local gestures = ctx.gestures
		local spec = type(gestures) == "table" and type(gestures.get_action_parameter_spec) == "function"
			and gestures.get_action_parameter_spec(action_id) or nil
		if not spec then return bind() end
		return DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
			local committed = ShortcutUtils.prompt_action_parameter(gestures,
				KbShortcuts.keyboard_binding_id(slot_id), action_id, spec, picked, {
					publishes_assignment = true, section = require("settings.engine.keys").KEY.SHORTCUTS_KEYBOARD, key = slot_id,
					read = function() return KbShortcuts.get_keyboard_action(slot_id) end,
					apply = function(on_error, publication_observer) return KbShortcuts.set_keyboard_action(slot_id, action_id, on_error, publication_observer) == true end,
					restore = function(previous, on_error, publication_observer) return KbShortcuts.set_keyboard_action(slot_id, previous, on_error, publication_observer) == true end,
				}, ctx.commit_program_parameter)
			if committed then
				if type(ctx.updateMenu) == "function" then ctx.updateMenu() end
				M.warn_if_input_source_conflict(slot_id)
			end
			return committed
		end, "menu_keyboard_slots.action_parameter")
	end)
end

--- Opens the slot picker for a group, then the action picker for what was picked.
--- @param prefix string
--- @param ctx table
local function add_binding_to(prefix, ctx)
	local items = build_free_slot_items(prefix)
	if #items == 0 then
		Logger.warn(LOG, "Every slot of '%s' is already assigned — nothing to offer.", prefix)
		return
	end

	ActionPicker.open({
		presentation_id = "keyboard_slot_selection",
		current = NONE_ID,
		items   = items,
	}, function(slot_id)
		if type(slot_id) ~= "string" or slot_id == NONE_ID then return end
		-- The second picker is opened on the next tick: the shared webview needs
		-- the first window torn down before it will build another, and chaining
		-- them synchronously leaves the user staring at nothing.
		return DeferredWork.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"),
			function() choose_action_for(slot_id, ctx) end,
			"menu_keyboard_slots.action_picker")
	end)
end




-- ==========================================
-- ==========================================
-- ======= 3/ Group Rendering ===============
-- ==========================================
-- ==========================================

--- Builds the row data for one group.
--- Returns DATA, not menu rows: the manifest renderer owns the hs.menubar shape,
--- so a change to how a row is drawn happens in one file rather than in every
--- module that produces one.
--- @param group table An entry of KbShortcuts.SLOT_GROUPS.
--- @param ctx table
--- @param disabled boolean|nil Whether the rows should render greyed out.
--- @param fixed_rows table|nil The driver's built-in shortcuts on this modifier,
---     drawn first so one submenu holds every shortcut of that modifier.
--- @return table|nil rows
--- @return integer|nil assigned How many of the group's slots run an action.
local function build_group_rows(group, ctx, disabled, fixed_rows)
	local fixed = type(fixed_rows) == "table" and fixed_rows or {}
	local assigned = {}
	local gestures = ctx.gestures

	local function add_for(prefix)
		return function() return group.prefix == prefix end
	end
	local getters = {
		keyboard_group_has_scope = function() return true end,
		keyboard_group_has_fixed = function() return #fixed > 0 end,
		keyboard_group_ready = function() return not disabled end,
		keyboard_group_add_option = add_for("alt_"),
		keyboard_group_add_ctrl = add_for("secondary_"),
		keyboard_group_add_ctrl_shift = add_for("secondary_shift_"),
		keyboard_group_add_cmd = add_for("primary_"),
		keyboard_group_add_cmd_shift = add_for("primary_shift_"),
		keyboard_group_add_cmd_ctrl = add_for("primary_secondary_"),
		-- The {1} of the Add row's template: the group's modifiers by name.
		keyboard_group_add_caption = function() return KbShortcuts.get_keyboard_group_modifiers_label(group) end,
	}
	-- The renderer refuses a greyed row's action, this one's included.
	local function add_action() return add_binding_to(group.prefix, ctx) end
	-- The group's restore and clear: the Shortcuts scope narrowed to its slots.
	local function apply_scope(mode)
		if not getters.keyboard_group_ready() or type(ctx.apply_keyboard_group_scope) ~= "function" then
			return false
		end
		return ctx.apply_keyboard_group_scope(group.prefix, mode) == true
	end
	local function restore_action() return apply_scope("recommended") end
	local function clear_action() return apply_scope("clear") end
	local function fixed_provider() return fixed end
	local function assigned_provider() return assigned end
	-- Admit the entire declared frame before querying the genuine assignment and
	-- parameter owners. Empty assigned data exercises the same renderer policy.
	local admission = ManifestMenu.template_rows("keyboard_group_frame", {
		keyboard_group_add = add_action,
		scope_restore = restore_action,
		scope_clear = clear_action,
	}, getters, {
		keyboard_group_fixed_rows = fixed_provider,
		keyboard_group_assigned_rows = assigned_provider,
	})
	-- The scope group (restore, clear, separator) and the Add row belong to
	-- every group.
	local scope_count = 3
	local fixed_count = scope_count + #fixed + (#fixed > 0 and 1 or 0) + 1
	if type(admission) ~= "table" or #admission ~= fixed_count then
		Logger.error(LOG, "Declared keyboard group admission refused for '%s'.", tostring(group.prefix))
		return nil
	end

	for _, slot in ipairs(KbShortcuts.assigned_keyboard_slots(group.prefix)) do
		local action_label = slot.action
		if type(gestures) == "table" and type(gestures.get_action_label) == "function" then
			action_label = ParameterLabel.for_binding(gestures.get_action_label(slot.action) or slot.action,
				gestures, KbShortcuts.keyboard_binding_id(slot.id), slot.action)
		end
		local function pick() choose_action_for(slot.id, ctx) end
		SettingEditors.offer({ family = "shortcut", slot = slot.id }, pick)
		assigned[#assigned + 1] = {
			label    = LabelValue.compose(i18n.get, KbShortcuts.get_keyboard_slot_label(slot.id), action_label),
			disabled = disabled or nil,
			action   = pick,
		}
	end

	local rows = ManifestMenu.template_rows("keyboard_group_frame", {
		keyboard_group_add = add_action,
		scope_restore = restore_action,
		scope_clear = clear_action,
	}, getters, {
		keyboard_group_fixed_rows = fixed_provider,
		keyboard_group_assigned_rows = assigned_provider,
	})
	-- A withdrawn Add, restore or clear declaration must not publish a group
	-- missing one of its ports.
	local expected = scope_count + #fixed + (#fixed > 0 and 1 or 0) + #assigned + 1
	if type(rows) ~= "table" or #rows ~= expected then
		Logger.error(LOG, "Declared keyboard group frame refused for '%s'.", tostring(group.prefix))
		return nil
	end
	return rows, #assigned
end

--- The list provider for the manifest's "keyboard_slots" entry.
--- One row per group, each carrying its own rows as nested data.
--- @param ctx table The menu context.
--- @param disabled boolean|nil
--- @param fixed_by_prefix table|nil Built-in shortcut rows keyed by slot prefix.
---     They join the group of the same modifier instead of a second submenu of
---     the same name, which left the slot group looking empty beside it.
--- @return table rows
function M.provide_rows(ctx, disabled, fixed_by_prefix)
	local rows = {}
	for _, group in ipairs(KbShortcuts.get_keyboard_slot_groups()) do
		local fixed = type(fixed_by_prefix) == "table" and fixed_by_prefix[group.prefix] or nil
		local items, assigned = build_group_rows(group, ctx, disabled, fixed)
		if not items then return {} end
		rows[#rows + 1] = {
			-- « Raccourcis Ctrl (n) »: how many of its slots run an action, counted
			-- as « Hotstrings (3 459) » is (maintainer, 2026-12-21).
			label    = KbShortcuts.get_keyboard_group_label(group) .. " (" .. Labels.fmt_count(assigned) .. ")",
			disabled = disabled or nil,
			items    = items,
		}
	end
	return rows
end

return M

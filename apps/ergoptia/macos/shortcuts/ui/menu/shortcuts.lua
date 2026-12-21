--- shortcuts/ui/menu/shortcuts.lua

--- ==============================================================================
--- MODULE: Menu Shortcuts
--- DESCRIPTION:
--- Builds the shortcuts sub-menu for the Hammerspoon tray menu.
---
--- FEATURES & RATIONALE:
--- 1. Manifest-Driven: Structure (order, separators, groups) is read from
---    ``_shared/menu_manifest.json`` via ``infra/manifest_menu``.  Dynamic
---    blocks (ctrl group, cmd group, script control, extensions, edit action)
---    are supplied as handlers so platform-specific logic stays in Lua.
--- ==============================================================================

local M = {}
local Errors = require("diagnostics.engine.adapter_errors")
local ParameterLabel = require("shortcuts.engine.actions.parameter_label")
local hs = hs
local Logger        = require("core.logger.engine.logger")
local PhaseStats    = require("metrics.engine.perf.phase_stats")
local DeferredWork  = require("core.timing.engine.deferred_work")
local dialog        = require("core.ui.engine.dialog_util")
local shortcuts_mod = require("shortcuts.engine")
local text_acts     = require("shortcuts.engine.actions.text")
local i18n          = require("core.i18n.engine.i18n")
local LabelValue = require("core.i18n.engine.label_value")
local MenuUtils     = require("menu.ui.builder.utils")
local ManifestMenu  = require("menu.engine.manifest_menu")
local WrapMutation  = require("menu.engine.wrap_mutation")
local ShortcutUtils = require("shortcuts.ui.menu.utils")
local KeyboardSlots = require("layouts.ui.menu.keyboard_slots")
local ActionPicker  = require("shortcuts.ui.action_picker")
local TapKeysMenu   = require("tap_hold.ui.menu_tap_keys")
local TextUtils = require("core.text.engine.utils_core")
local WrapPair      = require("keyboard.engine.wrap_pair")
local WrapSymbolInput = require("keyboard.engine.wrap_symbol_input")
local LOG           = "menu_shortcuts"
-- The label of each script chord slot (this driver's AltGr is the right
-- Option key), the same one the tray shows beside Suspend, Reload and Quit.
local ScriptChordLabels = require("menu.ui.script_chord_labels")
local Labels = require("menu.engine.labels")
local SHORTCUT_TOGGLE_CLAIM = "feature_toggle"
local shortcut_toggle_debt = nil
local shortcut_row_debt = {}

--- Reports whether previous menu mutations have no retained inverse.
--- @return boolean idle
function M.scope_idle()
	return shortcut_toggle_debt == nil and next(shortcut_row_debt) == nil
end





-- ================================
-- ================================
-- ======= 1/ Default State =======
-- ================================
-- ================================

M.DEFAULT_STATE = {
	chatgpt_url          = shortcuts_mod.DEFAULT_STATE.chatgpt_url,
	shortcuts            = shortcuts_mod.DEFAULT_STATE.shortcuts,
	-- symbol_states: map from opening symbol → boolean (nil / true = enabled, false = disabled).
	-- custom_wrap_symbols: array of {left, right} pairs added by the user.
	wrap_symbol_states   = {},
	custom_wrap_symbols  = {},
}





-- ====================================
-- ====================================
-- ======= 2/ Menu Construction =======
-- ====================================
-- ====================================

--- Translates a shortcut identifier into a human-readable trigger label.
--- @param id string The shortcut identifier (e.g. "ctrl_a", "wrap_text_if_selected").
--- @param state table The current state table (used for trigger_char substitution).
--- @return string Display label for the trigger key(s).
local function pretty_key(id, state)
	-- Any symbol the layout types wraps the selection, AltGr or not: Ergopti puts
	-- them on AltGr, other layouts elsewhere, so the trigger names no key.
	if id == require("settings.engine.keys").LEAF.WRAP_TEXT_IF_SELECTED then return i18n.get("menu.shortcuts.selection_symbol") end

	local parts = {}
	for p in id:gmatch("[^_]+") do table.insert(parts, p) end
	if #parts == 0 then return id end

	local key = parts[#parts]
	if key == "period"   then key = "." end
	if key == "quote"    then key = "'" end
	if key == "capslock" then key = "CapsLock" end

	local mods = {}
	for i = 1, #parts - 1 do
		local p   = parts[i]
		local lbl = ({ ctrl = "Ctrl", cmd = "Cmd", alt = "Alt", option = "Alt", shift = "Shift" })[p]
		table.insert(mods, lbl or (p:sub(1, 1):upper() .. p:sub(2)))
	end
	return (#mods > 0 and table.concat(mods, " + ") .. " + " or "") .. key:upper()
end

--- Reads one shortcut's current preference without trusting the menu snapshot.
--- `is_enabled` is the preference, not the native binding, so a row toggle
--- flips what the user chose even while the layer holds no hotkey.
--- @param shortcuts table Shortcut lifecycle owner.
--- @param id string Shortcut identifier.
--- @param fallback boolean|nil Descriptor posture for legacy providers.
--- @return boolean|nil enabled
local function read_shortcut_posture(shortcuts, id, fallback)
	if type(shortcuts.is_enabled) ~= "function" then
		return type(fallback) == "boolean" and fallback or nil
	end
	local ok, enabled = xpcall(shortcuts.is_enabled, debug.traceback, id)
	if ok and type(enabled) == "boolean" then return enabled end
	Logger.error(LOG, "Shortcut '%s' posture could not be read: %s.",
		tostring(id), tostring(enabled))
	return nil
end

--- Applies one per-shortcut lifecycle edge under the exact-true contract.
--- @param shortcuts table Shortcut lifecycle owner.
--- @param id string Shortcut identifier.
--- @param enabled boolean Desired posture.
--- @param phase string Diagnostic phase.
--- @return boolean committed
local function apply_shortcut_row_posture(shortcuts, id, enabled, phase)
	local lifecycle = enabled and shortcuts.enable or shortcuts.disable
	if type(lifecycle) ~= "function" then
		Logger.error(LOG, "Shortcut '%s' %s refused because its lifecycle is unavailable.",
			tostring(id), tostring(phase))
		return false
	end
	local ok, result = xpcall(lifecycle, debug.traceback, id)
	if ok and result == true then return true end
	Logger.error(LOG, "Shortcut '%s' %s did not commit: %s.",
		tostring(id), tostring(phase), tostring(result))
	return false
end

--- Retries an exact rollback debt before allowing a new row mutation.
--- @param shortcuts table Shortcut lifecycle owner.
--- @param id string Shortcut identifier.
--- @return boolean settled
local function settle_shortcut_row_debt(shortcuts, id)
	local debt = shortcut_row_debt[id]
	if not debt then return true end
	if apply_shortcut_row_posture(shortcuts, id, debt.enabled, "rollback retry") ~= true then
		return false
	end
	if shortcut_row_debt[id] == debt then shortcut_row_debt[id] = nil end
	return true
end

--- Restores the previously committed posture after an ambiguous refusal.
--- @param shortcuts table Shortcut lifecycle owner.
--- @param id string Shortcut identifier.
--- @param enabled boolean Previously committed posture.
--- @return boolean restored
local function rollback_shortcut_row(shortcuts, id, enabled)
	if apply_shortcut_row_posture(shortcuts, id, enabled, "rollback") == true then
		return true
	end
	shortcut_row_debt[id] = { enabled = enabled }
	return false
end

--- Builds a toggle menu item for a named shortcut.
--- @param s table Shortcut descriptor {id, label, enabled, bound}.
--- @param shortcuts table The shortcuts module reference.
--- @param ctx table The menu context.
--- @return table hs.menubar-compatible item table.
local function make_shortcut_item(s, shortcuts, ctx)
	local state  = ctx.state
	-- The checkmark is the preference: with the layer off or paused no hotkey is
	-- bound, and a binding-based mark hid which shortcuts will come back. The row
	-- runs while paused (EDD-1): behind the pause fence `enable` records only the
	-- preference, and the hotkey binds on resume.
	local is_on  = s.enabled == true
	local desc   = ctx.applyTriggerChar(TextUtils.trim(s.label or ""))
	local pk     = pretty_key(s.id, state)
	-- The wrap row reads as its behaviour alone, « Taper un symbole encadre la
	-- sélection », as on Windows and Linux: its trigger is any typed symbol, so
	-- a trigger prefix only repeated it (the maintainer's wording, 2026-09-30).
	if s.id == require("settings.engine.keys").LEAF.WRAP_TEXT_IF_SELECTED and desc ~= "" then pk, desc = desc, "" end
	-- Provider data since 2026-08-07: the shared renderer's `group` branch
	-- materialises `items` the same way a `list` row's provider rows are, so a
	-- group builder no longer has to assemble the driver's own tree.
	return {
		label    = desc ~= "" and LabelValue.compose(i18n.get, pk, desc) or pk,
		checked  = is_on or nil,
		disabled = not state.shortcuts or nil,
		action   = state.shortcuts and (function(id)
			return function()
				if settle_shortcut_row_debt(shortcuts, id) ~= true then return false end
				local previous = read_shortcut_posture(shortcuts, id, s.enabled)
				if previous == nil then return false end
				local desired = not previous
				if apply_shortcut_row_posture(shortcuts, id, desired, "toggle") ~= true then
					rollback_shortcut_row(shortcuts, id, previous)
					return false
				end
				local save_ok, save_result = xpcall(ctx.save_prefs, debug.traceback)
				if not save_ok or save_result ~= true then
					rollback_shortcut_row(shortcuts, id, previous)
					Logger.error(LOG, "Shortcut '%s' preference publication did not commit: %s.",
						tostring(id), tostring(save_result))
					return false
				end
				ctx.notify_feature(pretty_key(id, state), desired)
				ctx.updateMenu()
				return true
			end
		end)(s.id) or nil,
	}
end

-- Flattened, order-preserving list of unique opening symbols, derived from the
-- shared catalogue's groups (text_acts.WRAP_GROUPS). Used by the bulk check/
-- uncheck-all actions; the per-symbol menu rows iterate the groups directly so
-- the shared grouping and order are mirrored without being hardcoded here.
local _BUILTIN_SYMBOLS = (function()
	local seen, out = {}, {}
	for _, group in ipairs(text_acts.WRAP_GROUPS or {}) do
		for _, pair in ipairs(group.pairs or {}) do
			if not seen[pair.left] then
				seen[pair.left] = true
				table.insert(out, pair)
			end
		end
	end
	return out
end)()

--- How many pairs of « Combinaisons de touches » have a tap, a hold or a
--- chord set: the ticked pair rows of tap_hold/ui/menu_tap_holds.lua, read
--- through the same remap facade, counted in the group's title. Under symmetry
--- a reverse-order pair shows the chord of the order that owns it.
--- @param karabiner table|nil The remap facade; absent, nothing is set.
--- @return integer
local function key_combination_count(karabiner)
	if type(karabiner) ~= "table" then return 0 end
	local function set(getter, id)
		if type(getter) ~= "function" then return false end
		local ok, value = pcall(getter, id)
		return ok and type(value) == "string" and value ~= "none"
	end
	local by_keys, listed = {}, {}
	for _, combo_def in ipairs(karabiner.MOD_COMBOS or {}) do
		local keys = not combo_def.menu_hidden and type(combo_def.from) == "table" and combo_def.from.simultaneous
		if type(keys) == "table" and keys[1] and keys[2] then
			by_keys[tostring(keys[1].key_code) .. "\0" .. tostring(keys[2].key_code)] = combo_def
			listed[#listed + 1] = { combo = combo_def, first = keys[1].key_code, second = keys[2].key_code }
		end
	end
	local symmetric = type(karabiner.get_combo_symmetric) == "function" and karabiner.get_combo_symmetric() == true
	local non_canonical = karabiner.NON_CANONICAL_COMBOS or {}
	local count = 0
	for _, entry in ipairs(listed) do
		local cid, chord_id = entry.combo.id, entry.combo.id
		local owner = symmetric and non_canonical[cid] and by_keys[tostring(entry.second) .. "\0" .. tostring(entry.first)]
		if owner then chord_id = owner.id end
		if set(karabiner.get_combo_tap_action, cid) or set(karabiner.get_combo_hold_action, cid)
			or set(karabiner.get_combo_combo_action, chord_id) then
			count = count + 1
		end
	end
	return count
end

--- Builds the "Symboles encadrant la sélection" submenu and wires the live getter.
--- @param ctx table Menu context.
--- @param state table Mutable state table (uses state.wrap_symbol_states, state.custom_wrap_symbols).
--- The rows run while paused (EDD-1): the paused typing tap reads the pairs
--- through the live getter, so a change applies on resume.
--- @param shortcuts table The shortcuts module (for set_wrap_pairs_getter).
--- @return table hs.menubar submenu items list.
--- How many symbols wrap a selection now: the catalogue symbols switched on
--- plus every user-added custom pair (a custom pair has no off state), the
--- rows the wrap-symbol submenu ticks. « Symboles encadrants (n) » shows it.
--- @param state table The menu state (wrap_symbol_states, custom_wrap_symbols).
--- @return integer
local function wrap_symbol_count(state)
	local sym_states = type(state.wrap_symbol_states) == "table" and state.wrap_symbol_states or {}
	local count = 0
	for _, group in ipairs(text_acts.WRAP_GROUPS or {}) do
		for _, pair in ipairs(group.pairs or {}) do
			if WrapPair.is_enabled(pair, sym_states) then count = count + 1 end
		end
	end
	for _, cs in ipairs(type(state.custom_wrap_symbols) == "table" and state.custom_wrap_symbols or {}) do
		if type(cs) == "table" and type(cs.left) == "string" and cs.left ~= "" then count = count + 1 end
	end
	return count
end

local function build_wrap_symbols_submenu(ctx, state, shortcuts)
	local sym_states   = type(state.wrap_symbol_states)  == "table" and state.wrap_symbol_states  or {}
	local custom_syms  = type(state.custom_wrap_symbols) == "table" and state.custom_wrap_symbols or {}

	-- Wire the live getter so the eventtap always reflects current state
	if type(shortcuts.set_wrap_pairs_getter) == "function" then
		pcall(shortcuts.set_wrap_pairs_getter, function()
			local view = WrapMutation.view(state)
			return text_acts.build_active_wrap_pairs(
				view.wrap_symbol_states  or {},
				view.custom_wrap_symbols or {}
			)
		end)
	end

	local function mutate_wrap(mutate)
		local committed, reason = WrapMutation.commit(state, mutate, ctx.save_prefs)
		if committed ~= true then
			if reason ~= Errors.WRAP_MUTATION_CANCELLED then
				Logger.error(LOG, "Wrap preference mutation did not commit: %s.", reason)
			end
			return false
		end
		ctx.updateMenu()
		return true
	end
	local getters = { wrap_symbols_ready = function()
		return not WrapMutation.pending(state)
	end }
	local sub = ManifestMenu.template_rows("wrap_symbols_global_controls", {
		[require("settings.engine.keys").COMMAND.WRAP_SYMBOLS_ENABLE_ALL] = function()
			return mutate_wrap(function(candidate)
				for _, pair in ipairs(_BUILTIN_SYMBOLS) do WrapPair.set_enabled(candidate.wrap_symbol_states, pair, true) end
				return true
			end)
		end,
		[require("settings.engine.keys").COMMAND.WRAP_SYMBOLS_DISABLE_ALL] = function()
			return mutate_wrap(function(candidate)
				for _, pair in ipairs(_BUILTIN_SYMBOLS) do WrapPair.set_enabled(candidate.wrap_symbol_states, pair, false) end
				return true
			end)
		end,
		[require("settings.engine.keys").COMMAND.WRAP_SYMBOLS_RESTORE] = function()
			return mutate_wrap(function(candidate)
				candidate.wrap_symbol_states, candidate.custom_wrap_symbols = {}, {}
				return true
			end)
		end,
	}, getters)
	if not sub then return {} end

	-- Built-in symbols — each shared-catalogue group becomes its own named nested
	-- sub-submenu so the top-level list stays short. Every group sub-submenu also
	-- carries its own « check all / uncheck all » so a whole family can be flipped
	-- at once. Order, grouping and labels all come from the shared catalogue.
	for _, group in ipairs(text_acts.WRAP_GROUPS or {}) do
		local group_pairs = group.pairs or {}
		local group_all_on, group_on = true, 0
		for _, pair in ipairs(group_pairs) do
			if WrapPair.is_enabled(pair, sym_states) then group_on = group_on + 1 else group_all_on = false end
		end

		local group_items = ManifestMenu.template_rows("wrap_symbols_group_controls", {
			[require("settings.engine.keys").COMMAND.WRAP_SYMBOLS_ENABLE_GROUP] = (function(members)
				return function()
					return mutate_wrap(function(candidate)
						for _, pair in ipairs(members) do WrapPair.set_enabled(candidate.wrap_symbol_states, pair, true) end
						return true
					end)
				end
			end)(group_pairs),
			[require("settings.engine.keys").COMMAND.WRAP_SYMBOLS_DISABLE_GROUP] = (function(members)
				return function()
					return mutate_wrap(function(candidate)
						for _, pair in ipairs(members) do WrapPair.set_enabled(candidate.wrap_symbol_states, pair, false) end
						return true
					end)
				end
			end)(group_pairs),
		}, getters)
		if not group_items then return {} end

		-- One toggle per opening symbol in the group
		for _, pair in ipairs(group_pairs) do
			local enabled = WrapPair.is_enabled(pair, sym_states)
			local lbl = WrapPair.label(pair)
			group_items[#group_items + 1] = {
				label    = lbl,
				checked  = enabled or nil,
				action       = (function(member)
					return function()
						return mutate_wrap(function(candidate)
							local states = candidate.wrap_symbol_states
							WrapPair.set_enabled(states, member, not WrapPair.is_enabled(member, states))
							return true
						end)
					end
				end)(pair),
			}
		end

		-- The group's name with the count of its symbols switched on (maintainer,
		-- 2026-12-21, as every Shortcuts submenu counts), then sample symbols
		-- generated from its own pairs.
		local group_name = (type(group.i18n) == "string" and group.i18n ~= "")
				and i18n.get(group.i18n)
				or i18n.get("menu.shortcuts.wrap_symbols_title")
		local group_title = WrapPair.group_label(group_name .. " (" .. Labels.fmt_count(group_on) .. ")", group_pairs)
		-- Check the parent group item when all of its symbols are enabled.
		-- `items`: the renderer never reads `menu` on a provider row, so the
		-- group used to open empty.
		sub[#sub + 1] = {
			label   = group_title,
			items   = group_items,
			checked = group_all_on or nil,
		}
	end

	-- Custom symbols: the section is always drawn, a separator then its title
	-- (the first add control), each custom symbol as just itself with its
	-- delete submenu, then the add row directly under them.
	local custom_separator = ManifestMenu.template_rows("wrap_symbols_custom_separator", {}, getters)
	if not custom_separator then return {} end
	for _, row in ipairs(custom_separator) do sub[#sub + 1] = row end
	local custom_rows = {}
	for idx, cs in ipairs(custom_syms) do
		if type(cs) == "table" and type(cs.left) == "string" and cs.left ~= "" then
			local right   = (type(cs.right) == "string" and cs.right ~= "") and cs.right or cs.left
			local cs_lbl  = (cs.left == right) and cs.left or (cs.left .. " … " .. right)
			local del_sub = ManifestMenu.template_rows("wrap_symbols_custom_controls", {
				[require("settings.engine.keys").COMMAND.WRAP_SYMBOLS_DELETE_CUSTOM] = (function(i) return function()
					return mutate_wrap(function(candidate)
						if i > #candidate.custom_wrap_symbols then return false end
						table.remove(candidate.custom_wrap_symbols, i)
						return true
					end)
				end end)(idx),
			}, getters)
			if not del_sub then return {} end
			-- A custom pair always wraps: its mark is the same as Windows's.
			custom_rows[#custom_rows + 1] = { label = cs_lbl, checked = true, items = del_sub }
		end
	end

	-- Add custom symbol button
	local add_controls = ManifestMenu.template_rows("wrap_symbols_add_controls", {
		[require("settings.engine.keys").COMMAND.WRAP_SYMBOLS_ADD_CUSTOM] = function()
			return mutate_wrap(function(candidate)
				-- 1. Ask for opening symbol
				local left_char
				while true do
					-- OK stays disabled until the field holds one character; the
					-- answer is checked again so two never reach the add path.
					local ok_p, btn, raw = pcall(dialog.symbol_prompt,
						i18n.get("dialog.shortcuts.wrap_symbol_title"),
						i18n.get("dialog.shortcuts.wrap_symbol_prompt"),
						false, i18n.get("button.ok"), i18n.get("button.cancel")
					)
					if not ok_p then
						Logger.error(LOG, "The wrap symbol prompt failed: %s.", tostring(btn))
						return
					end
					if btn ~= i18n.get("button.ok") or type(raw) ~= "string" then return end
					if WrapSymbolInput.accepts(raw, false) then left_char = raw; break end
					dialog.block_alert(
						i18n.get("dialog.shortcuts.wrap_symbol_title"),
						i18n.get("dialog.shortcuts.wrap_symbol_invalid"),
						i18n.get("button.retry")
					)
				end
				-- 2. Ask for closing symbol (optional — empty = symmetric)
				local right_char
				while true do
					local ok_r, btn_r, raw_r = pcall(dialog.symbol_prompt,
						i18n.get("dialog.shortcuts.wrap_symbol_close_title"),
						i18n.get("dialog.shortcuts.wrap_symbol_close_prompt"),
						true, i18n.get("button.ok"), i18n.get("button.cancel")
					)
					if not ok_r then
						Logger.error(LOG, "The closing wrap symbol prompt failed: %s.", tostring(btn_r))
						return
					end
					if btn_r ~= i18n.get("button.ok") or type(raw_r) ~= "string" then return end
					if raw_r == "" then right_char = left_char; break end
					if WrapSymbolInput.accepts(raw_r, false) then right_char = raw_r; break end
					dialog.block_alert(
						i18n.get("dialog.shortcuts.wrap_symbol_close_title"),
						i18n.get("dialog.shortcuts.wrap_symbol_invalid"),
						i18n.get("button.retry")
					)
				end
				-- 3. Persist
				table.insert(candidate.custom_wrap_symbols, { left = left_char, right = right_char })
				return true
			end)
		end,
	}, getters)
	if not add_controls or #add_controls < 2 then return {} end
	-- The section title first, the custom rows under it, then the add row.
	sub[#sub + 1] = add_controls[1]
	for _, row in ipairs(custom_rows) do sub[#sub + 1] = row end
	for index = 2, #add_controls do sub[#sub + 1] = add_controls[index] end

	return sub
end

--- Builds the shortcuts sub-menu.
--- @param ctx table Context.
--- @return table|nil
function M.build(ctx)
	local shortcuts = ctx.shortcuts
	if not shortcuts then return nil end
	local receive = ManifestMenu.group_receiver("top_level", "shortcuts")
	if not receive then return nil end

	local state  = ctx.state
	local paused = ctx.paused

	--- Applies the requested binding posture and restores the old one on refusal.
	--- @param enabled boolean Desired binding state.
	--- @param previous boolean Previously committed binding state.
	--- @return boolean committed True only after exact runtime commitment.
	local function apply_shortcut_posture(enabled, label)
		local lifecycle = enabled and shortcuts.resume_bindings or shortcuts.pause_bindings
		if type(lifecycle) ~= "function" then
			Logger.error(LOG, "Shortcuts toggle refused because its lifecycle contract is incomplete.")
			return false
		end
		local apply_ok, result_or_err = xpcall(
			lifecycle, debug.traceback, SHORTCUT_TOGGLE_CLAIM)
		if apply_ok and result_or_err == true then return true end
		Logger.error(LOG, "Shortcuts runtime %s did not commit: %s.",
			tostring(label), tostring(result_or_err))
		return false
	end

	local function commit_shortcuts_runtime(enabled, previous)
		if apply_shortcut_posture(enabled, "toggle") == true then return true end
		if apply_shortcut_posture(previous, "rollback") ~= true then
			shortcut_toggle_debt = { restore_enabled = previous }
		end
		return false
	end

	local function settle_shortcut_toggle_debt()
		local debt = shortcut_toggle_debt
		if not debt then return true end
		if apply_shortcut_posture(debt.restore_enabled, "rollback retry") ~= true then
			return false
		end
		if shortcut_toggle_debt == debt then shortcut_toggle_debt = nil end
		return true
	end

	--- The category switch: the shortcuts submenu's first row (the manifest's
	--- shortcuts_toggle). It used to be the parent row's action, which AppKit
	--- never sends for an item that opens a submenu, so Shortcuts could not be
	--- switched on from the menu bar at all.
	---
	--- While the script is paused the switch records the user's choice under
	--- ScriptControl's claim, and resume applies it (EDD-1: a pause stops typing,
	--- not configuration): shortcuts.set_feature_intent_under_pause() binds
	--- nothing, and ScriptControl's resume inverse starts a layer switched ON.
	--- @return boolean committed
	local function toggle_shortcuts()
		local under_pause = paused == true
			or (type(ctx.script_control) == "table" and type(ctx.script_control.is_paused) == "function"
				and ctx.script_control.is_paused() == true)
		if under_pause and type(shortcuts.set_feature_intent_under_pause) ~= "function" then
			Logger.error(LOG, "Shortcuts switch refused: the pause contract is incomplete.")
			return false
		end
		local function apply(enabled, label)
			if not under_pause then return apply_shortcut_posture(enabled, label) end
			local ok, result = xpcall(shortcuts.set_feature_intent_under_pause, debug.traceback, enabled)
			if ok and result == true then return true end
			Logger.error(LOG, "Shortcut switch under pause %s did not commit: %s.", tostring(label), tostring(result))
			return false
		end
		if not under_pause and settle_shortcut_toggle_debt() ~= true then return false end
		local previous = state.shortcuts == true
		local desired = not previous
		-- Toggle ONLY the user-facing bindings + keyboard shortcuts. We must NOT
		-- call shortcuts.start/stop here: stop() also tears down the script-control
		-- eventtap (AltGr+Enter/Backspace/Escape pause/reload/quit) and start() is a
		-- Bindings-only proxy that never revives it, so the feature toggle would
		-- permanently kill the panic shortcuts. resume_bindings/pause_bindings are
		-- the symmetric pair that leave the script-control tap untouched.
		if under_pause then
			if apply(desired, "toggle") ~= true then
				if apply(previous, "rollback") ~= true then
					Logger.error(LOG, "Shortcut switch under pause left its previous posture unrestored.")
				end
				return false
			end
		elseif commit_shortcuts_runtime(desired, previous) ~= true then
			return false
		end
		state.shortcuts = desired
		local save_ok, save_result = xpcall(ctx.save_prefs, debug.traceback)
		if not save_ok or save_result ~= true then
			state.shortcuts = previous
			if apply(previous, "preference rollback") ~= true and not under_pause then
				shortcut_toggle_debt = { restore_enabled = previous }
			end
			Logger.error(LOG, "Shortcut preference publication did not commit: %s.",
				tostring(save_result))
			return false
		end
		ctx.notify_feature(i18n.get("menu.shortcuts.title"), state.shortcuts)
		ctx.updateMenu()
		return true
	end

	-- The parent carries the stored preference as its tick and stays reachable
	-- while paused; it has no action, since a row that opens a submenu is never clicked.


	-- ==============================================
	-- ===== 2.1) Shortcut Item Factory Helpers =====
	-- ==============================================

	-- Build shortcut item buckets by iterating the shortcuts module list once.
	-- The navigation layer's wheel is no shortcut: it is edited with the layer
	-- (Tap-Holds › Edit the layer) and never listed here.
	local wrap_item = nil
	local ctrl_items = {}

	if type(shortcuts.list_shortcuts) == "function" then
		local ok, list = pcall(shortcuts.list_shortcuts)
		if ok and type(list) == "table" then
			for _, s in ipairs(list) do
				if type(s) == "table" and s.id then
					local mi = make_shortcut_item(s, shortcuts, ctx)
					if s.id == require("settings.engine.keys").LEAF.WRAP_TEXT_IF_SELECTED then
						wrap_item = mi
					end
				end
			end
		end
	end

	-- The ChatGPT URL editor heads the Ctrl group: the URL belongs to the
	-- open_chatgpt action, which the Ctrl+G slot runs by default (schema v20).
	-- A setting: it runs while paused (EDD-1).
	local chatgpt_action = function()
			local ok_p, clicked, url = pcall(dialog.text_prompt,
				i18n.get("dialog.shortcuts.chatgpt_title"),
				i18n.get("dialog.shortcuts.chatgpt_prompt"),
				state.chatgpt_url, i18n.get("button.ok"), i18n.get("button.cancel"))
			if ok_p and clicked == i18n.get("button.ok") and type(url) == "string" and url ~= "" then
				-- The shared value check names what a web address needs.
				local ValueCheck = require("settings.engine.value_check")
				local key = ValueCheck.KEY.SHORTCUTS_CHATGPT_URL
				local typed = ValueCheck.parse_entry(ValueCheck.declaration(key), url)
				if not typed.ok then
					Logger.warn(LOG, "Typed ChatGPT URL refused (%s).", typed.reason)
					pcall(dialog.block_alert, i18n.get("dialog.value_check.title"),
						ValueCheck.refusal_text(key, typed, i18n.get), i18n.get("button.ok"))
					return false
				end
				if type(ctx.commit_chatgpt_url) ~= "function"
					or ctx.commit_chatgpt_url(typed.value) ~= true then return false end
				ctx.updateMenu()
			end
		end
	local editor_rows = ManifestMenu.template_rows("shortcut_chatgpt_editor_frame", {
		[require("settings.engine.keys").COMMAND.SHORTCUT_CHATGPT_EDITOR] = chatgpt_action,
	}, { shortcut_chatgpt_editor_ready = function() return true end }, {})
	if not editor_rows then return nil end
	for _, row in ipairs(editor_rows) do ctrl_items[#ctrl_items + 1] = row end


	-- =====================================================
	-- ===== 2.2) Dynamic Handlers for Manifest Items =====
	-- =====================================================

	-- Each handler appends its items into the ``items`` list it receives.

	--- « Raccourcis de gestion du script », declared by script_control_group
	--- as on every driver: the chords' switch, the restore of their preset,
	--- the clear to the system's behaviour, then one row per slot. The restore
	--- and the clear apply at once, without a question, through the Shortcuts
	--- scope owner and its backup. The title is ticked from the switch.
	--- @return table|nil rows Rendered rows for the group, nil without the module.
	local function script_control_group()
		local script_control = ctx.script_control
		if type(script_control) ~= "table" or type(script_control.script_chord_slots) ~= "function" then
			Logger.warn(LOG, "Script control absent from the menu context — its submenu is skipped.")
			return nil
		end
		local prefix = script_control.SCRIPT_BINDING_PREFIX

		local function get_label(act, slot_id)
			if not act then return "-" end
			if act:match("^#") then return act:sub(2) end
			if ctx.gestures and type(ctx.gestures.get_action_label) == "function" then
				local binding = slot_id and act ~= "none" and type(prefix) == "string"
					and type(ctx.gestures.get_action_parameter) == "function"
					and prefix .. slot_id or nil
				return ParameterLabel.for_binding(ctx.gestures.get_action_label(act), ctx.gestures, binding, act)
			end
			return act
		end

		--- Opens the shared action picker for one slot, as Windows does and as
		--- this driver's keyboard slots and tap keys do. The slot row used to
		--- open a submenu holding the whole action catalogue, 840 rows for each
		--- of the four slots: 3,368 of the Shortcuts submenu's 3,537 rows, about
		--- 30 ms and 4.5 MB of every tray rebuild and as many NSMenu items in
		--- every push (2026-11-06 field report, menu_item.shortcuts up to 342 ms).
		--- @param slot_id string Script chord slot id.
		--- @param slot_label string Localized slot name, the picker's title.
		local function choose_script_action(slot_id, slot_label)
			local gestures = ctx.gestures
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

		local providers = {
			["script_control_shortcuts"] = function()
				local rows = {}
				-- Named with the key that runs the chords now, as the tray hints are.
				local holder = script_control.script_chord_holder()
				for _, slot in ipairs(script_control.script_chord_slots()) do
					local current = state.script_control_shortcuts[slot.id] or "none"
					local slot_label = ScriptChordLabels.label(slot.id, holder)
					-- A setting: it runs while paused and takes effect on resume, so the
					-- chord that resumes stays the one active at pause time (EDD-1, the
					-- maintainer's decision of 2026-11-14; script_control defers it).
					rows[#rows + 1] = {
						label    = string.format("%s → %s", slot_label, get_label(current, slot.id)),
						action   = function() choose_script_action(slot.id, slot_label) end,
					}
				end
				return rows
			end,
		}

		local chords_on = state.script_control_enabled == true
		local render_ctx = {}
		for key, value in pairs(ctx) do render_ctx[key] = value end
		render_ctx.commands = {
			[require("settings.engine.keys").COMMAND.SCRIPT_CONTROL_TOGGLE] = function()
				if type(ctx.commit_script_chords) ~= "function"
					or ctx.commit_script_chords() ~= true then return false end
				ctx.updateMenu()
				return true
			end,
			[require("settings.engine.keys").COMMAND.SCOPE_RESTORE] = function()
				return type(ctx.apply_script_chords_scope) == "function"
					and ctx.apply_script_chords_scope("recommended") == true
			end,
			[require("settings.engine.keys").COMMAND.SCOPE_CLEAR] = function()
				return type(ctx.apply_script_chords_scope) == "function"
					and ctx.apply_script_chords_scope("clear") == true
			end,
		}
		render_ctx.state_getters = {}
		for key, value in pairs(ctx.state_getters or {}) do render_ctx.state_getters[key] = value end
		render_ctx.state_getters["script_control_enabled"] = function() return chords_on end
		return ManifestMenu.build("script_control_group", "Shortcuts", nil, nil, render_ctx, providers)
	end

	-- `list` since 2026-08-07: the separator, the header and one row per
	-- extension are the renderer's now, and only the submenu each extension
	-- declares for itself stays this driver's.
	--- How many entries an extension's admitted menu rows hold, separators and
	--- greyed rows aside, as Windows and Linux count them.
	--- @param rows table|nil The admitted rows of one extension.
	--- @return number count
	local function extension_entry_count(rows)
		local count = 0
		for _, row in ipairs(type(rows) == "table" and rows or {}) do
			if row.separator ~= true and row.disabled ~= true then count = count + 1 end
		end
		return count
	end

	local function extension_shortcut_rows()
		local items = {}
		local ext_menu_items = {}
		-- The packs this boot discovered — the bundled ones, installed layouts and
		-- the user's folder — so an extension's shortcuts come from the same roots
		-- as its hotstrings, named by the shared manifest reader. A context without
		-- the catalogue is a partial test fixture and lists none.
		local packs = type(ctx.extension_packs) == "table" and ctx.extension_packs or {}
		for _, pack in ipairs(packs) do
			local menu_lua = pack.dir .. "/shortcuts/menu.lua"
			local ok_ml, aml = pcall(hs.fs.attributes, menu_lua)
			if ok_ml and type(aml) == "table" and aml.mode == "file" then
				local collected = {}
				local sandbox = {
					add_item = function(it) if type(it) == "table" then table.insert(collected, it) end end,
					t        = function(k) return i18n.get(k) end,
					ext_name = pack.name,
					hs       = hs,
				}
				-- Fall through to the real global environment for standard builtins
				-- (string, math, table, pairs, …) not explicitly listed above.
				setmetatable(sandbox, { __index = _G })
				sandbox._G = sandbox

				-- Lua 5.4 receives a chunk environment at compile time; setfenv was
				-- removed after Lua 5.1 and cannot safely retrofit this sandbox.
				local ok_load, chunk_or_err = pcall(loadfile, menu_lua, "t", sandbox)
				if ok_load and type(chunk_or_err) == "function" then
					local ok_run, run_err = pcall(chunk_or_err)
					if not ok_run then
						Logger.warn(LOG, "Extension '%s' menu.lua error: %s.", pack.id, tostring(run_err))
					end
				else
					Logger.warn(LOG, "Could not load '%s': %s.", menu_lua, tostring(chunk_or_err))
				end

				if #collected > 0 then
					table.insert(ext_menu_items, { label = pack.name, items = collected })
				end
			end
		end

		if #ext_menu_items > 0 then
			local boundary_rows = ManifestMenu.template_rows("shortcut_extension_boundary", {}, {}, {})
			if not boundary_rows then return {} end
			for _, row in ipairs(boundary_rows) do items[#items + 1] = row end
			local external_rows = MenuUtils.rows_from_menu(ext_menu_items)
			if not external_rows then return {} end
			for _, row in ipairs(external_rows) do
				-- « <extension> (n) »: the admitted entries of its menu, separators
				-- and greyed rows aside (maintainer, 2026-12-21, as every Shortcuts
				-- submenu counts).
				-- It reads the rows the admission produced, never the raw items.
				row.label = row.label .. " (" .. Labels.fmt_count(extension_entry_count(row.items)) .. ")"
				items[#items + 1] = row
			end
		end
		return items
	end

	--- Opens the personal-shortcuts file. The ROW is the manifest's — a `command`
	--- since 2026-08-08, because a static label and a click is exactly what a
	--- declaration carries — so this is only the behaviour behind it.
	local function cmd_edit_shortcuts()
		local acts = ctx.actions
		if type(acts) == "table" and type(acts.open_personal_shortcuts) == "function" then
			pcall(acts.open_personal_shortcuts)
		end
	end

	-- The feature toggle (the wrap-text toggle) opens the submenu. It is row
	-- DATA handed over by the wrap-symbols list provider, which the manifest
	-- places first, so the renderer draws it like every other row: prepended
	-- after rendering, the wrap-text toggle reached the tray with no title and
	-- hs.menubar drew nothing.
	local top_items = {}
	if wrap_item then
		-- The symbols submenu USED to hang off this toggle. It is a manifest row of
		-- its own now (`list:wrap_symbols_menu`), which is where Windows and Linux
		-- have always shown it — the same feature was sitting in two different
		-- places depending on the OS.
		table.insert(top_items, wrap_item)
	end


	-- =============================================
	-- ===== 2.3) Manifest-Driven Menu Assembly =====
	-- =============================================

	local dyn_handlers = {
	}

	-- « Combinaisons de touches »: the Karabiner chords moved here from the
	-- Tap-Holds submenu, with their own first-row switch. The remap menu owns
	-- their rows, as it owns the engine they configure.
	local group_builders = {
		["key_combinations"] = function()
			return require("tap_hold.ui.menu_tap_holds").build_key_combinations(ctx)
		end,
		[require("settings.engine.keys").LEAF.SCRIPT_CONTROL] = script_control_group,
		-- « Raccourcis personnels », declared by personal_shortcuts_group: one
		-- switch per part the personal file registered
		-- (shortcuts/engine/personal_features.lua), or the greyed hint when it
		-- registered none. « ↳ Éditer le fichier… » is its child row here.
		["personal_shortcuts"] = function()
			return ManifestMenu.build("personal_shortcuts_group", "Shortcuts", nil, nil, ctx, {
				["personal_shortcut_parts"] = function()
					local Personal = require("shortcuts.engine.personal_features")
					local rows = {}
					for _, part in ipairs(Personal.is_initialised() and Personal.rows() or {}) do
						rows[#rows + 1] = { label = part.label, checked = part.checked,
							action = function() return Personal.toggle(part.name) end }
					end
					if #rows > 0 then return rows end
					return ManifestMenu.status_rows("personal_shortcuts_group", "personal_shortcut_parts", "none_registered")
				end,
			})
		end,
		-- « CapsWord : désactivation automatique », the [shortcuts.caps_word] settings.
		["caps_word_auto_off"] = function() return require("keyboard.ui.menu_caps_word").build(ctx) end,
		-- « Anti-veille », in the « Actions et automatisations » section since
		-- 2026-12-20 (maintainer): the tray builder hands the keep-awake
		-- module's rows in, as Configuration drew them before.
		["keep_awake"] = function()
			if type(ctx.keep_awake_rows) ~= "function" then
				Logger.error(LOG, "Shortcuts menu: ctx.keep_awake_rows is absent — the Anti-veille submenu is not drawn.")
				return nil
			end
			return ctx.keep_awake_rows()
		end,
	}

	-- The keyboard slots are a list, not a group: their rows are the user's own
	-- assignments, so the manifest can name the section but not enumerate it. The
	-- provider returns row DATA and the renderer draws it.
	local list_providers = {
		-- Its rows are the user's own symbol pairs, so no static entry can
		-- enumerate them — and the manifest called this Windows-only until
		-- 2026-08-06 while this driver had been building it all along.
		-- The wrap toggle and its symbols form one group, with no line between
		-- them (the maintainer's request of 2026-09-30), as the manifest declares
		-- the same pair for Windows and Linux.
		["wrap_symbols_menu"] = function()
			local rows = {}
			for _, row in ipairs(top_items) do rows[#rows + 1] = row end
			local frame = ManifestMenu.template_rows("shortcut_wrap_frame", {}, {
				shortcut_wrap_hs_ready = function() return state.shortcuts == true end,
				shortcut_count_present = function() return true end,
				shortcut_wrap_total = function() return wrap_symbol_count(state) end,
			}, { shortcut_wrap_symbols_hs = function()
				return build_wrap_symbols_submenu(ctx, state, shortcuts)
			end })
			if not frame then return nil end
			for _, row in ipairs(frame) do rows[#rows + 1] = row end
			return rows
		end,
		keyboard_slots = function(_ctx)
			-- The ChatGPT URL editor opens the Ctrl group: as a group of its own it
			-- drew a second "Ctrl" submenu beside the configurable one. No named
			-- Cmd shortcut remains since Cmd+★ → Cmd+S left (2026-11-21).
			-- Editable while paused: the slots are unbound during a pause and an
			-- edit is bound when resume starts them again (EDD-1).
			return KeyboardSlots.provide_rows(ctx, (not state.shortcuts) or nil, {
				secondary_ = ctrl_items,
			})
		end,
		-- The number-row tap keys, named by what each types under the current
		-- input source. Never greyed: with the category off they stay editable,
		-- so a key can be set up before shortcuts are switched on, and while
		-- paused an edit is kept by reconcile_tap_keys and bound on resume (EDD-1).
		tap_keys = function(_ctx)
			return TapKeysMenu.provide_rows(ctx, nil)
		end,
		["extensions_shortcuts"] = extension_shortcut_rows,
	}

	-- The category switch is the manifest's first row, drawn by the renderer from
	-- this command and the state getter below. A tray parent cannot carry it:
	-- AppKit never sends the action of an item that opens a submenu.
	local sc_ctx = {}
	for key, value in pairs(ctx) do sc_ctx[key] = value end
	sc_ctx.commands = {}
	for key, value in pairs(ctx.commands or {}) do sc_ctx.commands[key] = value end
	sc_ctx.commands[require("settings.engine.keys").COMMAND.SHORTCUTS_TOGGLE] = toggle_shortcuts
	sc_ctx.commands[require("settings.engine.keys").COMMAND.EDIT_SHORTCUTS] = cmd_edit_shortcuts
	-- The scope's restore and clear: the shortcut preferences and the key
	-- combinations Karabiner applies, as one composition. A pause does not
	-- refuse them: a pause stops typing, not configuration (EDD-1).
	for command, mode in pairs({
		[require("settings.engine.keys").COMMAND.SCOPE_RESTORE] = "recommended",
		[require("settings.engine.keys").COMMAND.SCOPE_CLEAR] = "clear",
	}) do
		sc_ctx.commands[command] = function()
			if type(ctx.apply_shortcuts_scope) ~= "function" then return false end
			return ctx.apply_shortcuts_scope(mode) == true
		end
	end
	sc_ctx.state_getters = {}
	for key, value in pairs(ctx.state_getters or {}) do sc_ctx.state_getters[key] = value end
	-- The user's workflows open in their shared window (ui/menu/menu_user_workflows).
	sc_ctx.commands[require("settings.engine.keys").COMMAND.USER_WORKFLOWS_EDITOR] = function()
		return require("shortcuts.ui.menu.user_workflows").open()
	end
	sc_ctx.state_getters["shortcuts_enabled"] = function() return state.shortcuts and true or false end
	-- Ticks « Raccourcis de gestion du script » while its switch is on.
	sc_ctx.state_getters["script_control_enabled"] = function() return state.script_control_enabled == true end
	-- Ticks the « Combinaisons de touches » title while its own switch is on.
	sc_ctx.state_getters["key_combinations_enabled"] = function()
		local karabiner = ctx.karabiner
		return type(karabiner) == "table" and type(karabiner.get_key_combinations_enabled) == "function"
			and karabiner.get_key_combinations_enabled() == true
	end
	-- The counts the three submenus of that group show in parentheses
	-- (caption_count_policy, maintainer 2026-12-21): what each has set.
	sc_ctx.state_getters["shortcut_count_present"] = function() return true end
	sc_ctx.state_getters["key_combinations_total"] = function() return key_combination_count(ctx.karabiner) end
	sc_ctx.state_getters["script_control_total"] = function()
		local script_control, count = ctx.script_control, 0
		if type(script_control) ~= "table" or type(script_control.script_chord_slots) ~= "function" then return 0 end
		local actions = type(state.script_control_shortcuts) == "table" and state.script_control_shortcuts or {}
		for _, slot in ipairs(script_control.script_chord_slots()) do
			if (actions[slot.id] or "none") ~= "none" then count = count + 1 end
		end
		return count
	end
	sc_ctx.state_getters["personal_shortcuts_total"] = function()
		local Personal, count = require("shortcuts.engine.personal_features"), 0
		for _, part in ipairs(Personal.is_initialised() and Personal.rows() or {}) do
			if part.checked == true then count = count + 1 end
		end
		return count
	end
	-- « Anti-veille (n) »: the presets its list holds, the user's own included;
	-- « CapsWord (n) »: the delimiters and pointer kinds that end it, the rows
	-- its submenu ticks (maintainer, 2026-12-21), as on Windows and Linux.
	sc_ctx.state_getters["keep_awake_total"] = function()
		return #require("shortcuts.engine.actions.auto_click").preset_rows()
	end
	sc_ctx.state_getters["caps_word_auto_off_total"] = function()
		return require("keyboard.ui.menu_caps_word").enabled_count()
	end

	-- Each stage is a named phase, as the keyboard layout row's are: one rebuild
	-- after a layout switch spent 341.9 ms here against 30 to 47 ms in every
	-- other (2026-11-06 field report), and only a phase inside the hold report
	-- can say which stage. A raising stage is timed too, then re-raised.
	local function timed_stages(stages)
		for name, stage in pairs(stages) do
			local stage_stat = "menu_shortcuts." .. tostring(name)
			stages[name] = function(...)
				local started = PhaseStats.now()
				local results = table.pack(pcall(stage, ...))
				PhaseStats.stop(stage_stat, started)
				if not results[1] then error(results[2], 0) end
				return table.unpack(results, 2, results.n)
			end
		end
	end
	timed_stages(group_builders)
	timed_stages(list_providers)

	local s_menu = ManifestMenu.build("shortcuts_menu", "Shortcuts", dyn_handlers, group_builders, sc_ctx, list_providers)

	local item = receive(s_menu, { shortcuts_enabled = function() return state.shortcuts or nil end })
	-- A pause does not grey the parent: a pause stops typing, not configuration
	-- (EDD-1, maintainer decision 2026-11-12).
	return item
end

return M

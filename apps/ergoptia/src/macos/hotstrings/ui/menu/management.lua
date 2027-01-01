--- hotstrings/ui/menu/management.lua

--- ==============================================================================
--- MODULE: Menu Hotstrings — Management sub-menu
--- DESCRIPTION:
--- Builds the Paramètres sub-menu for the hotstrings tray menu: preview bubbles
--- (magic key, autocorrection, AI, coloured tooltips), word expanders (built-in
--- and custom terminators with add/delete), per-category delay configuration,
--- magic key character editor, and the repeat key toggle.
--- Sub-module of ui.menu.menu_hotstrings — merged at load time via
--- `for k, v in pairs(sub) do M[k] = v end`.
--- ==============================================================================

local M = {}
local hs                = hs
local Logger            = require("core.logger.engine.logger")
local dialog            = require("core.ui.engine.dialog_util")
local notifications     = require("core.ui.engine.notifications")
local i18n              = require("core.i18n.engine.i18n")
local ValueCheck        = require("settings.engine.value_check")
local LabelValue = require("core.i18n.engine.label_value")
local hotstrings_config = require("hotstrings.engine.catalogue.config")
local ManifestReader = require("menu.engine.manifest_reader")
local ManifestMenu   = require("menu.engine.manifest_menu")
local RowEntries = require("menu.engine.rows.row_entries")
local KeymapLifecycle = require("menu.ui.keyboard.keymap_lifecycle")
local Terminators     = require("layouts.engine.layers.terminators")
local LOG               = "menu_hotstrings"





-- =============================
-- =============================
-- ======= 1/ Management =======
-- =============================
-- =============================

--- Reads only the complete canonical quick-delay caption policy.
--- @return table|nil Captions; invalid declarations refuse the parameter rows.
local function delay_captions()
	local root = ManifestMenu.get_root()
	local captions = type(root) == "table" and rawget(root, "hotstrings_delay_captions") or nil
	local keys = { default = true, magic_key = true, autocorrection = true,
		ai_acceptance = true, autocompletion = true }
	if type(captions) ~= "table" or getmetatable(captions) ~= nil then return nil end
	local count = 0
	for key, value in next, captions do
		if keys[key] ~= true or type(value) ~= "string" or value == "" then return nil end
		count = count + 1
	end
	if count ~= 5 then return nil end
	return captions
end

--- Builds the management sub-menu.
--- @param ctx table Context.
--- @return table

local MagicFrame = require("menu.engine.frames.magic_frame")


-- The frame snapshot and its currency check are one body shared by both drivers.
local function magic_frame_snapshot(renderer, key, expected)
	return MagicFrame.snapshot(renderer, key, expected)
end

local function magic_frame_current(renderer, snapshot)
	return MagicFrame.current(renderer, snapshot)
end

function M.build_management(ctx)
	local state  = ctx.state
	local bubble_item = nil
	local exp_item = nil
	local delays_item = nil
	local captions = delay_captions()
	local boundaries = ManifestMenu.template_rows("hotstrings_parameter_boundary", {}, {}, {})
	if not captions or not boundaries then return nil end

	local bubble_sub = {}

	local magic_row = ManifestMenu.check_row("preview_magic_control", require("settings.engine.keys").LEAF.PREVIEW_STAR_ENABLED, {
		[require("settings.engine.keys").LEAF.PREVIEW_STAR_ENABLED] = function()
			if type(ctx.commit_preview) ~= "function" or ctx.commit_preview(require("settings.engine.keys").LEAF.PREVIEW_STAR_ENABLED) ~= true then
				return false
			end
			ctx.notify_feature(i18n.get("menu.hotstrings.notify_bubble_star"), state.preview_star_enabled)
			ctx.updateMenu()
			return true
		end,
	}, {
		[require("settings.engine.keys").KEY.HOTSTRINGS_PREVIEW_STAR_ENABLED] = function() return state.preview_star_enabled == true end,
		["preview_magic_ready"] = function() return true end,
	})
	if magic_row then table.insert(bubble_sub, magic_row) end

	local preview_magic_rows = bubble_sub
	bubble_sub = {}
	local presence_commands = {}
	local presence_getters = { preview_presence_ready = function() return true end }
	for key, notify_key in pairs({
		preview_autocorrect_enabled = "menu.hotstrings.notify_bubble_autocorrect",
		preview_ai_enabled = "menu.hotstrings.notify_bubble_ai",
	}) do
		presence_commands[key] = function()
			if type(ctx.commit_preview) ~= "function" or ctx.commit_preview(key) ~= true then return false end
			ctx.notify_feature(i18n.get(notify_key), state[key])
			ctx.updateMenu()
			return true
		end
		presence_getters["hotstrings." .. key] = function() return state[key] == true end
	end
	for _, declaration in ipairs(ManifestMenu.get_array("preview_presence_controls")) do
		local row = ManifestMenu.check_row("preview_presence_controls", declaration.id, presence_commands, presence_getters)
		if row then table.insert(bubble_sub, row) end
	end

	local preview_presence_rows = bubble_sub
	bubble_sub = {}

	local colored_row = ManifestMenu.check_row("preview_colored_control", require("settings.engine.keys").LEAF.PREVIEW_COLORED_TOOLTIPS, {
		[require("settings.engine.keys").LEAF.PREVIEW_COLORED_TOOLTIPS] = function()
			if type(ctx.commit_preview) ~= "function" or ctx.commit_preview(require("settings.engine.keys").LEAF.PREVIEW_COLORED_TOOLTIPS) ~= true then
				return false
			end
			ctx.notify_feature(i18n.get("menu.hotstrings.notify_bubble_colored"), state.preview_colored_tooltips)
			ctx.updateMenu()
			return true
		end,
	}, {
		[require("settings.engine.keys").KEY.HOTSTRINGS_PREVIEW_COLORED_TOOLTIPS] = function() return state.preview_colored_tooltips == true end,
		["preview_colored_ready"] = function() return true end,
	})
	if colored_row then table.insert(bubble_sub, colored_row) end
	local GLYPHS = require("settings.engine.keys").LEAF.PREVIEW_CATEGORY_GLYPHS
	local glyph_row = ManifestMenu.check_row("preview_glyphs_control", GLYPHS, {
		[GLYPHS] = function()
			if type(ctx.commit_preview) ~= "function" or ctx.commit_preview(GLYPHS) ~= true then
				return false
			end
			ctx.notify_feature(i18n.get("menu.hotstrings.notify_bubble_glyphs"), state.preview_category_glyphs)
			ctx.updateMenu()
			return true
		end,
	}, {
		[require("settings.engine.keys").KEY.HOTSTRINGS_PREVIEW_CATEGORY_GLYPHS] = function()
			return state.preview_category_glyphs == true
		end,
		["preview_glyphs_ready"] = function() return true end,
	})
	local glyph_rows = glyph_row and { glyph_row } or {}
	-- Whether VoiceOver is told the previews (2026-11-21), its own section.
	local ANNOUNCE = require("settings.engine.keys").LEAF.PREVIEW_ANNOUNCEMENTS
	local announce_row = ManifestMenu.check_row("preview_announcements_control", ANNOUNCE, {
		[ANNOUNCE] = function()
			if type(ctx.commit_preview) ~= "function" or ctx.commit_preview(ANNOUNCE) ~= true then
				return false
			end
			ctx.notify_feature(i18n.get("menu.hotstrings.notify_bubble_announcements"), state.preview_announcements)
			ctx.updateMenu()
			return true
		end,
	}, {
		[require("settings.engine.keys").KEY.HOTSTRINGS_PREVIEW_ANNOUNCEMENTS] = function()
			return state.preview_announcements == true
		end,
		["preview_announce_ready"] = function() return true end,
	})
	local announce_rows = announce_row and { announce_row } or {}

	local preview_rows = ManifestMenu.template_rows("hotstrings_preview_frame", {}, {}, {
		["parameter_preview_magic"] = function() return preview_magic_rows end,
		["parameter_preview_presence"] = function() return preview_presence_rows end,
		["parameter_preview_colored"] = function() return bubble_sub end,
		["parameter_preview_glyphs"] = function() return glyph_rows end,
		["parameter_preview_announcements"] = function() return announce_rows end,
	})
	if not preview_rows then return nil end
	-- The preview and delay rows run while paused: a pause stops typing, not
	-- configuration (EDD-1). The word expanders follow their shared corpus.
	local preview_parent = ManifestMenu.template_rows("hotstrings_preview_parent", {},
		{ ["parameter_parent_ready"] = function() return true end },
		{ ["parameter_preview_children"] = preview_rows })
	if not preview_parent then return nil end
	bubble_item = preview_parent[1]

	local defs    = ctx.keymap and type(ctx.keymap.get_terminator_defs) == "function" and ctx.keymap.get_terminator_defs() or {}
	local exp_sub = {}

	--- Reads what a change to these delimiters may move, so a refused save can
	--- put it back: the save rollback re-applies only the keys the file held.
	--- @param keys table Set of delimiter keys.
	--- @return function restore Puts the engine and the state back.
	local function delimiter_checkpoint(keys)
		local keymap = ctx.keymap
		local enabled, consumed, stored_enabled, stored_consume = {}, {}, {}, {}
		for key in pairs(keys) do
			if type(keymap.is_terminator_enabled) == "function" then enabled[key] = keymap.is_terminator_enabled(key) end
			if type(keymap.is_terminator_consume) == "function" then consumed[key] = keymap.is_terminator_consume(key) end
			stored_enabled[key] = (state.terminator_states or {})[key]
			stored_consume[key] = (state.terminator_consume or {})[key]
		end
		local had_consume = state.terminator_consume ~= nil
		return function()
			if next(enabled) ~= nil and keymap.set_terminators_enabled(enabled) ~= true then
				Logger.error(LOG, "Word expanders could not be put back after a refused save.")
			end
			if next(consumed) ~= nil and keymap.set_terminators_consume(consumed) ~= true then
				Logger.error(LOG, "Delimiter consumption could not be put back after a refused save.")
			end
			for key in pairs(keys) do
				if state.terminator_states then state.terminator_states[key] = stored_enabled[key] end
				if state.terminator_consume then state.terminator_consume[key] = stored_consume[key] end
			end
			if not had_consume then state.terminator_consume = nil end
		end
	end

	-- Bulk actions — mirror the Windows word-expanders submenu so both drivers
	-- expose the same set: enable all / disable all / reset the built-in
	-- terminators to their catalogue defaults. Custom terminators are managed
	-- individually below and are left untouched here.
	local function commit_terminator_changes(changes, reason, consumption)
		local keymap = ctx.keymap
		local restore = keymap and delimiter_checkpoint(changes)
		local committed = KeymapLifecycle.commit_mutation(ctx, reason, function()
			if not keymap or type(keymap.set_terminators_enabled) ~= "function" then return false end
			if consumption == nil then return keymap.set_terminators_enabled(changes) end
			-- The enabled states and the consumed choices change together or not at all.
			if type(keymap.set_terminators_consume) ~= "function"
				or type(keymap.is_terminator_consume) ~= "function" then
				return false
			end
			local previous = {}
			for key in pairs(consumption) do previous[key] = keymap.is_terminator_consume(key) end
			if keymap.set_terminators_consume(consumption) ~= true then return false end
			local called, applied = pcall(keymap.set_terminators_enabled, changes)
			if not called or applied ~= true then
				keymap.set_terminators_consume(previous)
				if not called then error(applied, 0) end
				return applied
			end
			return true
		end)
		if not committed then return false end
		for key, enabled in pairs(changes) do state.terminator_states[key] = enabled end
		if consumption ~= nil then
			-- Back on the catalogue choice, the stored consume table holds no key.
			if type(state.terminator_consume) ~= "table" then state.terminator_consume = {} end
			for key in pairs(consumption) do state.terminator_consume[key] = nil end
		end
		if ctx.save_prefs() ~= true then
			restore()
			return false
		end
		ctx.updateMenu()
		return true
	end

	-- The delimiters are configuration: they run while paused (EDD-1).
	local function word_expanders_ready() return true end

	local function bulk_set_terminators(enabled)
		if not word_expanders_ready() then return false end
		local changes = {}
		for _, d in ipairs(defs) do
			if type(d) == "table" and not d.custom and d.key then
				changes[d.key] = enabled
			end
		end
		return commit_terminator_changes(changes, "bulk word-expander toggle")
	end
	local function reset_terminators()
		if not word_expanders_ready() then return false end
		local changes = {}
		for _, d in ipairs(defs) do
			if type(d) == "table" and not d.custom and d.key then
				-- default_enabled is true unless the catalogue marks it false (slash/backslash)
				changes[d.key] = (d.default_enabled ~= false)
			end
		end
		-- The consumed choice of every built-in goes back to the catalogue too.
		local consumption = {}
		for _, d in ipairs(defs) do
			if type(d) == "table" and not d.custom and d.key then consumption[d.key] = (d.consume == true) end
		end
		return commit_terminator_changes(changes, "reset word expanders", consumption)
	end

	-- Built-in terminators (non-custom), with consume indicator. The shared
	-- catalogue order IS the menu order; { type = "separator" } entries become
	-- "-" dividers so the groups (whitespace, punctuation, apostrophes, closing
	-- delimiters, slashes, magic key) are separated — single source = the spec.
	for _, def in ipairs(defs) do
		if type(def) == "table" and not def.custom then
			if def.type == "separator" then
				for _, boundary in ipairs(boundaries) do exp_sub[#exp_sub + 1] = boundary end
			elseif def.key then
				local enabled_t = ctx.keymap and type(ctx.keymap.is_terminator_enabled) == "function" and ctx.keymap.is_terminator_enabled(def.key) or false

				-- The catalogue carries a locale key, never display text: resolving
				-- it here follows the active language on every menu rebuild.
				local lbl = i18n.get(def.label_key)
				local consumed_t = ctx.keymap and type(ctx.keymap.is_terminator_consume) == "function"
					and ctx.keymap.is_terminator_consume(def.key) or def.consume
				if consumed_t then lbl = lbl .. " " .. i18n.get("menu.hotstrings.consumed_suffix") end

				exp_sub[#exp_sub + 1] = RowEntries.switch({
					label    = ctx.applyTriggerChar(lbl),
					checked  = enabled_t or nil,
					action       = (function(k, l) return function()
						local nv = true
						if ctx.keymap and type(ctx.keymap.is_terminator_enabled) == "function" then
							nv = not ctx.keymap.is_terminator_enabled(k)
						end
						local restore = ctx.keymap and delimiter_checkpoint({ [k] = true })
						local committed = KeymapLifecycle.commit_mutation(ctx,
							"toggle word expander", function()
								if not ctx.keymap or type(ctx.keymap.set_terminator_enabled) ~= "function" then
									return false
								end
								return ctx.keymap.set_terminator_enabled(k, nv)
							end)
						if not committed then return false end
						state.terminator_states[k] = nv
						if ctx.save_prefs() ~= true then
							restore()
							return false
						end
						ctx.notify_feature(string.format(i18n.get("notify.word_expander_prefix"), ctx.applyTriggerChar(l)), nv)
						ctx.updateMenu()
						return true
					end end)(def.key, lbl),
				}, def.key)
			end
		end
	end

	-- Whether an expansion swallows each built-in delimiter: a click on its catalogue
	-- row above switches it on or off, so this half of its state has its own rows.
	local consume_rows = {}
	for _, def in ipairs(defs) do
		if type(def) == "table" and not def.custom and def.type ~= "separator" and def.key then
			local consumed = ctx.keymap and type(ctx.keymap.is_terminator_consume) == "function"
				and ctx.keymap.is_terminator_consume(def.key) or false
			local label = ctx.applyTriggerChar(i18n.get(def.label_key))
			consume_rows[#consume_rows + 1] = {
				label    = label,
				checked  = consumed or nil,
				action   = function()
					local next_consume = not consumed
					local restore = ctx.keymap and delimiter_checkpoint({ [def.key] = true })
					local committed = KeymapLifecycle.commit_mutation(ctx, "toggle delimiter consumption", function()
						if not ctx.keymap or type(ctx.keymap.set_terminators_consume) ~= "function" then return false end
						return ctx.keymap.set_terminators_consume({ [def.key] = next_consume })
					end)
					if not committed then return false end
					if type(state.terminator_consume) ~= "table" then state.terminator_consume = {} end
					-- Back on the catalogue choice, the stored consume table holds no key.
					if next_consume == (def.consume == true) then
						state.terminator_consume[def.key] = nil
					else
						state.terminator_consume[def.key] = next_consume
					end
					if ctx.save_prefs() ~= true then
						restore()
						return false
					end
					ctx.notify_feature(string.format(i18n.get("notify.word_expander_prefix"),
						label .. " " .. i18n.get("menu.hotstrings.consumed_suffix")), next_consume)
					ctx.updateMenu()
					return true
				end,
			}
		end
	end

	-- Custom terminators + add button, grouped together at the bottom
	local catalogue_rows = exp_sub
	exp_sub = {}

	for _, ct in ipairs(type(state.custom_terminators) == "table" and state.custom_terminators or {}) do
		if type(ct) ~= "table" or type(ct.char) ~= "string" or ct.char == "" then goto continue_ct end
		local enabled_t = ctx.keymap and type(ctx.keymap.is_terminator_enabled) == "function" and ctx.keymap.is_terminator_enabled(ct.key) or false
		local consume_sfx = ct.consume and (" (" .. i18n.get("menu.hotstrings.consumed") .. ")") or ""
		local ct_lbl = LabelValue.compose(i18n.get, ct.char, i18n.get("menu.hotstrings.custom_label")) .. consume_sfx

		local delete_row = ManifestMenu.command_row("word_expander_custom_menu", require("settings.engine.keys").COMMAND.WORD_EXPANDER_DELETE, {
			[require("settings.engine.keys").COMMAND.WORD_EXPANDER_DELETE] = (function(k) return function()
					local res = dialog.block_alert(
						i18n.get("dialog.hotstrings.delete_title"),
						i18n.get("dialog.hotstrings.delete_body"),
						i18n.get("button.delete"), i18n.get("button.cancel")
					)
					if res ~= i18n.get("button.delete") then return end
					local committed = KeymapLifecycle.commit_mutation(ctx,
						"remove custom word expander", function()
							if not ctx.keymap
								or type(ctx.keymap.remove_custom_terminator) ~= "function" then
								return false
							end
							return ctx.keymap.remove_custom_terminator(k)
						end)
					if not committed then return false end
					if type(state.custom_terminators) == "table" then
						for i, ct_e in ipairs(state.custom_terminators) do
							if ct_e.key == k then table.remove(state.custom_terminators, i); break end
						end
					end
					if type(state.terminator_states) == "table" then state.terminator_states[k] = nil end
					if ctx.save_prefs() ~= true then return false end
					ctx.updateMenu()
					return true
				end end)(ct.key),
		}, { ["word_expanders_ready"] = word_expanders_ready })
		local ct_sub = delete_row and { delete_row } or {}

		exp_sub[#exp_sub + 1] = RowEntries.mark({
			label    = ct_lbl,
			checked  = enabled_t or nil,
			items     = ct_sub,
		}, ct.key)
		::continue_ct::
	end

	local add_row = ManifestMenu.command_row("word_expander_custom_menu", require("settings.engine.keys").COMMAND.WORD_EXPANDER_ADD, {
		[require("settings.engine.keys").COMMAND.WORD_EXPANDER_ADD] = function()
			local existing_keys = {}
			for _, d in ipairs(defs) do
				if d.key then existing_keys[d.key] = true end
			end
			local idx = 1
			local key = "custom_" .. idx
			while existing_keys[key] do idx = idx + 1; key = "custom_" .. idx end

			-- 1. Ask for the trigger character (loop until exactly one character is entered)
			local char
			while true do
				if not word_expanders_ready() then return false end
				local accept_label, cancel_label = i18n.get("button.ok"), i18n.get("button.cancel")
				local ok_p, btn, char_raw = pcall(dialog.text_prompt,
					i18n.get("dialog.hotstrings.new_title"),
					i18n.get("dialog.hotstrings.new_prompt"),
					"", accept_label, cancel_label
				)
				if not word_expanders_ready() then return false end
				if not ok_p or btn ~= accept_label or type(char_raw) ~= "string" then return false end
				local valid, reason = Terminators.validate_custom_terminator(
					key, char_raw, char_raw, false)
				if valid then
					char = char_raw
					break
				end
				local body = i18n.get("dialog.hotstrings.invalid_body")
				if reason == "character_collision" or reason == "key_collision" then
					body = string.format(i18n.get("editor.hotstrings.err_id_exists"), char_raw)
				end
				dialog.block_alert(i18n.get("dialog.hotstrings.invalid_title"), body,
					i18n.get("button.retry"))
			end

			-- 2. Ask consume behaviour (default: non consommé)
			local consume_no_label = i18n.get("dialog.hotstrings.consume_no")
			local consume_yes_label = i18n.get("dialog.hotstrings.consume_yes")
			local consume_res = dialog.block_alert(
				i18n.get("dialog.hotstrings.consume_title"),
				i18n.get("dialog.hotstrings.consume_body"),
				consume_no_label, consume_yes_label, i18n.get("button.cancel")
			)
			if not word_expanders_ready() then return false end
			if consume_res ~= consume_no_label
				and consume_res ~= consume_yes_label then return false end
			local consume = (consume_res == consume_yes_label)

			local label = LabelValue.compose(i18n.get, char, consume and i18n.get("hotstrings.custom_terminator_consumed") or i18n.get("hotstrings.custom_terminator"))

			-- 4. Register in the live engine
			local committed = KeymapLifecycle.commit_mutation(ctx,
				"add custom word expander", function()
					if not ctx.keymap
						or type(ctx.keymap.add_custom_terminator) ~= "function" then
						return false
					end
					return ctx.keymap.add_custom_terminator(key, char, label, consume)
				end)
			if not committed then return false end

			-- 5. Persist in state
			if type(state.custom_terminators) ~= "table" then state.custom_terminators = {} end
			table.insert(state.custom_terminators, { key = key, char = char, label = label, consume = consume })
			if type(state.terminator_states) ~= "table" then state.terminator_states = {} end
			state.terminator_states[key] = true
			if ctx.save_prefs() ~= true then return false end
			ctx.updateMenu()
			return true
		end,
	}, { ["word_expanders_ready"] = word_expanders_ready })
	if add_row then exp_sub[#exp_sub + 1] = add_row end

	local exp_ctx = {
		commands = {
			[require("settings.engine.keys").COMMAND.WORD_EXPANDERS_ENABLE_ALL] = function() return bulk_set_terminators(true) end,
			[require("settings.engine.keys").COMMAND.WORD_EXPANDERS_DISABLE_ALL] = function() return bulk_set_terminators(false) end,
			[require("settings.engine.keys").COMMAND.WORD_EXPANDERS_RESTORE] = reset_terminators,
		},
		state_getters = { ["word_expanders_ready"] = word_expanders_ready },
	}
	local entry_rows = ManifestMenu.template_rows("hotstrings_word_expander_frame", {}, {}, {
		["parameter_catalogue_entries"] = function() return catalogue_rows end,
		["parameter_consume_children"] = consume_rows,
		["parameter_custom_entries"] = function() return exp_sub end,
	})
	if not entry_rows then return nil end
	local rendered_expanders = ManifestMenu.build("word_expanders_menu", "HotstringsParams", nil, nil,
		exp_ctx, { ["word_expander_entries"] = function() return entry_rows end })
	local expander_submenu_rows = ManifestMenu.native_child_rows(rendered_expanders)
	if not expander_submenu_rows then return nil end
	local expander_parent = ManifestMenu.template_rows("hotstrings_word_expander_parent", {},
		{ ["parameter_parent_ready"] = function() return true end },
		{ ["parameter_word_expander_children"] = expander_submenu_rows })
	if not expander_parent then return nil end
	exp_item = expander_parent[1]

	local delay_menu = {}
	-- Reads a typed delay through the shared value check: whole milliseconds in
	-- the declared range; a refusal is notified with the text naming the range.
	-- A blank answer resets it to `default` (maintainer decision PCK-13); an
	-- override passes ValueCheck.INHERIT and gets it back for a blank answer.
	local function typed_delay(raw, key, default)
		local typed = ValueCheck.parse_entry(ValueCheck.declaration(key), raw, default)
		if typed.ok and typed.inherit then return ValueCheck.INHERIT end
		if typed.ok then return typed.value end
		Logger.warn(LOG, "Typed delay '%s' for %s refused (%s).", tostring(raw), key, typed.reason)
		pcall(notifications.notify, i18n.get("dialog.value_check.title"),
			ValueCheck.refusal_text(key, typed, i18n.get), "error")
		return nil
	end
	local function make_delay_item(title, key, default_val, is_base)
		if type(default_val) ~= "number" then
			Logger.error(LOG, "make_delay_item(): default_val nil for '%s' — keymap.DELAYS_DEFAULT may be outdated.", title)
			return { label = LabelValue.compose(i18n.get, title, i18n.get("menu.hotstrings.missing_value")), disabled = true }
		end
		-- Coerce + fail closed to default_val: state.expansion_delay (and per-key
		-- delays) come straight from config.toml and can be a string (hand edit /
		-- AHK migration). The engine apply is already type-guarded (../../../menu/ui/builder/state.lua),
		-- but this arithmetic (cur_val * 1000) would crash the delay submenu build —
		-- swallowed by the builder pcall, dropping the whole Paramètres submenu (F-L13).
		local cur_val = tonumber(is_base and state.expansion_delay or (state.delays[key] or default_val)) or default_val
		local cur_ms = math.floor(cur_val * 1000 + 0.5)
		local def_ms = math.floor(default_val * 1000 + 0.5)
		local display_ms = (cur_ms == 0) and i18n.get("menu.hotstrings.infinite") or (cur_ms .. " ms")

		return {
			-- menu.settings.default_indicator (" (default)") is the surviving shared
			-- key — its value already carries the leading space, so we don't add one.
			label    = LabelValue.compose(i18n.get, title, display_ms) .. (cur_ms == def_ms and i18n.get("menu.settings.default_indicator") or ""),
			action       = function()
				local ok_label = i18n.get("button.ok")
				local ok_p, btn, raw = pcall(dialog.text_prompt,
					title,
					i18n.get("menu.hotstrings.delay_prompt"),
					tostring(cur_ms), ok_label, i18n.get("common.cancel")
				)
				if not ok_p or btn ~= ok_label then return end

				-- A blank answer resets the row to its own default: the manifest
				-- default of the base delay, else the key's shipped delay.
				local new_sec = typed_delay(raw, ValueCheck.KEY.HOTSTRINGS_EXPANSION_DELAY,
					is_base and ManifestReader.default_for(ValueCheck.KEY.HOTSTRINGS_EXPANSION_DELAY) or default_val)
				if new_sec == nil then return end

				if is_base then
					if type(ctx.commit_base_delay) ~= "function" or ctx.commit_base_delay(new_sec) ~= true then
						return false
					end
				else
					state.delays[key] = new_sec
					if ctx.keymap and type(ctx.keymap.set_delay) == "function" then pcall(ctx.keymap.set_delay, key, new_sec) end
				end
				if not is_base and ctx.save_prefs() ~= true then return false end
				ctx.updateMenu()
				if is_base then return true end
			end,
		}
	end

	-- Builds a quick-access delay item for a TOML-backed category (magic key,
	-- autocorrection). Unlike make_delay_item — which owns its value in
	-- state.delays — this reads the EFFECTIVE delay via hotstrings_config.resolve
	-- (so the row shows the same number as the config window) and writes through
	-- set_override (the one persistent source both UIs share), then pushes the new
	-- value into the live CoreState.DELAYS via set_delay so it applies at once.
	local function make_category_delay_item(title, key, category)
		local resolved = hotstrings_config.resolve(category, nil)
		local cur_val  = (type(resolved) == "table" and type(resolved.delay) == "number") and resolved.delay or nil
		if type(cur_val) ~= "number" then
			Logger.error(LOG, "make_category_delay_item(): no resolvable delay for category '%s'.", category)
			return { label = LabelValue.compose(i18n.get, title, i18n.get("menu.hotstrings.missing_value")), disabled = true }
		end
		local cur_ms     = math.floor(cur_val * 1000 + 0.5)
		local has_over   = (type(resolved) == "table" and resolved.has_override) or false
		local display_ms = (cur_ms == 0) and i18n.get("menu.hotstrings.infinite") or (cur_ms .. " ms")

		return {
			-- menu.settings.default_indicator (" (default)") carries its own leading
			-- space; show it while the user has set no override for this category.
			label    = LabelValue.compose(i18n.get, title, display_ms) .. ((not has_over) and i18n.get("menu.settings.default_indicator") or ""),
			action       = function()
				local ok_label = i18n.get("button.ok")
				local ok_p, btn, raw = pcall(dialog.text_prompt,
					title,
					i18n.get("menu.hotstrings.delay_prompt"),
					tostring(cur_ms), ok_label, i18n.get("common.cancel")
				)
				if not ok_p or btn ~= ok_label then return end

				local new_sec = typed_delay(raw, ValueCheck.KEY.HOTSTRINGS_CONFIG_ANY_DELAY, ValueCheck.INHERIT)
				if new_sec == nil then return end

				-- Persist through hotstrings_config (same store + file the config
				-- window writes to, so the two UIs never desync) then apply to the
				-- running engine so the new delay takes effect without a restart.
				-- A blank answer removes the category's own delay, so the inherited
				-- delay applies again (maintainer decision of 2026-11-22).
				if rawequal(new_sec, ValueCheck.INHERIT) then
					if hotstrings_config.clear_override(category, nil, "delay") ~= true then return false end
					local inherited = hotstrings_config.resolve(category, nil)
					new_sec = type(inherited) == "table" and inherited.delay or nil
					if type(new_sec) ~= "number" then
						Logger.error(LOG, "The delay of '%s' has no inherited value after its override was removed.", category)
						return false
					end
				elseif hotstrings_config.set_override(category, nil, "delay", new_sec) ~= true then
					return false
				end
				if ctx.keymap and type(ctx.keymap.set_delay) == "function" then pcall(ctx.keymap.set_delay, key, new_sec) end
				ctx.updateMenu()
			end,
		}
	end

	-- expansion_delay lives in keymap.DEFAULT_STATE; BASE_DELAY_SEC_DEFAULT is a legacy alias
	local def_base = ctx.keymap and (
		ctx.keymap.BASE_DELAY_SEC_DEFAULT
		or (type(ctx.keymap.DEFAULT_STATE) == "table" and ctx.keymap.DEFAULT_STATE.expansion_delay)
	)
	if not def_base then
		Logger.warn(LOG, "keymap.DEFAULT_STATE.expansion_delay missing — base delay undefined.")
	end
	local def_delays = ctx.keymap and type(ctx.keymap.DELAYS_DEFAULT) == "table" and ctx.keymap.DELAYS_DEFAULT
	if not def_delays then
		Logger.warn(LOG, "keymap.DELAYS_DEFAULT missing — individual delays undefined.")
	end

	-- The per-group delays for TOML-backed categories (rolls, autocorrection,
	-- magickey, sfbsreduction, distancesreduction, personal) live in the
	-- dedicated configuration window where colors can also be tuned. Categories
	-- that do not have a TOML counterpart (llm_prediction, dynamichotstrings)
	-- and the global baseline keep their per-prompt menu items as quick access.
	local settings_row = ManifestMenu.command_row("hotstrings_delays_menu", require("settings.engine.keys").COMMAND.HOTSTRINGS_CONFIG_WINDOW, {
		hotstrings_config_window = function()
			local ok, win = pcall(require, "hotstrings.ui.hotstrings_config_window")
			if not ok or not win or type(win.open) ~= "function" then return end
			-- make_category_delay_item bakes the resolved delay and the
			-- "(default)" indicator into its title at BUILD time, so an override
			-- edited in the window leaves those rows showing pre-edit values and a
			-- false default tag until something else rebuilds the menu. Hand the
			-- window an explicit refresh channel so the two UIs cannot desync.
			win._on_config_changed = function()
				if ctx.save_prefs() ~= true then return false end
				ctx.updateMenu()
			end
			pcall(win.open)
		end,
	}, { hotstrings_config_ready = function() return true end })
	local delay_providers = {
		["parameter_delay_config"] = function() return settings_row and { settings_row } or {} end,
		["parameter_delay_ai_acceptance"] = function()
			return def_delays and { make_delay_item(i18n.get(captions.ai_acceptance), "llm_prediction", def_delays.llm_prediction, false) } or {}
		end,
		["parameter_delay_autocompletion"] = function()
			return def_delays and { make_delay_item(i18n.get(captions.autocompletion), "dynamichotstrings", def_delays.dynamichotstrings, false) } or {}
		end,
		["parameter_delay_default"] = function()
			return def_base and { make_delay_item(i18n.get(captions.default), nil, def_base, true) } or {}
		end,
		["parameter_delay_category_boundary"] = function() return def_delays and boundaries or {} end,
		["parameter_delay_magic_key"] = function()
			return def_delays and { make_category_delay_item(i18n.get(captions.magic_key), "STAR_TRIGGER", "magickey") } or {}
		end,
		["parameter_delay_autocorrection"] = function()
			return def_delays and { make_category_delay_item(i18n.get(captions.autocorrection), "autocorrection", "autocorrection") } or {}
		end,
	}
	delay_menu = ManifestMenu.template_rows("hotstrings_delays_frame", {}, {}, delay_providers)
	if not delay_menu then return nil end
	local delay_parent = ManifestMenu.template_rows("hotstrings_delays_parent", {},
		{ ["parameter_parent_ready"] = function() return true end }, { ["parameter_delays_children"] = delay_menu })
	if not delay_parent then return nil end
	delays_item = delay_parent[1]

	local hs_state  = ctx and ctx.state
	local hs_paused = ctx and ctx.paused
	local MagicKeyRules = require("hotstrings.engine.magic_key_display")
	local magic_key_value = MagicKeyRules.display(hs_state and hs_state.trigger_char or MagicKeyRules.layout_default())
	local magic_key_action = function()
			if not hs_state then return end
			local ok_label = i18n.get("button.ok")
			local ok_p, btn, raw = pcall(dialog.text_prompt,
				i18n.get("menu.hotstrings.magic_key_title"),
				i18n.format("menu.hotstrings.magic_key_prompt", MagicKeyRules.display(MagicKeyRules.layout_default())),
				hs_state.trigger_char, ok_label, i18n.get("common.cancel")
			)
			if ok_p and btn == ok_label and type(raw) == "string" then
				if Terminators.validate_character(raw) ~= true then
					dialog.block_alert(i18n.get("dialog.hotstrings.invalid_title"),
						i18n.get("dialog.hotstrings.invalid_body"), i18n.get("button.retry"))
					return false
				end
				if raw ~= hs_state.trigger_char then
					-- Applied live: the registry renames every magic-key trigger, and
					-- the dynamic engines (date and prefix rules, personal information)
					-- take the new key here, as the boot synchronisation gives it to
					-- them. They were the one reader a reload still served.
					local previous = hs_state.trigger_char
					local dynamic = ctx.personal_info
					local committed = KeymapLifecycle.commit_mutation(ctx,
						"change magic key", function()
							if not ctx.keymap
								or type(ctx.keymap.set_trigger_char) ~= "function"
								or type(dynamic) ~= "table"
								or type(dynamic.set_trigger_char) ~= "function" then
								return false
							end
							if ctx.keymap.set_trigger_char(raw) ~= true then return false end
							if dynamic.set_trigger_char(raw) ~= true then
								local restored = ctx.keymap.set_trigger_char(previous) == true
								Logger.error(LOG, "Magic key not applied to the dynamic hotstrings; keymap rollback %s.",
									restored and "committed" or "FAILED")
								return false
							end
							return true
						end)
					if not committed then return false end
					hs_state.trigger_char = raw
					if ctx.hotstring_editor and type(ctx.hotstring_editor.set_trigger_char) == "function" then
						pcall(ctx.hotstring_editor.set_trigger_char, raw)
					end
					if ctx.save_prefs() ~= true then return false end
					Logger.info(LOG, "Magic key set to '%s' live, without a reload.", raw)
					ctx.updateMenu()
					return true
				end
			end
		end
	local repeat_enabled = ctx and ctx.keymap
		and type(ctx.keymap.is_repeat_feature_enabled) == "function"
		and ctx.keymap.is_repeat_feature_enabled()
	-- `repeat_key` is a `check` row since 2026-08-07: the renderer draws it from
	-- the declaration, and this driver supplies only the toggle and the state
	-- behind the tick. It was three copies of one checkbox before that, one per
	-- driver, from a declaration that named only the slot.
	local params_ctx = {}
	for key, value in pairs(ctx) do params_ctx[key] = value end
	params_ctx.commands = {}
	for key, value in pairs(ctx.commands or {}) do params_ctx.commands[key] = value end
	params_ctx.commands[require("settings.engine.keys").COMMAND.REPEAT_KEY] = function()
		if not ctx.keymap or type(ctx.keymap.set_repeat_feature_enabled) ~= "function" then return false end
		local wanted = not repeat_enabled
		local ok, committed = pcall(ctx.keymap.set_repeat_feature_enabled, wanted)
		if not ok or committed ~= true then
			Logger.error(LOG, "Magic-key repeat toggle was refused: %s.", tostring(committed))
			return false
		end
		ctx.state.repeat_key_enabled = wanted
		if ctx.save_prefs() ~= true then return false end
		-- The expander asks is_repeat_feature_enabled at each key: nothing to reload.
		ctx.updateMenu()
		return true
	end
	-- The word-reset policy: the idle-reset choice (presets and free entry) and
	-- the click, arrow and shortcut checkboxes. The renderer draws both rows from the declarations;
	-- this driver supplies the keymap setters, the native prompt and the state.
	local function commit_word_reset(state_key, setter, value)
		if not ctx.keymap or type(ctx.keymap[setter]) ~= "function" then return false end
		local ok, committed = pcall(ctx.keymap[setter], value)
		if not ok or committed ~= true then
			Logger.error(LOG, "Word-reset setting '%s' was refused: %s.", state_key, tostring(committed))
			return false
		end
		ctx.state[state_key] = value
		if ctx.save_prefs() ~= true then return false end
		-- Each setter writes the expander's state, read at each key and each
		-- reset decision: the change is live, only the menu follows.
		ctx.updateMenu()
		return true
	end
	local function current_idle_reset()
		if ctx.keymap and type(ctx.keymap.get_idle_reset_seconds) == "function" then
			return ctx.keymap.get_idle_reset_seconds()
		end
		return ctx.state.idle_reset_seconds
	end
	params_ctx.commands[require("settings.engine.keys").COMMAND.IDLE_RESET] = function(seconds)
		return commit_word_reset(require("settings.engine.keys").LEAF.IDLE_RESET_SECONDS, "set_idle_reset_seconds", seconds)
	end
	params_ctx.commands["idle_reset_custom"] = function()
		local current = current_idle_reset()
		local ok_label = i18n.get("button.ok")
		local ok_p, btn, raw = pcall(dialog.text_prompt,
			i18n.get("menu.hotstrings.idle_reset_title"),
			i18n.get("menu.hotstrings.idle_reset_prompt"),
			type(current) == "number" and string.format("%g", current) or "",
			ok_label, i18n.get("button.cancel"))
		if not ok_p or btn ~= ok_label or type(raw) ~= "string" then return false end
		-- The shared value check accepts a decimal comma (how half the locales
		-- write 1,5 s) and names the declared range in its refusal.
		local key = ValueCheck.KEY.HOTSTRINGS_IDLE_RESET_SECONDS
		-- A blank answer resets it to its default (maintainer decision PCK-13).
		local typed = ValueCheck.parse_entry(ValueCheck.declaration(key), raw, ManifestReader.default_for(key))
		if not typed.ok then
			Logger.warn(LOG, "Invalid idle reset '%s' — ignored (%s).", raw, typed.reason)
			pcall(dialog.block_alert, i18n.get("dialog.value_check.title"),
				ValueCheck.refusal_text(key, typed, i18n.get), ok_label)
			return false
		end
		local seconds = typed.value
		return commit_word_reset(require("settings.engine.keys").LEAF.IDLE_RESET_SECONDS, "set_idle_reset_seconds", seconds)
	end
	-- The cascade's longest chain: a fixed choice, drawn by the renderer from its declaration.
	local function current_cascade_max_arrows()
		if ctx.keymap and type(ctx.keymap.get_cascade_max_arrows) == "function" then
			return ctx.keymap.get_cascade_max_arrows()
		end
		return ctx.state.cascade_max_arrows
	end
	local ConfigKeys = require("settings.engine.keys")
	params_ctx.commands[ConfigKeys.COMMAND.CASCADE_MAX_ARROWS] = function(arrows)
		return commit_word_reset(ConfigKeys.LEAF.CASCADE_MAX_ARROWS, "set_cascade_max_arrows", arrows)
	end
	-- What a text typed by hand although a hotstring produces it does.
	params_ctx.commands[ConfigKeys.COMMAND.REMINDER_MODE] = function(mode)
		return commit_word_reset(ConfigKeys.LEAF.REMINDER_MODE, "set_reminder_mode", mode)
	end
	local function current_reminder_mode()
		if ctx.keymap and type(ctx.keymap.get_reminder_mode) == "function" then return ctx.keymap.get_reminder_mode() end
		return ctx.state[ConfigKeys.LEAF.REMINDER_MODE]
	end
	local magic_key_space = ctx.keymap and type(ctx.keymap.is_magic_key_space_enabled) == "function"
		and ctx.keymap.is_magic_key_space_enabled()
	params_ctx.commands[ConfigKeys.COMMAND.MAGIC_KEY_SPACE] = function()
		return commit_word_reset(ConfigKeys.LEAF.MAGIC_KEY_SPACE_ENABLED, "set_magic_key_space_enabled",
			not magic_key_space)
	end
	-- The Backspace undo and its window, plumbed as the click reset and the idle
	-- reset: the window is a fixed choice plus a free entry checked by the shared
	-- value check, which names the declared range in its refusal.
	local backspace_restore_enabled = ctx.keymap and type(ctx.keymap.is_backspace_restore_enabled) == "function"
		and ctx.keymap.is_backspace_restore_enabled()
	params_ctx.commands[ConfigKeys.COMMAND.BACKSPACE_RESTORE] = function()
		return commit_word_reset(ConfigKeys.LEAF.BACKSPACE_RESTORE_ENABLED, "set_backspace_restore_enabled",
			not backspace_restore_enabled)
	end
	local function current_backspace_restore_window()
		if ctx.keymap and type(ctx.keymap.get_backspace_restore_window_ms) == "function" then
			return ctx.keymap.get_backspace_restore_window_ms()
		end
		return ctx.state[ConfigKeys.LEAF.BACKSPACE_RESTORE_WINDOW_MS]
	end
	params_ctx.commands[ConfigKeys.COMMAND.BACKSPACE_RESTORE_WINDOW] = function(ms)
		return commit_word_reset(ConfigKeys.LEAF.BACKSPACE_RESTORE_WINDOW_MS, "set_backspace_restore_window_ms", ms)
	end
	params_ctx.commands["backspace_restore_window_custom"] = function()
		local current = current_backspace_restore_window()
		local ok_label = i18n.get("button.ok")
		local ok_p, btn, raw = pcall(dialog.text_prompt,
			i18n.get("menu.hotstrings.backspace_restore_window_title"),
			i18n.get("menu.hotstrings.backspace_restore_window_prompt"),
			type(current) == "number" and string.format("%d", current) or "",
			ok_label, i18n.get("button.cancel"))
		if not ok_p or btn ~= ok_label or type(raw) ~= "string" then return false end
		local key = ValueCheck.KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS
		-- A blank answer resets it to its default (maintainer decision PCK-13).
		local typed = ValueCheck.parse_entry(ValueCheck.declaration(key), raw, ManifestReader.default_for(key))
		if not typed.ok then
			Logger.warn(LOG, "Invalid Backspace restore window '%s' — ignored (%s).", raw, typed.reason)
			pcall(dialog.block_alert, i18n.get("dialog.value_check.title"),
				ValueCheck.refusal_text(key, typed, i18n.get), ok_label)
			return false
		end
		return commit_word_reset(ConfigKeys.LEAF.BACKSPACE_RESTORE_WINDOW_MS, "set_backspace_restore_window_ms",
			typed.value)
	end
	local click_enabled = ctx.keymap and type(ctx.keymap.is_click_resets_word_enabled) == "function"
		and ctx.keymap.is_click_resets_word_enabled()
	params_ctx.commands[require("settings.engine.keys").COMMAND.CLICK_RESETS_WORD] = function()
		return commit_word_reset(require("settings.engine.keys").LEAF.CLICK_RESETS_WORD, "set_click_resets_word", not click_enabled)
	end
	-- The arrow, shortcut and tap-hold checkboxes. Karabiner runs the tap-holds
	-- and marks their output for the keymap (observe_tap_hold_signal).
	local arrow_enabled = ctx.keymap and type(ctx.keymap.is_arrow_resets_word_enabled) == "function"
		and ctx.keymap.is_arrow_resets_word_enabled()
	params_ctx.commands[require("settings.engine.keys").COMMAND.ARROW_RESETS_WORD] = function()
		return commit_word_reset(require("settings.engine.keys").LEAF.ARROW_RESETS_WORD, "set_arrow_resets_word", not arrow_enabled)
	end
	local shortcut_enabled = ctx.keymap and type(ctx.keymap.is_shortcut_resets_word_enabled) == "function"
		and ctx.keymap.is_shortcut_resets_word_enabled()
	params_ctx.commands[require("settings.engine.keys").COMMAND.SHORTCUT_RESETS_WORD] = function()
		return commit_word_reset(require("settings.engine.keys").LEAF.SHORTCUT_RESETS_WORD, "set_shortcut_resets_word", not shortcut_enabled)
	end
	local tap_hold_enabled = ctx.keymap and type(ctx.keymap.is_tap_hold_resets_word_enabled) == "function"
		and ctx.keymap.is_tap_hold_resets_word_enabled()
	params_ctx.commands[require("settings.engine.keys").COMMAND.TAP_HOLD_RESETS_WORD] = function()
		return commit_word_reset(require("settings.engine.keys").LEAF.TAP_HOLD_RESETS_WORD, "set_tap_hold_resets_word", not tap_hold_enabled)
	end
	params_ctx.state_getters = {}
	for key, value in pairs(ctx.state_getters or {}) do params_ctx.state_getters[key] = value end
	params_ctx.state_getters["hotstrings_repeat_enabled"] = function() return repeat_enabled end
	params_ctx.state_getters[require("settings.engine.keys").KEY.HOTSTRINGS_IDLE_RESET_SECONDS] = current_idle_reset
	params_ctx.state_getters[ConfigKeys.KEY.HOTSTRINGS_CASCADE_MAX_ARROWS] = current_cascade_max_arrows
	params_ctx.state_getters[ConfigKeys.KEY.HOTSTRINGS_REMINDER_MODE] = current_reminder_mode
	params_ctx.state_getters["hotstrings_magic_key_space_enabled"] = function() return magic_key_space == true end
	local function rates_daily()
		return ctx.keymap ~= nil and type(ctx.keymap.is_quick_rates_daily) == "function" and ctx.keymap.is_quick_rates_daily()
	end
	params_ctx.commands[ConfigKeys.COMMAND.QUICK_RATES_DAILY] = function()
		return commit_word_reset(ConfigKeys.LEAF.QUICK_RATES_DAILY, "set_quick_rates_daily", not rates_daily())
	end
	params_ctx.state_getters["hotstrings_quick_rates_daily"] = rates_daily
	-- What « = » after a sum or a question does.
	require("hotstrings.engine.matcher.answers.rows").build(params_ctx, function(leaf)
		local read = ctx.keymap and ctx.keymap["get_" .. leaf]
		if type(read) == "function" then return read() end
		return ctx.state[leaf]
	end, function(leaf, mode) return commit_word_reset(leaf, "set_" .. leaf, mode) end)
	params_ctx.state_getters["hotstrings_backspace_restore_enabled"] = function() return backspace_restore_enabled == true end
	params_ctx.state_getters[ConfigKeys.KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS] = current_backspace_restore_window
	params_ctx.state_getters["hotstrings_click_resets_word"] = function() return click_enabled == true end
	params_ctx.state_getters["hotstrings_arrow_resets_word"] = function() return arrow_enabled == true end
	params_ctx.state_getters["hotstrings_shortcut_resets_word"] = function() return shortcut_enabled == true end
	params_ctx.state_getters["hotstrings_tap_hold_resets_word"] = function() return tap_hold_enabled == true end

	-- The manifest's rows for this group, dispatched by id, and then the two rows
	-- it does not describe.
	--
	-- The three ids below were declared for this driver and handled nowhere — not
	-- because the rows were missing, but because they were assembled by hand right
	-- here and the ids were never written down. That is the state the handler
	-- bijection ratchet counts, and it is worth being precise about how it misled:
	-- a first pass read "no driver names magic_key_config" as "no Lua driver can
	-- edit the magic key" and nearly restricted this very row out of the menu it
	-- has always been in.
	-- Named rows, not menu: a local called `menu` puts a bare `menu =` three lines
	-- above the separator below, which is the context token the rows-outside-the-
	-- renderer scan keys on — so the assignment alone made a separator read as a
	-- hand-built row. The name is better this way regardless.
	local rows = ManifestMenu.build("hotstrings_params_group", "HotstringsParams", {

	}, nil, params_ctx, {
		-- word_expanders is `type = "list"` in the manifest now, so the shared
		-- renderer materialises every row of the submenu from this data instead of
		-- this driver assembling the hs.menubar shape itself. Same provider shape
		-- as the other two drivers answer with.
		["word_expanders"] = function()
			if not exp_item then return {} end
			return { exp_item }
		end,
		-- `list` since 2026-08-07, for the same reason word_expanders became one:
		-- both Lua drivers built this identical tree of four switches themselves
		-- because `dynamic` handed the id straight back. The renderer materialises
		-- it from the data now.
		["preview_bubbles"] = function()
			if not bubble_item then return {} end
			return { bubble_item }
		end,
		-- `list` since 2026-08-07, with the same reasoning: the magic-key row and
		-- its reset were built three times from a declaration that named the slot.
		["magic_key_config"] = function()
			local source = magic_frame_snapshot(ManifestMenu)
			if not source then return {} end
			local items = ManifestMenu.template_rows("hotstrings_magic_trigger_frame", { magic_key_change = magic_key_action },
				{ magic_key_value = function() return magic_key_value end, magic_key_ready = function() return not hs_paused end }, {})
			if not items or not magic_frame_current(ManifestMenu, source) then return {} end
			if hs_paused then for _, item in ipairs(items) do item.action = nil end end
			return items
		end,
		-- `list` since 2026-08-07, the last row of this group to move.
		["delays_colors"] = function()
			if not delays_item then return {} end
			return { delays_item }
		end,
	})

	-- The caller renders the declared hotstrings_params parent around these native children.
	return { menu = rows }
end

return M

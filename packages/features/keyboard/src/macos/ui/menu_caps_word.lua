--- keyboard/ui/menu_caps_word.lua

--- ==============================================================================
--- MODULE: CapsWord Auto-Off Menu
--- DESCRIPTION:
--- Draws « CapsWord : désactivation automatique », declared by
--- caps_word_auto_off_group as on every driver: the delay choice, one checkbox
--- per hotstring delimiter (the shared catalogue's order, labels and
--- separators) and one per pointer kind of the manifest section. A change
--- applies to the CapsWord watcher at once, then is saved; a refused save
--- restores the state.
--- ==============================================================================

local M = {}

local i18n            = require("core.i18n.engine.i18n")
local ManifestMenu    = require("menu.engine.manifest_menu")
local CapsWordAutoOff = require("keyboard.engine.capsword_auto_off")
local CapsWordPolicy  = require("keyboard.engine.caps_word_auto_off")
local Manifest        = require("menu.engine.manifest_reader")

--- One checkbox per kind of a manifest section, in its order. A kind another
--- platform declares alone is drawn grayed with its reason.
--- @param state table Driver state.
--- @param commit function Stores one leaf, fn(key, value) -> boolean.
--- @param section string Dotted manifest section.
--- @param key string Menu-state key of the kind table.
--- @return table rows
local function kind_rows(state, commit, section, key)
	local rows = {}
	for _, entry in ipairs(Manifest.declared_section_entries(section)) do
		local kind = entry.id
		if type(state[key][kind]) == "boolean" then
			rows[#rows + 1] = {
				label = i18n.get(entry.description_key),
				checked = state[key][kind] == true or nil,
				action = function()
					local kinds = {}
					for id, enabled in pairs(state[key]) do kinds[id] = enabled end
					kinds[kind] = not kinds[kind]
					return commit(key, kinds)
				end,
			}
		else
			rows[#rows + 1] = { label = i18n.get(entry.description_key), disabled = true,
				disabled_reason_key = entry.reason_key }
		end
	end
	return rows
end

--- The provider lists of the group: one checkbox per delimiter, one per key
--- kind, then one per pointer kind. The count of the group title reads the same rows.
--- @param state table Driver state.
--- @param commit function|nil Stores one leaf, fn(key, value) -> boolean; a clicked
---   row calls it, so a caller that only reads the ticks gives none.
--- @return table providers
local function providers_for(state, commit)
	return {
		["caps_word_terminators"] = function()
			local rows, checked = {}, {}
			for _, key in ipairs(state[CapsWordAutoOff.TERMINATORS_KEY] or {}) do checked[key] = true end
			for _, row in ipairs(CapsWordPolicy.terminator_rows()) do
				if row.separator then
					local boundary = ManifestMenu.template_rows("hotstrings_parameter_boundary", {}, {}, {})
					if not boundary then return {} end
					for _, separator in ipairs(boundary) do rows[#rows + 1] = separator end
				else
					rows[#rows + 1] = {
						-- The star delimiter is the literal built-in ★ on every OS, as the
						-- policy reads it: the caption never takes a renamed magic key (CWS-002).
						label = i18n.get(row.label_key),
						checked = checked[row.key] or nil,
						action = function()
							local list = CapsWordPolicy.with_terminator(
								state[CapsWordAutoOff.TERMINATORS_KEY], row.key, not checked[row.key])
							if not list then return false end
							return commit(CapsWordAutoOff.TERMINATORS_KEY, list)
						end,
					}
				end
			end
			return rows
		end,
		["caps_word_key_kinds"] = function()
			return kind_rows(state, commit, "shortcuts.caps_word.keys", CapsWordAutoOff.KEYS_KEY)
		end,
		["caps_word_pointer_kinds"] = function()
			return kind_rows(state, commit, "shortcuts.caps_word.pointer", CapsWordAutoOff.POINTER_KEY)
		end,
	}
end

--- How many rows of the group are ticked: the delimiters, key kinds and pointer
--- kinds that end CapsWord now, counted in its « (n) » title. The delay is not counted.
--- It reads the settings in force, which a menu state built before the owner's
--- defaults leaves untouched (menu.ui.builder.state), through the same rows.
--- @return number count
function M.enabled_count()
	local count = 0
	local values = CapsWordAutoOff.current_values()
	for _, provider in pairs(providers_for(values)) do
		for _, row in ipairs(provider() or {}) do
			if row.checked == true then count = count + 1 end
		end
	end
	return count
end

--- Builds the group's rows.
--- @param ctx table Menu context (state, save_prefs, updateMenu, state_getters).
--- @return table|nil rows Rendered rows for the group.
function M.build(ctx)
	local state = ctx.state
	local function commit(key, value)
		local previous = state[key]
		state[key] = value
		if CapsWordAutoOff.apply_state(state) ~= true then
			state[key] = previous
			return false
		end
		if ctx.save_prefs() ~= true then
			state[key] = previous
			CapsWordAutoOff.apply_state(state)
			return false
		end
		ctx.updateMenu()
		return true
	end
	local render_ctx = {}
	for key, value in pairs(ctx) do render_ctx[key] = value end
	render_ctx.commands = {
		[require("settings._generated.keys").COMMAND.CAPS_WORD_IDLE_TIMEOUT] = function(seconds) return commit(CapsWordAutoOff.IDLE_KEY, seconds) end,
	}
	render_ctx.state_getters = {}
	for key, value in pairs(ctx.state_getters or {}) do render_ctx.state_getters[key] = value end
	render_ctx.state_getters[require("settings._generated.keys").KEY.SHORTCUTS_CAPS_WORD_IDLE_TIMEOUT_SECONDS] = function()
		return state[CapsWordAutoOff.IDLE_KEY]
	end
	local providers = providers_for(state, commit)
	return ManifestMenu.build("caps_word_auto_off_group", "Shortcuts", nil, nil, render_ctx, providers)
end

return M

--- tests/support/hotstrings/menu_world/keymap.lua

--- ==============================================================================
--- MODULE: Hotstring Menu World — Keymap Double
--- DESCRIPTION:
--- A stateful stand-in for the keymap engine the hotstring menus drive: groups,
--- sections, the word-reset settings and the delimiters, which are the real
--- terminator owner. Every call is journaled, and any method can be told to
--- refuse so a menu row's refusal path is observable.
---
--- FEATURES & RATIONALE:
--- 1. A menu row is judged by the state the engine is left in, never by which
---    helper the menu happened to call.
--- 2. The real delimiter owner answers, so adding, removing and validating a
---    delimiter behaves as it does for a user.
--- ==============================================================================

local M = {}

-- Value settings read and written through a getter and a setter of the engine.
local SETTINGS = {
	{ "idle_reset", "get_idle_reset_seconds", "set_idle_reset_seconds", 5 },
	{ "cascade", "get_cascade_max_arrows", "set_cascade_max_arrows", 2 },
	{ "reminder", "get_reminder_mode", "set_reminder_mode", "strict" },
	{ "restore_window", "get_backspace_restore_window_ms", "set_backspace_restore_window_ms", 2000 },
	{ "magic_key_space", "is_magic_key_space_enabled", "set_magic_key_space_enabled", false },
	{ "quick_rates_daily", "is_quick_rates_daily", "set_quick_rates_daily", false },
	{ "typed_sums", "get_typed_sums", "set_typed_sums", "write" },
	{ "quick_units", "get_quick_units", "set_quick_units", "write" },
	{ "quick_currencies", "get_quick_currencies", "set_quick_currencies", "write" },
	{ "quick_times", "get_quick_times", "set_quick_times", "write" },
	{ "quick_dates", "get_quick_dates", "set_quick_dates", "write" },
	{ "quick_numbers", "get_quick_numbers", "set_quick_numbers", "write" },
	{ "restore", "is_backspace_restore_enabled", "set_backspace_restore_enabled", false },
	{ "click", "is_click_resets_word_enabled", "set_click_resets_word", false },
	{ "arrow", "is_arrow_resets_word_enabled", "set_arrow_resets_word", false },
	{ "shortcut", "is_shortcut_resets_word_enabled", "set_shortcut_resets_word", false },
	{ "tap_hold", "is_tap_hold_resets_word_enabled", "set_tap_hold_resets_word", false },
	{ "repeat_key", "is_repeat_feature_enabled", "set_repeat_feature_enabled", false },
}

local DELIMITER_METHODS = {
	"get_terminator_defs", "is_terminator_enabled", "is_terminator_consume", "set_terminator_enabled",
	"set_terminators_enabled", "set_terminators_consume", "add_custom_terminator", "remove_custom_terminator",
}

local function delimiters()
	package.loaded["layouts.engine.layers.terminators"] = nil
	package.loaded["layouts.engine.layers.terminators_catalogue"] = nil
	return require("layouts.engine.layers.terminators")
end

--- Adds the group and section registry, and the writes over it.
--- @param km table The engine double.
--- @param guarded function Journals and refuses a named operation.
local function add_registry(km, guarded)
	--- Registers a group with its sections, in catalogue order.
	function km.add_group(name, sections, enabled)
		km.sections[name], km.groups[name] = sections, enabled ~= false
	end
	function km.get_sections(name) return km.sections[name] end
	function km.list_groups() return km.groups end
	function km.get_meta_description(name) return km.descriptions[name] end
	function km.is_group_enabled(name) return km.groups[name] end
	function km.is_section_enabled(group, section) return not km.off[group .. "/" .. section] end

	local function set_section(group, section, enabled)
		km.off[group .. "/" .. section] = not enabled or nil
		return true
	end
	guarded("enable_section", function(group, section) return set_section(group, section, true) end)
	guarded("disable_section", function(group, section) return set_section(group, section, false) end)
	guarded("start", function() km.started = true return true end)
	guarded("stop", function() km.started = false return true end)
	guarded("enable_group", function(name) km.groups[name] = true return true end)
	guarded("disable_group", function(name) km.groups[name] = false return true end)
	guarded("set_delay", function(key, seconds) km.delays[key] = seconds return true end)
	guarded("set_trigger_char", function(value) km.values.trigger = value return true end)
	guarded("set_groups_sections_enabled", function(changes, enabled, publish)
		if publish and publish() ~= true then return false end
		for _, change in ipairs(changes) do
			if change.group_enabled ~= nil then km.groups[change.name] = change.group_enabled end
			for _, section in ipairs(change.sections) do set_section(change.name, section, enabled) end
		end
		return true
	end)
	guarded("set_category_scope_enabled", function(names, enabled, publish, excluded)
		if publish() ~= true then return false end
		for _, name in ipairs(names) do
			km.groups[name] = enabled
			for _, section in ipairs(km.sections[name] or {}) do
				if type(section) == "table" and not (excluded and excluded[name] and excluded[name][section.name]) then
					set_section(name, section.name, enabled)
				end
			end
		end
		return true
	end)
end

--- Creates a fresh engine double.
--- @return table keymap Its `log`, `refuse`, `throw`, `values` and `groups` fields are the controls.
function M.new()
	local Terminators = delimiters()
	local km = { log = {}, refuse = {}, throw = {}, values = {}, groups = {}, sections = {}, off = {},
		delays = {}, descriptions = {} }
	km.DELAYS_DEFAULT = { STAR_TRIGGER = 0.75, autocorrection = 0.5, llm_prediction = 0.6, dynamichotstrings = 1.5 }
	km.DEFAULT_STATE = { expansion_delay = 0.9 }

	-- Journals the call; a refused or throwing method changes nothing.
	local function guarded(name, body)
		km[name] = function(...)
			km.log[#km.log + 1] = { name, ... }
			if km.throw[name] then error(name .. " failed", 0) end
			if km.refuse[name] then return false end
			return body(...)
		end
	end

	-- A suite adds its own operations with the same journal and refusal switches.
	km.guard = guarded
	for _, setting in ipairs(SETTINGS) do
		local field, getter, setter, default = setting[1], setting[2], setting[3], setting[4]
		km.values[field] = default
		km[getter] = function() return km.values[field] end
		guarded(setter, function(value)
			km.values[field] = value
			return true
		end)
	end
	for _, name in ipairs(DELIMITER_METHODS) do
		if name:find("^is_") or name:find("^get_") then
			km[name] = Terminators[name]
		else
			guarded(name, function(...)
				local answer = Terminators[name](...)
				return answer == nil or answer
			end)
		end
	end

	add_registry(km, guarded)

	--- How many journaled calls name this method.
	function km.count(name)
		local total = 0
		for _, call in ipairs(km.log) do
			if call[1] == name then total = total + 1 end
		end
		return total
	end

	return km
end

return M

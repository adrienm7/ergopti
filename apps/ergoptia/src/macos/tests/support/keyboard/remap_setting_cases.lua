--- tests/support/keyboard/remap_setting_cases.lua

--- ==============================================================================
--- MODULE: Remap Setting Cases
--- DESCRIPTION:
--- Every setting one call of the remap bridge writes: how it is set and read,
--- the leaf of the settings file the user named, and what the file receives.
--- The tests of a committed, refused or early setter all run over this table.
--- ==============================================================================

local M = {}

--- The tap-dance slot the tests declare, as shared_file.toml declares its own.
M.DANCE_FIELD = "double_tap"

local KEY, COMBO = "left_shift", "left_shift+right_shift"

--- One case. `reset` is the answer of the reader before any write, `early` its
--- answer before the bridge is initialized.
local function case(set, get, value, options)
	options.set, options.get, options.value = set, get, value
	options.arguments = options.arguments or {}
	return options
end

--- Reads one binding slot of a saved payload.
local function binding(section, id, slot)
	return function(payload) return payload[section][id][slot] end
end

M.CASES = {
	case("set_tap_action", "get_tap_action", "escape", { arguments = { KEY }, reset = "none", early = "none",
		leaf = "tap_holds.config.left_shift", saved = binding("tap_hold_config", KEY, "tap") }),
	case("set_hold_action", "get_hold_action", "shift", { arguments = { KEY }, reset = "none", early = "none",
		leaf = "tap_holds.config.left_shift", saved = binding("tap_hold_config", KEY, "hold") }),
	case("set_dance_slot", "get_dance_slot", "copy", { arguments = { KEY, M.DANCE_FIELD }, reset = "none",
		early = "none", leaf = "tap_holds.config.left_shift", saved = binding("tap_hold_config", KEY, M.DANCE_FIELD) }),
	case("set_tap_timeout", "get_tap_timeout", 320, { arguments = { KEY },
		leaf = "tap_holds.config.left_shift", saved = binding("tap_hold_config", KEY, "timeout_ms") }),
	case("set_combo_tap_action", "get_combo_tap_action", "escape", { arguments = { COMBO }, reset = "none",
		early = "none", leaf = "mod_combos.config." .. COMBO, saved = binding("mod_combos_config", COMBO, "tap") }),
	case("set_combo_hold_action", "get_combo_hold_action", "shift", { arguments = { COMBO }, reset = "none",
		early = "none", leaf = "mod_combos.config." .. COMBO, saved = binding("mod_combos_config", COMBO, "hold") }),
	case("set_combo_combo_action", "get_combo_combo_action", "copy", { arguments = { COMBO }, reset = "none",
		early = "none", leaf = "mod_combos.config." .. COMBO, saved = binding("mod_combos_config", COMBO, "combo") }),
	case("set_tap_hold_timeout", "get_tap_hold_timeout", 250, { reset = 200, leaf = "tap_holds.timeout_ms",
		saved = function(payload) return payload.tap_hold_timeout_ms end }),
	case("set_lone_modifier_tap_max_ms", "get_lone_modifier_tap_max_ms", 150, {
		leaf = "tap_holds.lone_modifier_tap_max_ms",
		saved = function(payload) return payload.lone_modifier_tap_max_ms end }),
	case("set_sticky_timeout", "get_sticky_timeout", 1500, { reset = 1000, leaf = "tap_holds.sticky_timeout_ms",
		saved = function(payload) return payload.sticky_timeout_ms end }),
	case("set_simultaneous_threshold", "get_simultaneous_threshold", 70, { reset = 50,
		leaf = "mod_combos.simultaneous_threshold_ms",
		saved = function(payload) return payload.simultaneous_threshold_ms end }),
	case("set_combo_symmetric", "get_combo_symmetric", true, { reset = false, early = false,
		leaf = "mod_combos.symmetric", saved = function(payload) return payload.combo_symmetric end }),
	case("set_tap_holds_enabled", "get_tap_holds_enabled", false, { reset = true, early = false,
		leaf = "tap_holds.enabled", saved = function(payload) return payload.tap_holds_enabled end }),
	case("set_key_combinations_enabled", "get_key_combinations_enabled", false, { reset = true, early = false,
		leaf = "category_enabled.key_combinations",
		saved = function(payload) return payload.key_combinations_enabled end }),
	-- The consent has no leaf of its own: no obsolete spelling may be replaced by it.
	case("set_close_other_instances", "get_close_other_instances", true, { reset = false, early = false,
		saved = function(payload) return payload.close_other_instances end }),
}

--- Writes one case.
--- @param remap table The bridge.
--- @param case table One of M.CASES.
--- @param value any Value to write, the case's own when omitted.
--- @return any answer
function M.write(remap, case, value)
	local arguments = { table.unpack(case.arguments) }
	if value == nil then value = case.value end
	arguments[#arguments + 1] = value
	return remap[case.set](table.unpack(arguments))
end

--- Reads one case.
--- @param remap table The bridge.
--- @param case table One of M.CASES.
--- @return any value
function M.read(remap, case)
	return remap[case.get](table.unpack(case.arguments))
end

--- Declares the tap-dance slot in the shipped defaults the bridge reads.
function M.declare_dance_field()
	package.loaded["keyboard.engine.runtime.defaults"].tap_dance_fields = { all = { M.DANCE_FIELD }, max_count = 2 }
end

return M

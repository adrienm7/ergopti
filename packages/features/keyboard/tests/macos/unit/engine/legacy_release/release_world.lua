--- tests/unit/keyboard/engine/legacy_release/release_world.lua

--- ==============================================================================
--- MODULE: Settings Replayed In Every Older Release
--- DESCRIPTION:
--- One set of settings that uses every kind of rule an older release deployed:
--- a one-shot modifier, a letter of the layout, a delay, a pair with its chord
--- and the script-control keys.
--- ==============================================================================

local Releases = require("keyboard.engine.runtime.legacy_release_fixtures")
local World    = require("tests.unit.keyboard.engine.generator_build.world")

local M = {}

--- The settings: Command one-shot or plain, Tab, Space unbound, and their pair.
--- @return table state
function M.state()
	return {
		tap_hold_config = {
			left_command = { tap = "sticky_shift", hold = "shift", timeout_ms = 300 },
			tab = { tap = "letter", hold = "altgr" },
		},
		mod_combos_config = { Pair = { tap = "escape", hold = "open", combo = "open" } },
	}
end

--- What a release was given besides the settings.
--- @return table context
function M.context()
	local files, actions = World.files(), World.actions()
	actions[#actions + 1] = { id = "sticky_shift", label = "One-shot", karabiner_to = { { key_code = "f1" } } }
	actions[#actions + 1] = { id = "letter", label = "Letter", karabiner_to = {}, logical_char = "é",
		karabiner_modifiers = { "left_shift" } }
	-- An action whose id is an empty text: an unbound key must never take it.
	actions[#actions + 1] = { id = "", label = "Nameless", karabiner_to = { { key_code = "left_shift" } } }
	local pair = World.pair("Pair", "left_command", "tab")
	pair.from.modifiers = { optional = { "fn" } }
	return {
		available_actions = actions, mod_combos = { pair }, non_canonical = {},
		tap_hold_keys = { World.key("left_command", "Command"), World.key("tab", "Tab key"), World.key("spacebar", "Space") },
		capsword = files["capsword.json"], layer_keys = files["legacy_layer_keys.json"], combos = files["combos.json"],
		physical_log_path = "/O'Neil/karabiner_kc.log", script_control_slots = {
			{ from_key = "return_or_enter", sentinel = "f13" }, { from_key = "escape", sentinel = "f15" } },
	}
end

--- The rules every replayed release deployed from these settings.
--- @param state table Settings.
--- @param symmetric boolean Whether both halves of a pair are one.
--- @param context table|nil What the release was given; M.context() by default.
--- @return table[] built Array of { id, rules }, oldest release first.
function M.every_release(state, symmetric, context)
	local built = {}
	for index, release in ipairs(Releases.release_metadata()) do
		built[index] = { id = release.id,
			rules = assert(Releases.build_normal_candidate(release.id, state, symmetric, context or M.context())) }
	end
	return built
end

--- Puts the one letter of the settings, Tab's tap, on a key, as a layout did.
--- @param rules table Rules of one release, changed in place.
--- @param key string Physical key.
--- @return table rules The same ones.
function M.typed_on(rules, key)
	local tab = rules[#rules - 1].manipulators[1]
	assert(tab.to_if_alone[1].modifiers[1] == "left_shift", "Tab types its letter with Shift")
	tab.to_if_alone[1].key_code = key
	return rules
end

return M

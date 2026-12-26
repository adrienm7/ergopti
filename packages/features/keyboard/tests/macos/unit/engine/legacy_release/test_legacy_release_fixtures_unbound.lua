--- tests/unit/keyboard/engine/legacy_release/test_legacy_release_fixtures_unbound.lua

--- ==============================================================================
--- MODULE: What an Unbound Key or Pair Had in an Older Release
--- DESCRIPTION:
--- A key or a pair the user never bound took the empty action, never another
--- one of the catalogue, not even one whose id is an empty text.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Releases = require("keyboard.engine.runtime.legacy_release_fixtures")
local World    = require("tests.unit.keyboard.engine.generator_build.world")

local NAMELESS = { id = "", label = "Nameless", karabiner_to = { { key_code = "left_shift" } } }

--- The rules every replayed release deployed for Command, Tab and their pair,
--- beside an action whose id is an empty text.
--- @param state table { tap_hold_config, mod_combos_config }.
--- @param symmetric boolean Whether both halves of a pair are one.
--- @param check function fn(lines, release_id) reading the rules after the fixed first one.
local function each_release(state, symmetric, check)
	for _, release in ipairs(Releases.release_metadata()) do
		local files, actions = World.files(), World.actions()
		actions[#actions + 1] = NAMELESS
		local rules = assert(Releases.build_normal_candidate(release.id, state, symmetric, {
			available_actions = actions, tap_hold_keys = { World.key("left_command", "Command"), World.key("tab", "Tab key") },
			mod_combos = { World.pair("Pair", "left_command", "tab") }, non_canonical = { Pair = true },
			capsword = files["capsword.json"], layer_keys = files["legacy_layer_keys.json"], combos = files["combos.json"],
			script_control_slots = {}, physical_log_path = "/config/metrics/karabiner_kc.log",
		}))
		local descriptions = {}
		for index = 2, #rules do descriptions[#descriptions + 1] = rules[index].description end
		check(descriptions, release.id, rules)
	end
end

helpers.describe("an unbound key or pair of an older release", function()
	helpers.it("had the empty action, never a nameless one", function()
		each_release({ tap_hold_config = {}, mod_combos_config = {} }, false, function(descriptions, id)
			helpers.assert_eq(descriptions, { "Old layer", "Remaps", "Command: passthrough (variable tracked)",
				"Tab key: passthrough (variable tracked)" }, id)
		end)
	end)

	helpers.it("consumed no modifier for a first key without a hold", function()
		each_release({ tap_hold_config = {}, mod_combos_config = { Pair = { tap = "escape" } } }, false,
			function(descriptions, id, rules)
				helpers.assert_eq(descriptions[1], "Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]", id)
				helpers.assert_eq(rules[2].manipulators[1].from.modifiers, { optional = { "any" } }, id)
			end)
	end)

	helpers.it("lost its chord to the other half, without taking a nameless one", function()
		each_release({ tap_hold_config = {}, mod_combos_config = { Pair = { combo = "open" } } }, true,
			function(descriptions, id) helpers.assert_eq(descriptions[1], "Old layer", id) end)
	end)
end)

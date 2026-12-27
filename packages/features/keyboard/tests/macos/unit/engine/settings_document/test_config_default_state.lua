--- tests/unit/keyboard/engine/settings_document/test_config_default_state.lua

--- ==============================================================================
--- MODULE: The Remap State Nobody Set Yet
--- DESCRIPTION:
--- The neutral state binds nothing; the recommended one takes the shipped slots
--- and says which keys and combinations have none. Two combinations of the same
--- keys in opposite order are one: the later is not canonical.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.settings_document.settings_world")

local KEYS = { { id = "left_shift" }, { id = "no_such_key" } }
local COMBOS = { { id = "esc_tab" }, { id = "no_such_combo" } }
local NOTHING = { combo = "none", tap = "none", hold = "none" }

helpers.describe("Remap states: neutral and recommended (config-default-state)", function()
	helpers.it("binds nothing and says nothing in the neutral state", function()
		World.with(nil, nil, function(world)
			local state = world.config.build_default_state(KEYS, COMBOS)
			helpers.assert_eq(state, { enabled = true, tap_holds_enabled = false,
				tap_hold_config = { left_shift = { tap = "none", hold = "none" }, no_such_key = { tap = "none", hold = "none" } },
				mod_combos_config = { esc_tab = NOTHING, no_such_combo = NOTHING },
				tap_hold_timeout_ms = 200, lone_modifier_tap_max_ms = 500, sticky_timeout_ms = 2000,
				simultaneous_threshold_ms = 100, combo_symmetric = false })
			helpers.assert_eq(World.said(world), {})
		end)
	end)

	helpers.it("takes the shipped slots in the recommended state and names what has none", function()
		World.with(nil, nil, function(world)
			local shipped = require("keyboard.engine.runtime.defaults")
			local kept = shipped.combos.esc_tab
			shipped.combos.esc_tab = { "paste", "copy", "ctrl" }
			local ok, state = pcall(world.config.build_recommended_state, KEYS, COMBOS)
			shipped.combos.esc_tab = kept
			helpers.assert_true(ok, tostring(state))
			helpers.assert_eq(state.tap_hold_config, {
				left_shift = require("keyboard.engine.runtime.key_binding").recommended("left_shift"),
				no_such_key = { tap = "none", hold = "none" } })
			helpers.assert_eq(state.tap_hold_config.left_shift.tap, "copy")
			helpers.assert_eq(state.mod_combos_config,
				{ esc_tab = { combo = "paste", tap = "copy", hold = "ctrl" }, no_such_combo = NOTHING })
			helpers.assert_eq(state.tap_holds_enabled, true)
			helpers.assert_eq(World.said(world), {
				"warn karabiner No default entry for key 'no_such_key' in the shared tap-hold defaults (defaults.toml) — using none/none.",
				"warn karabiner No default entry for combo 'no_such_combo' in the shared tap-hold defaults (defaults.toml) — using none/none/none.",
			})
		end)
	end)
end)

--- One combination of two keys.
local function pair(id, first, second)
	return { id = id, from = { simultaneous = { { key_code = first }, { key_code = second } } } }
end

helpers.describe("Remap states: canonical combinations (config-default-state)", function()
	helpers.it("marks the later of two combinations of the same keys, and says of which", function()
		World.with(nil, nil, function(world)
			local marked = world.config.compute_non_canonical_combos({ pair("ab", "a", "b"), pair("ab_again", "a", "b"),
				pair("ba", "b", "a"), pair("cd", "c", "d"), { id = "none" }, { id = "odd", from = { simultaneous = "x" } },
				{ id = "three", from = { simultaneous = { { key_code = "d" }, { key_code = "c" }, { key_code = "e" } } } } })
			helpers.assert_eq(marked, { ba = true })
			helpers.assert_eq(World.said(world), { "debug karabiner Non-canonical combo: 'ba' (reverse of 'ab').",
				"debug karabiner Non-canonical combos computed: 1." })
		end)
	end)

	helpers.it("compares a combination that names one key only", function()
		World.with(nil, nil, function(world)
			helpers.assert_eq(world.config.compute_non_canonical_combos({ pair("first", nil, "a"), pair("second", "a", nil) }),
				{ second = true })
			helpers.assert_eq(world.config.compute_non_canonical_combos({ pair("first", "a", nil), pair("second", nil, "a") }),
				{ second = true })
		end)
	end)
end)

--- tests/unit/keyboard/engine/generator/test_game_tap_holds.lua

--- ==============================================================================
--- MODULE: Tap-Holds Skipped In The Listed Games
--- DESCRIPTION:
--- Builds the real rule graph from the shipped catalogues with games listed in
--- layout.game_keys_apps (state.game_apps): every tap-hold rule the Tap-Holds
--- switch owns gains a frontmost_application_unless condition naming them,
--- anchored and escaped; the right-Command rule (AltGr, the script chords) and
--- the other rules do not. Without a game the graph carries no such condition.
---
--- ROOT CAUSE ENCODED:
--- Windows (_TapHoldGameSkips) and Linux (tap_hold_manager.set_game) skipped
--- the tap-holds in a game; on macOS the tap-holds are Karabiner rules, which
--- ran in every application, so a held game key waited for the hold delay.
--- ==============================================================================

local helpers    = require("tests.helpers")
local SourceFile = require("tests.support.source_file")

local TOKEN    = "0123456789abcdef0123456789abcdef"
local DATA_DIR = helpers.driver_root() .. "keyboard/data/"

--- The game conditions a manipulator carries.
local function game_conditions(manipulator)
	local found = {}
	for _, condition in ipairs(manipulator.conditions or {}) do
		if condition.type == "frontmost_application_unless" then found[#found + 1] = condition end
	end
	return found
end

helpers.with_fresh_modules({
	"core.fs.adapters.file_system",
	"settings.engine.paths",
	"platform.input.keycodes",
	"core.logger.engine.logger",
	"core.text.engine.toml.codec",
	"keyboard.engine.runtime.config",
	"keyboard.engine.runtime.generator",
	"layouts.engine.registry.registry",
	"core.text.engine.toml_codec",
}, function()
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["settings.engine.paths"] = {
		get_config_dir = function() return "/tmp/ergopti_test" end,
	}
	package.loaded["platform.input.keycodes"] = {
		to_name                 = function(code) return "key_" .. tostring(code) end,
		F13_KARABINER_RETURN    = 105,
		F14_KARABINER_BACKSPACE = 107,
		F15_KARABINER_ESCAPE    = 113,
		F20_LAYER_NAV_ENTERED   = 90,
		F19_LAYER_NAV_EXITED    = 80,
	}
	local toml_stub = { encode = function() return "" end, decode = function() return {} end }
	package.loaded["core.text.engine.toml_codec"] = toml_stub
	package.loaded["core.text.engine.toml.codec"] = toml_stub
	package.loaded["core.fs.adapters.file_system"] = {
		read = SourceFile.read,
		read_with_status = function(path) return SourceFile.read(path), "ok" end,
	}
	package.loaded["layouts.engine.registry.registry"] = require("tests.support.active_layout_registry_fixture").new("ergopti", "iso")

	local Config    = helpers.load_with_stubs("keyboard.engine.runtime.config")
	local Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
	local ScriptChordRules = require("keyboard.engine.layers.script_chord_rules")

	local actions = assert(Config.load_available_actions(DATA_DIR .. "actions.json"))
	local keys    = assert(Config.load_tap_hold_keys(DATA_DIR .. "tap_hold_keys.json"))
	local combos  = assert(Config.load_mod_combos(DATA_DIR .. "mod_combos.json"))
	local non_canonical = Config.compute_non_canonical_combos(combos)

	--- The generated rules of the default state with these games and switch.
	local function rules_of(games, tap_holds)
		local state = Config.build_default_state(keys, combos)
		state.game_apps = games
		state.tap_holds_enabled = tap_holds
		local config, err = Generator.build_karabiner_json(
			state, actions, keys, combos, non_canonical, DATA_DIR, TOKEN)
		assert(config, "generation failed: " .. tostring(err))
		return config.profiles[1].complex_modifications.rules
	end

	--- The key codes whose rules carry the game condition, and the conditions.
	local function narrowed(rules)
		local by_key, conditions = {}, {}
		for _, rule in ipairs(rules) do
			for _, manipulator in ipairs(rule.manipulators or {}) do
				local found = game_conditions(manipulator)
				if #found > 0 then
					by_key[manipulator.from and manipulator.from.key_code or "?"] = true
					for _, condition in ipairs(found) do conditions[#conditions + 1] = condition end
				end
			end
		end
		return by_key, conditions
	end

	helpers.describe("Karabiner tap-holds skip the listed games", function()
		helpers.it("narrows every tap-hold rule to the applications that are no game (generator-game-tap-holds)", function()
			local rules = rules_of({ "com.mojang.minecraft", "com.valve.cs2", "com.mojang.minecraft" }, nil)
			local by_key, conditions = narrowed(rules)
			helpers.assert_true(#conditions > 0, "the tap-hold rules must name the games")
			for _, key_def in ipairs(keys) do
				local key_code = key_def.from.key_code
				if key_code ~= ScriptChordRules.HOLDER_KEY then
					helpers.assert_true(by_key[key_code] == true, "the tap-hold rule of " .. key_code .. " must skip the games")
				end
			end
			helpers.assert_true(by_key[ScriptChordRules.HOLDER_KEY] == nil,
				"the right-Command rule keeps AltGr and the script chords in a game")
			for _, condition in ipairs(conditions) do
				helpers.assert_eq(table.concat(condition.bundle_identifiers, " "),
					"^com\\.mojang\\.minecraft$ ^com\\.valve\\.cs2$", "anchored, escaped, sorted, once each")
			end
			-- Each manipulator owns its list: an aliased table is a graph Karabiner's
			-- encoder and the managed-rule validator refuse.
			helpers.assert_true(#conditions < 2 or conditions[1].bundle_identifiers ~= conditions[2].bundle_identifiers)
		end)

		helpers.it("leaves the graph alone without a game or with the Tap-Holds off (generator-game-tap-holds-none)", function()
			local _, none = narrowed(rules_of(nil, nil))
			helpers.assert_eq(#none, 0)
			local _, empty = narrowed(rules_of({}, nil))
			helpers.assert_eq(#empty, 0)
			local _, off = narrowed(rules_of({ "com.valve.cs2" }, false))
			helpers.assert_eq(#off, 0, "with the Tap-Holds off no tap-hold rule is left to narrow")
		end)

		helpers.it("escapes and anchors a bundle identifier (generator-game-bundle-patterns)", function()
			helpers.assert_eq(table.concat(Generator.game_bundle_patterns({ "com.a+b.Game(1)" }), " "),
				"^com\\.a\\+b\\.Game\\(1\\)$")
			helpers.assert_eq(pcall(Generator.game_bundle_patterns, { 3 }), false)
		end)
	end)
end)

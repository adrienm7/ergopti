--- tests/unit/hotstrings/engine/expander/synthetic/test_one_shot_shift_sentinel_fn.lua

--- ==============================================================================
--- MODULE: One-shot Shift Sentinel Under the Fn Flag
--- DESCRIPTION:
--- macOS sets the Fn flag (kCGEventFlagMaskSecondaryFn) on every function-key
--- event, so the F20 Karabiner posts for a one-shot Shift tap reaches the keymap
--- tap as Ctrl + Option + Fn. The tag decode read Fn as an extra hand modifier:
--- no tag matched, the tap armed nothing and was published as a navigation
--- layer entry, so only a letter rolled under the key's held Shift came out
--- capitalised (one-shot-sentinel-fn). The real generator builds the rules and
--- the Karabiner v16 model replays them.
--- ==============================================================================

local helpers        = require("tests.helpers")
local KarabinerModel = require("tests.support.karabiner_model")
local SourceFile     = require("tests.support.source_file")

local TOKEN    = "0123456789abcdef0123456789abcdef"
local DATA_DIR = helpers.driver_root() .. "keyboard/data/"
local F20      = 90

--- The Quartz flags macOS delivers for a Karabiner emission: the pressed
--- modifiers, plus Fn on a function key (F20 is one).
--- @param emission table Karabiner model emission.
--- @return table flags
local function quartz_flags(emission)
	local physical = emission.flags or {}
	return {
		ctrl  = physical.left_control == true or physical.right_control == true,
		alt   = physical.left_option == true or physical.right_option == true,
		shift = physical.left_shift == true or physical.right_shift == true,
		cmd   = physical.left_command == true or physical.right_command == true,
		fn    = true,
	}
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
	"hotstrings.engine.expander.control_sentinels",
	"layouts.engine.layers.control_signals",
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
		F20_LAYER_NAV_ENTERED   = F20,
		F19_LAYER_NAV_EXITED    = 80,
	}
	-- The headless runner has no native TOML codec; the catalogues read here are JSON.
	local toml_stub = { encode = function() return "" end, decode = function() return {} end }
	package.loaded["core.text.engine.toml_codec"] = toml_stub
	package.loaded["core.text.engine.toml.codec"] = toml_stub
	package.loaded["core.fs.adapters.file_system"] = {
		read = SourceFile.read,
		read_with_status = function(path) return SourceFile.read(path), "ok" end,
	}
	package.loaded["layouts.engine.registry.registry"] =
		require("tests.support.active_layout_registry_fixture").new("ergopti", "iso")

	local Config    = helpers.load_with_stubs("keyboard.engine.runtime.config")
	local Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
	local actions = assert(Config.load_available_actions(DATA_DIR .. "actions.json"))
	local keys    = assert(Config.load_tap_hold_keys(DATA_DIR .. "tap_hold_keys.json"))
	local combos  = assert(Config.load_mod_combos(DATA_DIR .. "mod_combos.json"))

	--- The F20 emissions of a quick right_option tap under the shipped preset.
	--- @return table emissions
	local function one_shot_tap_f20()
		local state = Config.build_default_state(keys, combos)
		state.tap_holds_enabled = true
		state.tap_hold_config.right_option = { tap = "sticky_shift", hold = "shift" }
		local config, err = Generator.build_karabiner_json(state, actions, keys, combos,
			Config.compute_non_canonical_combos(combos), DATA_DIR, TOKEN)
		assert(config, "generation failed: " .. tostring(err))
		local engine = KarabinerModel.new(config.profiles[1].complex_modifications.rules,
			{ variables = { [Generator.mode_variable_name(TOKEN)] = 1 } })
		engine:tap("right_option")
		local seen = {}
		for _, emission in ipairs(engine:emissions()) do
			if emission.key_code == "key_" .. F20 then seen[#seen + 1] = emission end
		end
		return seen
	end

	helpers.describe("One-shot Shift sentinel under the Fn flag (one-shot-sentinel-fn)", function()
		helpers.it("arms the one-shot Shift from the F20 macOS delivers with Fn (one-shot-sentinel-fn)", function()
			local seen = one_shot_tap_f20()
			helpers.assert_eq(#seen, 1, "a quick tap posts one F20")
			local Sentinels = require("hotstrings.engine.expander.control_sentinels")
			local signals = {}
			Sentinels.set_listener("one_shot.test", function(signal) signals[#signals + 1] = signal end)
			helpers.assert_true(Sentinels.claim_key(F20, true, quartz_flags(seen[1])), "the sentinel is claimed")
			Sentinels.set_listener("one_shot.test", nil)
			helpers.assert_eq(signals, { Sentinels.ONE_SHOT_SHIFT },
				"the tap arms the one-shot Shift, not a navigation-layer entry")
		end)

		helpers.it("reads every tag the same with or without Fn (one-shot-sentinel-fn)", function()
			local Signals = require("layouts.engine.layers.control_signals")
			for _, signal in ipairs({ "one_shot_shift", "capsword_activated", "capsword_deactivated",
				"tap_hold_command" }) do
				local flags = { fn = true }
				for _, name in ipairs(Signals.modifiers_for(signal)) do
					local flag = ({ left_control = "ctrl", left_option = "alt", left_shift = "shift",
						left_command = "cmd" })[name]
					flags[assert(flag, name)] = true
				end
				helpers.assert_eq(Signals.decode(flags), signal, signal .. " decodes under Fn")
			end
			helpers.assert_nil(Signals.decode({ fn = true }), "a bare F20 stays the navigation entry")
		end)
	end)
end)

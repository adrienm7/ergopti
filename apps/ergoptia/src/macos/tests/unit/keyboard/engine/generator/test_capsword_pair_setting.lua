--- tests/unit/keyboard/engine/generator/test_capsword_pair_setting.lua

--- ==============================================================================
--- MODULE: Generator CapsWord Follows the Pair's Setting
--- DESCRIPTION:
--- Left Command then Caps Lock, and right Command held as AltGr then Caps Lock,
--- are pairs the user assigns. capsword.json carried two fixed rules that turned
--- CapsWord on for any key holding the layer or right Option, ahead of every
--- pair: « none » never freed the key, and the recommended "delete the next
--- word" of right Command never ran. The pair's own setting decides now, and a
--- pair that deletes keeps CapsWord on. The real generator builds the rules
--- from the shipped catalogues and the Karabiner v16 model replays them.
--- ==============================================================================

local helpers        = require("tests.helpers")
local KarabinerModel = require("tests.support.karabiner_model")
local SourceFile     = require("tests.support.source_file")

local TOKEN    = "0123456789abcdef0123456789abcdef"
local DATA_DIR = helpers.driver_root() .. "keyboard/data/"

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
	-- The catalogues read here are JSON and the shared defaults use the
	-- pure-Lua reader; the native TOML codec is absent from the headless runner.
	local toml_stub = { encode = function() return "" end, decode = function() return {} end }
	package.loaded["core.text.engine.toml_codec"] = toml_stub
	package.loaded["core.text.engine.toml.codec"] = toml_stub
	local file_cache = {}
	local function read_once(path)
		if file_cache[path] == nil then file_cache[path] = SourceFile.read(path) end
		return file_cache[path]
	end
	package.loaded["core.fs.adapters.file_system"] = {
		read = read_once,
		read_with_status = function(path) return read_once(path), "ok" end,
	}
	package.loaded["layouts.engine.registry.registry"] =
		require("tests.support.active_layout_registry_fixture").new("ergopti", "iso")

	local Config        = helpers.load_with_stubs("keyboard.engine.runtime.config")
	local Generator     = helpers.load_with_stubs("keyboard.engine.runtime.generator")
	local LeaseContract = require("keyboard.adapters.karabiner.lease_contract")
	local CAPSWORD = assert(LeaseContract.runtime_variable_name("capsword", TOKEN))

	local actions = assert(Config.load_available_actions(DATA_DIR .. "actions.json"))
	local keys    = assert(Config.load_tap_hold_keys(DATA_DIR .. "tap_hold_keys.json"))
	local combos  = assert(Config.load_mod_combos(DATA_DIR .. "mod_combos.json"))
	local non_canonical = Config.compute_non_canonical_combos(combos)

	--- A model of the deployed rules on an ACTIVE lease.
	--- @param pairs_config table Combo id -> { combo, tap, hold }, over the recommended ones.
	--- @param holds table|nil Key id -> { tap, hold }, over the recommended ones.
	--- @return table engine
	--- @param tap_holds_off boolean|nil The Tap-Holds switch is off.
	local function engine_for(pairs_config, holds, tap_holds_off)
		local state = Config.build_recommended_state(keys, combos)
		state.tap_holds_enabled = not tap_holds_off
		state.lone_modifier_tap_max_ms = 0
		for id, slots in pairs(holds or {}) do state.tap_hold_config[id] = slots end
		for id, slots in pairs(pairs_config) do state.mod_combos_config[id] = slots end
		local config, err = Generator.build_karabiner_json(state, actions, keys, combos, non_canonical, DATA_DIR, TOKEN)
		assert(config, "generation failed: " .. tostring(err))
		return KarabinerModel.new(config.profiles[1].complex_modifications.rules,
			{ variables = { [Generator.mode_variable_name(TOKEN)] = 1 } })
	end

	--- How many times the engine posted a key code.
	local function posted(engine, key_code)
		local count = 0
		for _, emission in ipairs(engine:emissions()) do
			if emission.key_code == key_code and emission.phase ~= "up" then count = count + 1 end
		end
		return count
	end

	local NONE = { combo = "none", tap = "none", hold = "none" }
	-- The two pairs whose first key, held as shipped, met a fixed rule.
	local PAIRS = { { id = "lcmd_caps", first = "left_command" }, { id = "rcmd_caps", first = "right_command" } }

	helpers.describe("Generator: the pair's setting decides what Caps Lock does under its first key", function()
		helpers.it("(capsword-pair-setting) « none » starts no CapsWord", function()
			for _, pair in ipairs(PAIRS) do
				local engine = engine_for({ [pair.id] = NONE })
				engine:down(pair.first)
				engine:down("caps_lock")
				helpers.assert_eq(engine:variable(CAPSWORD) or 0, 0, pair.id)
			end
		end)

		helpers.it("(capsword-pair-setting) another action runs instead of CapsWord", function()
			for _, pair in ipairs(PAIRS) do
				local engine = engine_for({ [pair.id] = { combo = "none", tap = "return", hold = "none" } })
				engine:down(pair.first)
				engine:clear()
				engine:down("caps_lock")
				helpers.assert_true(posted(engine, "return_or_enter") > 0, pair.id .. " runs its own tap")
				helpers.assert_eq(engine:variable(CAPSWORD) or 0, 0, pair.id)
			end
		end)

		helpers.it("(capsword-pair-setting) the recommended pairs: left Command starts CapsWord, right Command deletes", function()
			local engine = engine_for({})
			engine:down("left_command")
			engine:down("caps_lock")
			helpers.assert_eq(engine:variable(CAPSWORD), 1, "left Command then Caps Lock")

			engine = engine_for({})
			engine:down("right_command")
			engine:clear()
			engine:down("caps_lock")
			helpers.assert_true(posted(engine, "delete_forward") > 0, "right Command then Caps Lock deletes the next word")
			helpers.assert_eq(engine:variable(CAPSWORD) or 0, 0, "and starts no CapsWord")
		end)

		helpers.it("(capsword-pair-setting) a pair that deletes works while CapsWord is on, and keeps it on", function()
			local engine = engine_for({})
			engine:down("left_command")
			engine:down("caps_lock")
			engine:up("caps_lock", true)
			engine:up("left_command", false)
			helpers.assert_eq(engine:variable(CAPSWORD), 1)
			engine:down("right_command")
			engine:clear()
			engine:down("caps_lock")
			helpers.assert_true(posted(engine, "delete_forward") > 0, "the deletion runs")
			helpers.assert_eq(engine:variable(CAPSWORD), 1, "CapsWord stays on")
		end)

		helpers.it("(capsword-pair-setting) Caps Lock alone, and the pair that starts CapsWord, still end it", function()
			for _, first in ipairs({ "", "left_command" }) do
				local engine = engine_for({})
				engine:down("left_command")
				engine:down("caps_lock")
				engine:up("caps_lock", true)
				engine:up("left_command", false)
				helpers.assert_eq(engine:variable(CAPSWORD), 1)
				if first ~= "" then engine:down(first) end
				engine:down("caps_lock")
				helpers.assert_eq(engine:variable(CAPSWORD), 0, "ended by Caps Lock " .. first)
			end
		end)

		helpers.it("(capsword-pair-setting) the pair the migration gives native right Option starts CapsWord, « none » does not", function()
			-- v30_to_v31 writes it for a Mac without tap-holds, where the key is AltGr by itself.
			for tap, expected in pairs({ capsword = 1, none = 0 }) do
				local engine = engine_for({ ropt_caps = { combo = "none", tap = tap, hold = "none" } }, nil, true)
				engine:down("right_option")
				engine:down("caps_lock")
				helpers.assert_eq(engine:variable(CAPSWORD) or 0, expected, tap)
			end
		end)

		helpers.it("(capsword-pair-setting) a layer or AltGr the user moved to another key follows that key's pair", function()
			for _, hold in ipairs({ "layer", "altgr" }) do
				local engine = engine_for({ lopt_caps = NONE }, { left_option = { tap = "none", hold = hold } })
				engine:down("left_option")
				engine:down("caps_lock")
				helpers.assert_eq(engine:variable(CAPSWORD) or 0, 0, "left Option held as " .. hold)
			end
		end)
	end)
end)

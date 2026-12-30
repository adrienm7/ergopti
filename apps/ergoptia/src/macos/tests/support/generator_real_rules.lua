--- tests/support/generator_real_rules.lua

--- ==============================================================================
--- MODULE: The Generated Rules on a Karabiner Model
--- DESCRIPTION:
--- Builds the real rules from the shipped catalogues and the recommended
--- settings, then hands them to the Karabiner v16 model on an active lease.
--- ==============================================================================

local helpers        = require("tests.helpers")
local KarabinerModel = require("tests.support.karabiner_model")
local SourceFile     = require("tests.support.source_file")
local LeaseContract  = require("keyboard.adapters.karabiner.lease_contract")

local Json           = require("core.text.engine.json")
local Layers         = require("layouts.engine.layers.layers")
local Toml           = require("core.text.engine.toml_codec")

local TOKEN    = "0123456789abcdef0123456789abcdef"
local DATA_DIR = helpers.driver_root() .. "keyboard/data/"

local M = {}

--- The variable that says CapsWord runs.
M.CAPSWORD = assert(LeaseContract.runtime_variable_name("capsword", TOKEN))
--- The variable that says the navigation layer is on.
M.LAYER = assert(LeaseContract.runtime_variable_name("layer_active", TOKEN))

-- The catalogues are JSON and the shared defaults use the pure-Lua reader; the
-- native TOML codec is absent from the headless runner.
local function no_toml()
	return { decode = function() return {} end, encode = function() return "" end }
end

-- Module name -> what stands for it; the generator and its settings load afresh.
local STUBS = {
	["core.logger.engine.logger"] = helpers.make_logger_stub,
	["core.text.engine.toml_codec"] = no_toml,
	["core.text.engine.toml.codec"] = no_toml,
	["settings.engine.paths"] = function() return { get_config_dir = function() return "/tmp/ergopti_test" end } end,
	["core.fs.adapters.file_system"] = function()
		return { read_with_status = function(path) return SourceFile.read(path), "ok" end, read = SourceFile.read }
	end,
	["layouts.engine.registry.registry"] = function()
		return require("tests.support.active_layout_registry_fixture").new("ergopti", "iso")
	end,
	["keyboard.engine.runtime.config"] = false,
	["keyboard.engine.runtime.generator"] = false,
}

--- Builds the rules the recommended settings deploy, changed as asked.
--- @param change function fn(state) changes the settings before the build.
--- @param use function|nil fn(rules, Generator) runs while the real modules are loaded.
--- @param actions table|nil Actions a test adds to the shipped ones, or puts in place of the one it names.
--- @return table rules, table legacy What an older release's block is proven with.
function M.rules(change, use, actions)
	local names, rules, legacy = {}, nil, nil
	for name in pairs(STUBS) do names[#names + 1] = name end
	helpers.with_fresh_modules(names, function()
		for name, stub in pairs(STUBS) do
			if stub then package.loaded[name] = stub() end
		end
		local Config    = helpers.load_with_stubs("keyboard.engine.runtime.config")
		local Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
		local keys   = assert(Config.load_tap_hold_keys(DATA_DIR .. "tap_hold_keys.json"))
		local combos = assert(Config.load_mod_combos(DATA_DIR .. "mod_combos.json"))
		local state  = Config.build_recommended_state(keys, combos)
		change(state)
		local known = assert(Config.load_available_actions(DATA_DIR .. "actions.json"))
		for _, action in ipairs(actions or {}) do
			local place = #known + 1
			for index, shipped in ipairs(known) do if shipped.id == action.id then place = index end end
			known[place] = action
		end
		local config, err, legacy_rules = Generator.build_karabiner_json(state, known, keys, combos,
			Config.compute_non_canonical_combos(combos), DATA_DIR, TOKEN)
		assert(config, "generation failed: " .. tostring(err))
		rules, legacy = config.profiles[1].complex_modifications.rules, legacy_rules
		if use then use(rules, Generator) end
	end)
	return rules, legacy
end

--- The recommended navigation layer, as its loader hands it to the generator.
--- @return table layer { bindings, registry }
local function recommended_layer()
	local shared_root = helpers.driver_root() .. "../common"
	local ctx = Layers.load_context({ shared_root = shared_root, json_decode = Json.decode, toml_decode = Toml.decode,
		read_file = SourceFile.read })
	local preset = Layers.load(SourceFile.read(shared_root .. "/layouts/data/layers.recommended.toml"), "macos", ctx, Toml.decode)
	assert(preset.ok, "the recommended navigation layer must load without errors")
	return { bindings = preset.layers.nav, registry = ctx.registry }
end

--- The whole rule file a user of every recommended setting has: the tap-holds,
--- their tap dances, the key pairs, CapsWord, the script chords and the layer.
--- @param change function fn(state) lays the case under test on it.
--- @param actions table|nil As M.rules's.
--- @return function start fn() -> engine, a new model of that one file.
function M.whole_file(change, actions)
	local rules, active
	M.rules(function(state)
		state.nav_layer = recommended_layer()
		change(state)
	end, function(built, Generator) rules, active = built, Generator.mode_variable_name(TOKEN) end, actions)
	return function() return KarabinerModel.new(rules, { variables = { [active] = 1 } }) end
end

--- A model of the rules the recommended settings deploy, changed as asked.
--- @param pairs_config table Combo id -> { combo, tap, hold }.
--- @param holds table|nil Key id -> { tap, hold }.
--- @param tap_holds_off boolean|nil The Tap-Holds switch is off.
--- @return table engine
function M.engine(pairs_config, holds, tap_holds_off)
	local engine
	M.rules(function(state)
		state.tap_holds_enabled, state.lone_modifier_tap_max_ms = not tap_holds_off, 0
		for id, slots in pairs(holds or {}) do state.tap_hold_config[id] = slots end
		for id, slots in pairs(pairs_config) do state.mod_combos_config[id] = slots end
	end, function(rules, Generator)
		engine = KarabinerModel.new(rules, { variables = { [Generator.mode_variable_name(TOKEN)] = 1 } })
	end)
	return engine
end

return M

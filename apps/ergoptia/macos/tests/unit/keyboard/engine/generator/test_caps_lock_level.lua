--- tests/unit/keyboard/engine/generator/test_caps_lock_level.lua

--- ==============================================================================
--- MODULE: Caps Lock Relayed For An Emulated Layout's Level
--- DESCRIPTION:
--- Builds the real rule graph from the shipped catalogues with the emulated
--- layout holding a custom modifier on Caps Lock (state.caps_lock_level, Neo
--- 2's Mod3) and replays it through the Karabiner v16 model
--- (tests/support/karabiner_model.lua): Caps Lock goes out as keypad =, held
--- while it is held, and never as a Caps Lock press, so neither the lock nor
--- its light changes. CapsWord keeps its own Caps Lock triggers, a tap or hold
--- the user assigned to Caps Lock wins, the listed games keep macOS's lock,
--- and no older release's graph carries the rule.
---
--- ROOT CAUSE ENCODED:
--- macOS toggles Caps Lock before any event tap sees it and reports only the
--- lock flag change on a press, so the layout emulation could never hold Mod3
--- there (platform_reason.caps_lock_level_needs_karabiner_on_macos); only a
--- Karabiner rule can hand the tap a key with a press and a release.
--- ==============================================================================

local helpers    = require("tests.helpers")
local SourceFile = require("tests.support.source_file")
local KarabinerModel = require("tests.support.karabiner_model")

local TOKEN    = "0123456789abcdef0123456789abcdef"
local DATA_DIR = helpers.driver_root() .. "keyboard/data/"
local RELAY    = "keypad_equal_sign"
local RULE     = "Caps Lock holds its custom modifier"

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

	local actions = assert(Config.load_available_actions(DATA_DIR .. "actions.json"))
	local keys    = assert(Config.load_tap_hold_keys(DATA_DIR .. "tap_hold_keys.json"))
	local combos  = assert(Config.load_mod_combos(DATA_DIR .. "mod_combos.json"))
	local non_canonical = Config.compute_non_canonical_combos(combos)

	--- The default state, Tap-Holds on, with the layout's level and Caps Lock's tap-hold.
	--- @param level boolean|nil state.caps_lock_level.
	--- @param caps table|nil Caps Lock's { tap, hold }, nil for the neutral default.
	--- @return table state
	local function state_with(level, caps)
		local state = Config.build_default_state(keys, combos)
		-- The neutral default ships the Tap-Holds off: Caps Lock's own rule is kept.
		state.tap_holds_enabled = true
		state.caps_lock_level = level
		if caps then state.tap_hold_config.caps_lock = caps end
		return state
	end

	--- The deployed rules and the legacy capture of one state.
	local function build(state)
		local config, err, legacy = Generator.build_karabiner_json(
			state, actions, keys, combos, non_canonical, DATA_DIR, TOKEN)
		assert(config, "generation failed: " .. tostring(err))
		return config.profiles[1].complex_modifications.rules, legacy
	end

	--- The index of the first rule whose description contains text, nil for none.
	local function index_of(rules, text)
		for index, rule in ipairs(rules) do
			if tostring(rule.description):find(text, 1, true) then return index end
		end
		return nil
	end

	--- The first index of a rule with a manipulator from a key, after a start.
	local function index_from(rules, key_code, start)
		for index = start or 1, #rules do
			for _, manipulator in ipairs(rules[index].manipulators or {}) do
				if manipulator.from and manipulator.from.key_code == key_code then return index end
			end
		end
		return nil
	end

	--- The CapsWord variable its rules read, as deployed.
	local function capsword_variable(rules)
		for _, manipulator in ipairs(rules[index_of(rules, "CapsWord")].manipulators) do
			for _, condition in ipairs(manipulator.conditions or {}) do
				if condition.type == "variable_if" and tostring(condition.name):find("capsword", 1, true) then
					return condition.name
				end
			end
		end
		error("no CapsWord variable in the deployed CapsWord rule")
	end

	--- A Karabiner model on an ACTIVE lease, with extra variables.
	local function engine_for(rules, variables)
		local seeded = { [Generator.mode_variable_name(TOKEN)] = 1 }
		for name, value in pairs(variables or {}) do seeded[name] = value end
		return KarabinerModel.new(rules, { variables = seeded })
	end

	--- The key codes the model posted, in order, any phase.
	local function posted(engine)
		local codes = {}
		for _, emission in ipairs(engine:emissions()) do
			if emission.key_code then codes[#codes + 1] = emission.phase .. ":" .. emission.key_code end
		end
		return table.concat(codes, " ")
	end

	local NONE = { tap = "none", hold = "none" }

	helpers.describe("Karabiner relays Caps Lock for an emulated layout's level", function()
		helpers.it("holds keypad = for Caps Lock and never toggles the lock (caps-lock-level-karabiner-relay)", function()
			local rules = build(state_with(true, NONE))
			helpers.assert_true(index_of(rules, RULE) ~= nil, "the relay rule is deployed")
			local engine = engine_for(rules)
			engine:down("caps_lock")
			helpers.assert_true(engine:held()[RELAY] == true, "keypad = stays down while Caps Lock is: " .. posted(engine))
			helpers.assert_true(engine:held().caps_lock == nil, "Caps Lock itself is not passed through")
			engine:up("caps_lock")
			helpers.assert_true(engine:held()[RELAY] == nil, "keypad = is released with Caps Lock")
			helpers.assert_true(not posted(engine):find("caps_lock", 1, true),
				"no Caps Lock press reaches macOS, so the lock and its light stay: " .. posted(engine))
			helpers.assert_true(posted(engine):find("down:" .. RELAY, 1, true) ~= nil, "keypad = was pressed")
		end)

		helpers.it("keeps a held modifier with the relay (caps-lock-level-karabiner-relay)", function()
			local rules = build(state_with(true, NONE))
			local relay = rules[index_of(rules, RULE)].manipulators[1]
			helpers.assert_eq(relay.from.modifiers.optional[1], "any", "any held modifier passes through")
			helpers.assert_nil(relay.from.modifiers.mandatory, "no flag is claimed, Caps Lock included")
			helpers.assert_eq(relay.to[#relay.to].key_code, RELAY, "the held entry is the last one")
		end)

		helpers.it("places the relay after CapsWord and before Caps Lock's passthrough (caps-lock-level-precedence)", function()
			local rules = build(state_with(true, NONE))
			local capsword, relay = index_of(rules, "CapsWord"), index_of(rules, RULE)
			helpers.assert_true(capsword ~= nil and capsword < relay, "CapsWord's Caps Lock triggers come first")
			local passthrough = index_from(rules, "caps_lock", relay + 1)
			helpers.assert_true(passthrough ~= nil, "Caps Lock's own passthrough rule stays, after the relay")
		end)

		helpers.it("lets CapsWord take Caps Lock first, then relays it again (caps-lock-level-capsword)", function()
			local rules = build(state_with(true, NONE))
			local variable = capsword_variable(rules)
			local active = engine_for(rules, { [variable] = 1 })
			active:tap("caps_lock")
			helpers.assert_true(posted(active):find("caps_lock", 1, true) ~= nil,
				"Caps Lock ends an active CapsWord through its lock: " .. posted(active))
			helpers.assert_eq(active:variable(variable), 0, "CapsWord is off")
			active:clear()
			active:tap("caps_lock")
			helpers.assert_true(posted(active):find("down:" .. RELAY, 1, true) ~= nil,
				"the next Caps Lock holds the level again: " .. posted(active))
		end)

		helpers.it("leaves Caps Lock to the user's tap-hold (caps-lock-level-tap-hold-wins)", function()
			local preset = build(state_with(true, { tap = "return", hold = "cmd" }))
			helpers.assert_nil(index_of(preset, RULE), "the recommended Return / Cmd tap-hold keeps Caps Lock")
			local held_only = build(state_with(true, { tap = "none", hold = "cmd" }))
			helpers.assert_nil(index_of(held_only, RULE), "a hold alone keeps Caps Lock too")
			local off = state_with(true, { tap = "return", hold = "cmd" })
			off.tap_holds_enabled = false
			local rules = build(off)
			helpers.assert_true(index_of(rules, RULE) ~= nil, "with the Tap-Holds off the level comes back")
			local engine = engine_for(rules)
			engine:down("caps_lock")
			helpers.assert_true(engine:held()[RELAY] == true, "Caps Lock holds the level: " .. posted(engine))
		end)

		helpers.it("deploys nothing without the layout's level (caps-lock-level-removed)", function()
			for _, level in ipairs({ false, "nil" }) do
				local rules = build(state_with(level ~= "nil" and level or nil, NONE))
				helpers.assert_nil(index_of(rules, RULE), "no relay without a level on Caps Lock")
				for _, rule in ipairs(rules) do
					for _, manipulator in ipairs(rule.manipulators or {}) do
						for _, event in ipairs(manipulator.to or {}) do
							helpers.assert_true(event.key_code ~= RELAY, "keypad = is sent by no other rule")
						end
					end
				end
			end
		end)

		helpers.it("is gated like every managed rule and absent from the legacy graph (caps-lock-level-managed)", function()
			local rules, legacy = build(state_with(true, NONE))
			local relay = rules[index_of(rules, RULE)]
			local mode = Generator.mode_variable_name(TOKEN)
			local gated = false
			for _, condition in ipairs(relay.manipulators[1].conditions or {}) do
				if condition.name == mode then gated = true end
			end
			helpers.assert_true(gated, "a pause or a revoked lease turns the relay off with the other rules")
			local paused = KarabinerModel.new(rules, { variables = { [mode] = 0 } })
			paused:down("caps_lock")
			helpers.assert_true(paused:held()[RELAY] == nil, "paused, Caps Lock is macOS's lock again")
			helpers.assert_nil(index_of(legacy, RULE), "no older release deployed the relay")
		end)

		helpers.it("keeps macOS's lock in the listed games (caps-lock-level-games)", function()
			local state = state_with(true, NONE)
			state.game_apps = { "com.valve.cs2" }
			local rules = build(state)
			local found = false
			for _, condition in ipairs(rules[index_of(rules, RULE)].manipulators[1].conditions or {}) do
				if condition.type == "frontmost_application_unless" then
					found = true
					helpers.assert_eq(table.concat(condition.bundle_identifiers, " "), "^com\\.valve\\.cs2$")
				end
			end
			helpers.assert_true(found, "the emulation pauses in a game, so the relay skips it")
		end)
	end)
end)

--- tests/unit/keyboard/engine/generator_build/test_generator_build_refusals.lua

--- ==============================================================================
--- MODULE: Why a Karabiner Configuration Is Not Built
--- DESCRIPTION:
--- Each input the generator cannot deploy is refused whole, with the reason the
--- caller shows and the log keeps. Nothing half-built is ever returned.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

local BAD_TOKEN = "lease token must be exactly 32 lowercase hexadecimal characters, got "

--- An action that claims a name only the lease may use.
--- @return table actions
local function claiming_actions()
	local actions = World.actions()
	actions[#actions + 1] = { id = "claims", label = "Claims",
		karabiner_to = { { set_variable = { name = "ergopti_mode_x", value = 1 } } } }
	return actions
end

--- The made-up actions, one id used twice.
--- @return table actions
local function doubled_actions()
	local actions = World.actions()
	actions[#actions + 1] = { id = "tab", label = "Again", karabiner_to = {} }
	return actions
end

-- What is asked, the reason given, and the words the log puts before it.
local CASES = {
	{ name = "a token that names no generation", options = { token = "short" },
		reason = BAD_TOKEN .. "short", log = "Cannot build Karabiner config" },
	{ name = "an active layout of an unknown keyboard kind",
		state = { virtual_keyboard_type = "jis" }, log = "Cannot build Karabiner config",
		reason = "the active layout virtual keyboard convention is unavailable: jis" },
	{ name = "a virtual keyboard Karabiner is not asked for", state = { virtual_keyboard_product = "jis" },
		reason = "the virtual keyboard product must be ansi or iso, got jis", log = "Cannot build Karabiner config" },
	{ name = "an action declared twice", options = { actions = doubled_actions() },
		reason = "action catalogue has duplicate id 'tab'", log = "Cannot build Karabiner config" },
	{ name = "a lone modifier window that is no duration", state = { lone_modifier_tap_max_ms = -1 },
		log = "Cannot build Karabiner config", reason_ends = "lone_modifier_tap_max_ms" },
	{ name = "a tap delay of nothing", state = { tap_hold_timeout_ms = 0 },
		reason = "tap/hold timeout must be a positive integer", log = "Cannot apply managed Karabiner timings" },
	{ name = "a chord delay of nothing", state = { simultaneous_threshold_ms = 0 },
		reason = "simultaneous threshold must be a positive integer", log = "Cannot apply managed Karabiner timings" },
	{ name = "a rule that claims a lease variable",
		options = { actions = claiming_actions(), keys = { World.key("tab", "Tab key") } },
		state = { tap_hold_config = { tab = { hold = "claims" } } },
		reason_ends = "already claims reserved generation variable 'ergopti_mode_x'",
		log = "Cannot gate normal Karabiner rules" },
	{ name = "a layer without its physical keys", state = { nav_layer = { bindings = {} } },
		reason_starts = "navigation layer: ", log = "Cannot build Karabiner config",
		reason_ends = "nav_layer.build_rule needs the bindings and the physical-key registry" },
	{ name = "script chords without a plan", state = { script_chords = { normal = {} } },
		reason_starts = "script chords: ", log = "Cannot build Karabiner config",
		reason_ends = "script chord rules need a plan with normal and paused slots" },
}

helpers.describe("a Karabiner configuration that cannot be built", function()
	for _, case in ipairs(CASES) do
		helpers.it("is refused for " .. case.name, function()
			World.with(function(world)
				local options = { state = World.state(case.state) }
				for field, value in pairs(case.options or {}) do options[field] = value end
				local built = world.build(options)
				helpers.assert_nil(built.config, "nothing is returned to deploy")
				if case.reason then helpers.assert_eq(built.err, case.reason) end
				if case.reason_starts then helpers.assert_eq(built.err:sub(1, #case.reason_starts), case.reason_starts) end
				if case.reason_ends then helpers.assert_contains(built.err, case.reason_ends) end
				helpers.assert_eq(world.logs[#world.logs], "error karabiner: " .. case.log .. ": " .. built.err .. ".")
			end)
		end)
	end

	helpers.it("is refused while the active layout is unknown", function()
		World.with(function(world)
			package.loaded["layouts.engine.registry.registry"] = { snapshot = function() error("no input source", 0) end }
			local built = world.build({ state = World.state({ virtual_keyboard_type = World.ABSENT }) })
			helpers.assert_nil(built.config)
			helpers.assert_eq(built.err, "the active layout virtual keyboard convention is unavailable: no input source")
			helpers.assert_eq(world.logs[#world.logs], "error karabiner: Cannot build Karabiner config: " .. built.err .. ".")
		end)
	end)

	helpers.it("is refused for a rule file without a description", function()
		World.with(function(world)
			world.files["combos.json"].description = nil
			local built = world.build({})
			helpers.assert_nil(built.config)
			helpers.assert_eq(built.err, "managed rule 2 must have a non-empty description")
		end)
	end)
end)

helpers.describe("a Karabiner configuration built from a broken part", function()
	helpers.it("is refused for a catalogue that is no list", function()
		World.with(function(world)
			local built = world.build({ actions = "none" })
			helpers.assert_nil(built.config)
			helpers.assert_eq(built.err, "action catalogue must be a dense array")
		end)
	end)

	helpers.it("is refused for a paused rule the lease cannot gate", function()
		World.with(function(world)
			require("keyboard.engine.layers.script_chord_rules").paused = function()
				return { { description = "", manipulators = {} } }
			end
			local built = world.build({})
			helpers.assert_nil(built.config)
			helpers.assert_eq(built.err, "managed rule 1 must have a non-empty description")
			helpers.assert_eq(world.logs[#world.logs],
				"error karabiner: Cannot gate paused script-control rules: " .. built.err .. ".")
		end)
	end)

	helpers.it("is refused for a rule file whose equal parts are one table", function()
		-- hs.json.decode shares equal values, and a shared manipulator would be gated twice.
		World.with(function(world)
			local codec = require("core.fs.adapters.json_codec")
			local decode = codec.decode
			codec.decode = function(text)
				local decoded = decode(text)
				table.insert(decoded.manipulators, decoded.manipulators[1])
				return decoded
			end
			local ok, built = pcall(world.build, {})
			codec.decode = decode
			helpers.assert_eq(ok, true)
			helpers.assert_nil(built.config)
			helpers.assert_eq(built.err, "managed rule 1 manipulator 2 shares a table with an earlier manipulator")
		end)
	end)
end)

-- The switches read one by one, by the function that reads them.
local SWITCHES = { key_combinations_enabled = "key_combinations_enabled", chords_enabled = "mod_combos_enabled" }

helpers.describe("the switch of the pairs and the one of their chords", function()
	for reader, field in pairs(SWITCHES) do
		helpers.it(reader .. " is on unless it is switched off", function()
			World.with(function(world)
				helpers.assert_eq(world.Generator[reader]({}), true)
				helpers.assert_eq(world.Generator[reader]({ [field] = true }), true)
				helpers.assert_eq(world.Generator[reader]({ [field] = false }), false)
			end)
		end)

		helpers.it(reader .. " refuses what is no switch", function()
			World.with(function(world)
				local ok, err = pcall(function() return (world.Generator[reader]({ [field] = "on" })) end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, field .. " must be a boolean or absent, got string")
				-- A build names whoever handed it the settings.
				ok, err = pcall(world.build, { state = World.state({ [field] = "on" }) })
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "world.lua")
				ok, err = pcall(function() return (world.Generator[reader](nil)) end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, reader .. " needs a remap state")
				helpers.assert_contains(err, "test_generator_build_refusals", "the caller is named, not the reader")
			end)
		end)
	end
end)

--- tests/unit/keyboard/engine/settings_document/test_config_load_refusals.lua

--- ==============================================================================
--- MODULE: Remap Settings Files A Load Refuses
--- DESCRIPTION:
--- An unreadable or unparseable file, or a [karabiner] section whose value would
--- have to be guessed, answers no state at all: the log says which file and why,
--- and nothing is written. An absent file is a first launch.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.settings_document.settings_world")

local META, TAP_HOLD, CONFIG = World.META, World.TAP_HOLD, World.CONFIG

--- Loads and checks the refusal and its one line.
local function refused(world, line)
	helpers.assert_eq({ World.load(world) }, { nil, "error" })
	helpers.assert_eq(World.said(world), { line })
	helpers.assert_eq(world.writes, {})
end

local function file_cases()
	helpers.it("refuses a file it cannot read", function()
		World.with(META, "", function(world)
			world.unreadable[TAP_HOLD] = "error"
			refused(world, "error karabiner Cannot read Karabiner user config; treating it as unavailable (failure content withheld).")
			world.unreadable = { [CONFIG] = "error" }
			refused(world, "error karabiner Cannot read '" .. CONFIG
				.. "' for the tap-hold rows; treating the remap settings as unavailable.")
		end)
	end)

	helpers.it("refuses a file it cannot parse", function()
		World.with("= =", nil, function(world)
			refused(world, "error karabiner Cannot parse '" .. TAP_HOLD .. "' as TOML — refusing to silently reset user config.")
			world.files = { [CONFIG] = "= =" }
			refused(world, "error karabiner Cannot parse '" .. CONFIG .. "' as TOML — refusing the tap-hold rows it holds.")
		end)
	end)

	helpers.it("answers the receipt of config.toml with what it read of it, refused or not", function()
		World.with(nil, "= =", function(world)
			local read = world.config._read_config_part
			helpers.assert_eq({ read(TAP_HOLD) }, { nil, { path = CONFIG, status = "ok", content = "= =" } })
			world.unreadable[CONFIG] = "error"
			helpers.assert_eq({ read(TAP_HOLD) }, { nil, { path = CONFIG, status = "error" } })
			world.unreadable, world.files = {}, {}
			helpers.assert_eq({ read(TAP_HOLD) }, { {}, { path = CONFIG, status = "absent" } })
			world.files[CONFIG] = "[mod_combos]\nenabled = false\n"
			local part, source, shapes = read(TAP_HOLD)
			helpers.assert_eq({ part, source }, { { mod_combos = { enabled = false } },
				{ path = CONFIG, status = "ok", content = "[mod_combos]\nenabled = false\n" } })
			helpers.assert_eq(type(shapes.arrays), "table")
		end)
	end)

	helpers.it("tells an absent tap_hold.toml from one it cannot use", function()
		World.with(nil, nil, function(world)
			local read = world.config._load_toml_file
			helpers.assert_eq(table.pack(read(TAP_HOLD)), { nil, "absent", { path = TAP_HOLD, status = "absent" }, n = 3 })
			world.files[TAP_HOLD] = "= ="
			helpers.assert_eq(table.pack(read(TAP_HOLD)), { nil, "parse_error", n = 2 })
			world.unreadable[TAP_HOLD] = "error"
			helpers.assert_eq(table.pack(read(TAP_HOLD)), { nil, "read_error", n = 2 })
		end)
	end)

	helpers.it("starts from the defaults when neither file exists", function()
		World.with(nil, nil, function(world)
			local state, status, source = World.load(world)
			helpers.assert_eq(state, world.config.build_default_state(World.KEYS, World.COMBOS))
			helpers.assert_eq({ status, source }, { "absent", { path = TAP_HOLD, status = "absent",
				config = { path = CONFIG, status = "absent" } } })
			helpers.assert_eq(World.said(world), { "info karabiner No user config found — initializing from defaults." })
		end)
	end)

	helpers.it("hands on the exact bytes of both files it read", function()
		World.with(META, "[tap_holds]\nenabled = true\n", function(world)
			local _, status, source = World.load(world)
			helpers.assert_eq({ status, source }, { "ok", { path = TAP_HOLD, status = "ok", content = META,
				config = { path = CONFIG, status = "ok", content = "[tap_holds]\nenabled = true\n" } } })
		end)
	end)
end

local function consent_cases()
	for _, case in ipairs({
		{ "karabiner = 3\n" .. META, "[karabiner] in '%s' is not a table" },
		{ "karabiner = []\n" .. META, "[karabiner] in '%s' is not a table" },
		{ META .. "[karabiner]\nintegration_enabled = 1\n",
			"[karabiner] integration_enabled in '%s' must be true or false, got a number" },
		{ META .. "[karabiner]\nruntime = \"mine\"\n",
			"[karabiner] runtime in '%s' must be \"shared\" or \"owned\", got mine" },
		{ META .. "[karabiner]\nclose_other_instances = 2\n",
			"[karabiner] close_other_instances in '%s' must be true or false, got 2" },
	}) do
		helpers.it("refuses rather than guess: " .. case[1]:gsub("%s+", " "), function()
			World.with(case[1], nil, function(world)
				refused(world, "error karabiner " .. case[2]:format(TAP_HOLD) .. " — refusing the unsafe user config.")
			end)
		end)
	end
end

helpers.describe("Remap settings read: files refused (config-load-refusals)", file_cases)
helpers.describe("Remap settings read: consent refused (config-load-refusals)", consent_cases)

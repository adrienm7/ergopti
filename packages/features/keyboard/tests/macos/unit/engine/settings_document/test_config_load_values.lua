--- tests/unit/keyboard/engine/settings_document/test_config_load_values.lua

--- ==============================================================================
--- MODULE: What The Remap Settings Read From Each File
--- DESCRIPTION:
--- A value the build cannot use runs as its neutral one, and the log names its
--- file, its place there and why; everything else of both files still applies.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.settings_document.settings_world")

local META, TAP_HOLD, CONFIG = World.META, World.TAP_HOLD, World.CONFIG
local outdated = World.outdated

local LOADED = "info karabiner User config loaded (the app uses Karabiner: true)."
local ROWS_ONLY = "info karabiner No tap_hold.toml yet — the config.toml rows apply over the defaults."
local NOT_A_TABLE = "a binding is a table of actions; the neutral one is used"
local AN_ARRAY = "a remap dictionary is not an array; the neutral state is used"
local RETIRED = "no entry of this build's catalogue has this id"

--- What a load answers for two files that set nothing.
local function neutral()
	return {
		enabled = true, runtime = "owned", close_other_instances = true, tap_holds_enabled = false,
		tap_hold_timeout_ms = 200, sticky_timeout_ms = 2000, lone_modifier_tap_max_ms = 500,
		simultaneous_threshold_ms = 100, combo_symmetric = false,
		tap_hold_config = { escape = { tap = "none", hold = "none" }, caps_lock = { tap = "none", hold = "none" } },
		mod_combos_config = { esc_tab = { tap = "none", hold = "none", combo = "none" } },
	}
end

--- Loads one pair of files and checks the whole answer and the whole log.
--- @param case table `{ tap_hold = bytes, config = bytes, state = changes, says = lines, status = string }`
local function check(case)
	World.with(case.tap_hold, case.config, function(world)
		local state, status = World.load(world)
		helpers.assert_eq(status, case.status or (case.tap_hold and "ok" or "absent"))
		local expected = neutral()
		for field, value in pairs(case.state or {}) do expected[field] = value end
		-- Read by their own modules, which have their own tests.
		expected.home_row, expected.keyboards_apart = state.home_row, state.keyboards_apart
		helpers.assert_eq(state, expected)
		local lines = {}
		if not case.tap_hold then lines[1] = ROWS_ONLY end
		for _, line in ipairs(case.says or {}) do lines[#lines + 1] = line end
		lines[#lines + 1] = case.loaded or LOADED
		helpers.assert_eq(World.said(world), lines)
	end)
end

local function timing_cases()
	local place = "tap_hold.time_activation_seconds"
	for name, case in pairs({
		["a delay in range"] = { written = "0.301", ms = 301 },
		["the longest delay"] = { written = "10", ms = 10000 },
		["a delay over the longest"] = { written = "10.001",
			detail = "10001 is refused (above_maximum, 0.001..10); the canonical default is used" },
		["a null delay"] = { written = "0",
			detail = "0 is refused (below_minimum, 0.001..10); the canonical default is used" },
		["a delay as text"] = { written = '"slow"',
			detail = "slow is refused (wrong_type, 0.001..10); the canonical default is used" },
	}) do
		helpers.it("reads " .. name, function()
			check({ tap_hold = META .. "[tap_hold]\ntime_activation_seconds = " .. case.written .. "\n",
				state = { tap_hold_timeout_ms = case.ms },
				says = case.detail and { outdated(place, TAP_HOLD, case.detail) } })
		end)
	end

	-- A fraction of a millisecond was refused, on this system alone.
	helpers.it("keeps a global delay between two milliseconds as the file has it (global-delay-fraction)", function()
		for written, ms in pairs({ ["0.3005"] = 300.5, ["0.0014"] = 1.4, ["9.9996"] = 9999.6 }) do
			World.with(META .. "[tap_hold]\ntime_activation_seconds = " .. written .. "\n", nil, function(world)
				helpers.assert_true(math.abs(World.load(world).tap_hold_timeout_ms - ms) < 1e-6, written)
				helpers.assert_eq(World.said(world), { LOADED })
			end)
		end
	end)

	helpers.it("judges the written delay against its bounds, never the rounded one (global-delay-fraction)", function()
		for written, reason in pairs({ ["0.0009"] = "0.9 is refused (below_minimum", ["10.0004"] = "10000.4 is refused (above_maximum",
			["inf"] = "inf is refused (not_finite", ["true"] = "true is refused (wrong_type" }) do
			check({ tap_hold = META .. "[tap_hold]\ntime_activation_seconds = " .. written .. "\n",
				says = { outdated(place, TAP_HOLD, reason .. ", 0.001..10); the canonical default is used") } })
		end
		World.with(META .. "[tap_hold]\ntime_activation_seconds = nan\n", nil, function(world)
			helpers.assert_eq(World.load(world).tap_hold_timeout_ms, 200)
			helpers.assert_contains(World.said(world, "warn")[1], " is refused (not_finite, 0.001..10)")
		end)
	end)

	helpers.it("reads the chord window in milliseconds, up to a second", function()
		check({ config = "[mod_combos]\nsimultaneous_threshold_ms = 1000\n", state = { simultaneous_threshold_ms = 1000 } })
		for written, reason in pairs({ ["1001"] = "above_maximum", ["0"] = "below_minimum", ["50.5"] = "not_integer" }) do
			check({ config = "[mod_combos]\nsimultaneous_threshold_ms = " .. written .. "\n",
				says = { outdated("mod_combos.simultaneous_threshold_ms", CONFIG,
					written .. " is refused (" .. reason .. ", 1..1000); the canonical default is used") } })
		end
	end)

	helpers.it("reads zero as a choice of the one-shot and lone-tap timings, never a negative", function()
		check({ config = "[tap_holds]\nsticky_timeout_ms = 0\nlone_modifier_tap_max_ms = 0\n",
			state = { sticky_timeout_ms = 0, lone_modifier_tap_max_ms = 0 } })
		check({ config = "[tap_holds]\nsticky_timeout_ms = -1\nlone_modifier_tap_max_ms = -1\n", says = {
			outdated("tap_holds.sticky_timeout_ms", CONFIG, "a one-shot timeout is 0 (no time limit) or a positive "
				.. "whole number of milliseconds; the canonical default is used"),
			outdated("tap_holds.lone_modifier_tap_max_ms", CONFIG, "a lone modifier tap window is 0 or a positive "
				.. "whole number of milliseconds; the canonical default is used"),
		} })
	end)

	helpers.it("names a key's own delay it cannot run, and keeps it for the user", function()
		local where = "tap_hold.keys.escape.time_activation_seconds"
		for name, case in pairs({
			["0.2"] = { ms = 200 }, ["10"] = { ms = 10000 },
			["10.005"] = { ms = 10005, reason = "above_maximum" },
			["0"] = { ms = 0, reason = "below_minimum" },
			['"x"'] = { ms = "x", reason = "wrong_type" },
		}) do
			local config = neutral().tap_hold_config
			config.escape = { tap = "copy", hold = "none", timeout_ms = case.ms }
			check({ tap_hold = META .. "[tap_hold.keys.escape]\ntap_action = \"copy\"\ntime_activation_seconds = " .. name .. "\n",
				state = { tap_hold_config = config },
				says = case.reason and { outdated(where, TAP_HOLD, "a key's delay is refused (" .. case.reason
					.. ", 0.001..10 s); the key follows the global delay") } })
		end
	end)
end

local function switch_cases()
	helpers.it("names each switch that is not true or false", function()
		check({ config = "[tap_holds]\nenabled = 1\n[mod_combos]\nenabled = 1\nsymmetric = 1\n"
			.. "[category_enabled]\nkey_combinations = 1\n", says = {
			outdated("mod_combos.symmetric", CONFIG, "a combination symmetry switch is boolean; the canonical default is used"),
			outdated("tap_holds.enabled", CONFIG, "a tap-hold switch is boolean; the neutral state is used"),
			outdated("category_enabled.key_combinations", CONFIG, "a key-combinations switch is boolean; its absent state is used"),
			outdated("mod_combos.enabled", CONFIG, "a chord switch is boolean; its absent state is used"),
		} })
	end)

	helpers.it("reads the four switches of config.toml", function()
		check({ tap_hold = META, config = "[tap_holds]\nenabled = true\n[mod_combos]\nenabled = false\nsymmetric = true\n"
			.. "[category_enabled]\nkey_combinations = false\n",
			state = { tap_holds_enabled = true, mod_combos_enabled = false, combo_symmetric = true, key_combinations_enabled = false } })
	end)

	helpers.it("reads the choices about Karabiner and says the retired one is ignored", function()
		check({ tap_hold = META .. "[karabiner]\nenabled = true\nruntime = \"shared\"\nclose_other_instances = false\n"
			.. "integration_enabled = false\n",
			state = { enabled = false, runtime = "shared", close_other_instances = false },
			loaded = "info karabiner User config loaded (the app uses Karabiner: false).",
			says = { outdated("karabiner.enabled", TAP_HOLD,
				"the retired integration key is ignored; integration_enabled owns consent") } })
	end)

	helpers.it("reads a master switch section that is not a table as absent", function()
		World.with(META, nil, function(world)
			local read = world.config._read_config_part
			world.config._read_config_part = function(path)
				local _, source = read(path)
				return { category_enabled = 3 }, source, nil
			end
			local state, status = World.load(world)
			world.config._read_config_part = read
			helpers.assert_eq({ status, state.key_combinations_enabled }, { "ok", nil })
			helpers.assert_eq(World.said(world), { LOADED })
		end)
	end)
end

local function binding_cases()
	helpers.it("runs a key whose binding is unusable as neutral, naming it", function()
		check({ tap_hold = META .. "[tap_hold.keys]\nescape = 3\n",
			says = { outdated("tap_hold.keys.escape", TAP_HOLD, NOT_A_TABLE) } })
		check({ tap_hold = META .. "[tap_hold.keys]\nescape = [1]\n",
			says = { outdated("tap_hold.keys.escape", TAP_HOLD, AN_ARRAY) } })
	end)

	helpers.it("leaves out a key this build no longer has, naming it", function()
		check({ tap_hold = META .. "[tap_hold.keys.tab]\ntap_action = \"copy\"\n",
			says = { outdated("tap_hold.keys.tab", TAP_HOLD, RETIRED) } })
	end)

	helpers.it("runs the keys as neutral when their table is not one", function()
		check({ tap_hold = META .. "[tap_hold]\nkeys = 3\n", says = {
			"warn karabiner Ignoring the non-table [tap_holds.config] in the saved config — using neutral bindings." } })
		check({ tap_hold = META .. "[tap_hold]\nkeys = []\n", says = { outdated("tap_hold.keys", TAP_HOLD, AN_ARRAY) } })
		check({ tap_hold = "tap_hold = []\n" .. META, says = { outdated("tap_hold", TAP_HOLD, AN_ARRAY) } })
	end)

	helpers.it("survives a tap-hold section that is not a table beside rows of config.toml", function()
		check({ tap_hold = "tap_hold = 3\n" .. META, config = "[tap_holds]\nsticky_timeout_ms = 7\n" })
	end)

	helpers.it("runs a combination as neutral when it is unusable, naming it", function()
		check({ config = "[mod_combos.config]\nescape_then_tab = 3\n",
			says = { outdated("mod_combos.config.escape_then_tab", CONFIG, NOT_A_TABLE) } })
		for _, array in ipairs({ "[]", "[1]" }) do
			check({ config = "[mod_combos.config]\nescape_then_tab = " .. array .. "\n",
				says = { outdated("mod_combos.config.escape_then_tab", CONFIG, AN_ARRAY) } })
		end
		check({ config = "[mod_combos]\nconfig = 3\n", says = {
			"warn karabiner Ignoring the non-table [mod_combos.config] in the saved config — using neutral bindings." } })
		check({ config = "[mod_combos]\nconfig = []\n", says = { outdated("mod_combos.config", CONFIG, AN_ARRAY) } })
		check({ config = "mod_combos = []\n", says = { outdated("mod_combos", CONFIG, AN_ARRAY) } })
	end)

	helpers.it("reads a combination written as one action as its hold, and leaves out a retired one", function()
		check({ config = "[mod_combos.config]\nescape_then_tab = \"copy\"\ntab_then_escape = { tap = \"copy\" }\n",
			state = { mod_combos_config = { esc_tab = { tap = "none", hold = "copy", combo = "none" } } },
			says = { "info karabiner Migrating combo 'esc_tab' from legacy string format.",
				outdated("mod_combos.config.tab_then_escape", CONFIG, RETIRED) } })
	end)

	helpers.it("names an array of either file when the other holds rows", function()
		check({ tap_hold = META .. "[tap_hold.keys]\nescape = [1]\n",
			config = "[tap_holds]\nsticky_timeout_ms = 9\n[mod_combos.config]\nescape_then_tab = []\n",
			state = { sticky_timeout_ms = 9 },
			says = { outdated("tap_hold.keys.escape", TAP_HOLD, AN_ARRAY),
				outdated("mod_combos.config.escape_then_tab", CONFIG, AN_ARRAY) } })
	end)
end

helpers.describe("Remap settings read: timings (config-load-values)", timing_cases)
helpers.describe("Remap settings read: switches (config-load-values)", switch_cases)
helpers.describe("Remap settings read: bindings (config-load-values)", binding_cases)

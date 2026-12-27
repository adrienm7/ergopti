--- tests/unit/keyboard/engine/rule_modules/test_defaults_load.lua

--- ==============================================================================
--- MODULE: Loading The Shipped Remap Defaults
--- DESCRIPTION:
--- Where the shared defaults are looked for, what each value becomes, and the
--- error a broken install raises: it names the file or the section missing.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "keyboard.engine.runtime.defaults"
local PATHS = "core.fs.engine.paths"
local SHARED = helpers.shared("tap_hold/data/defaults.toml")

--- Loads the module fresh.
--- @param options table `{ paths = module or false, sections = function(sections), parsed = any }`.
--- @return boolean ok
--- @return any defaults Or the error.
--- @return string asked The path of the defaults it read.
local function load(options)
	return helpers.with_fresh_modules({ MODULE, PATHS, "core.timing.engine.timings" }, function()
		-- The timing registry reads its own shared file, with the real resolver.
		helpers.provide_timings()
		package.loaded[PATHS] = options.paths or { shared = helpers.shared }
		if options.paths == false then
			package.loaded[PATHS] = nil
			package.preload[PATHS] = function() error("no resolver") end
		end
		local Reader = require("core.text.engine.toml.reader")
		local parse, asked = Reader.parse, nil
		Reader.parse = function(path)
			asked = asked or path
			if options.parsed ~= nil then return options.parsed or nil end
			local parsed = parse(SHARED)
			if options.sections then options.sections(parsed.sections) end
			return parsed
		end
		local ok, result = pcall(require, MODULE)
		Reader.parse, package.preload[PATHS] = parse, nil
		return ok, result, asked
	end)
end

helpers.describe("Remap defaults: where they are (defaults-load)", function()
	helpers.it("asks the shared resolver", function()
		local ok, _, asked = load({ paths = { shared = function(relative)
			helpers.assert_eq(relative:match("^tap_hold/data/"), "tap_hold/data/")
			return helpers.shared(relative)
		end } })
		helpers.assert_eq({ ok, asked }, { true, SHARED })
	end)

	helpers.it("walks up from its own file when the resolver has no answer", function()
		local source = assert(package.searchpath(MODULE, package.path))
		local expected = assert(source:match("^(.*)/macos/keyboard/engine/runtime/defaults%.lua$")) .. "/_shared/tap_hold/data/defaults.toml"
		for name, paths in pairs({ raising = false, ["no table"] = true, ["no function"] = { shared = "/x" }, none = {},
			empty = { shared = function() return "" end }, number = { shared = function() return 3 end },
			["nil"] = { shared = function() return nil end } }) do
			local ok, result, asked = load({ paths = paths })
			helpers.assert_eq({ ok, asked }, { true, expected }, name .. ": " .. tostring(result))
		end
	end)
end)

helpers.describe("Remap defaults: a broken install (defaults-load)", function()
	helpers.it("names the file it cannot read", function()
		for _, parsed in ipairs({ false, "text", {}, { sections = 3 } }) do
			local ok, err = load({ parsed = parsed })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "[karabiner/defaults] _shared/tap_hold/data/defaults.toml not readable: " .. SHARED)
		end
	end)

	helpers.it("names the section it misses", function()
		for _, name in ipairs({ "hs_timeouts", "hs_tap_hold", "hs_combos" }) do
			for _, value in ipairs({ false, "text" }) do
				local ok, err = load({ sections = function(sections) sections[name] = value or nil end })
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "[karabiner/defaults] missing section [" .. name .. "] in defaults.toml")
			end
		end
	end)
end)

helpers.describe("Remap defaults: what they become (defaults-load)", function()
	helpers.it("reads the timings, the switches and the key lists", function()
		local ok, defaults = load({ sections = function(sections)
			sections.hs_timeouts = { simultaneous_threshold_ms = 77, combo_symmetric = true }
		end })
		helpers.assert_eq(ok, true)
		helpers.assert_eq({ defaults.tap_hold_timeout_ms, defaults.tap_hold_max_timeout_ms, defaults.sticky_timeout_ms,
			defaults.tap_min_duration_ms, defaults.simultaneous_threshold_ms, defaults.combo_symmetric },
			{ 200, 10000, 2000, 50, 77, true })
		helpers.assert_eq(defaults.tap_dance_at_once_keys, { delete_or_backspace = true })
		helpers.assert_eq(defaults.tap_dance_risky_keys,
			{ delete_or_backspace = true, spacebar = true, return_or_enter = true, tab = true })
		helpers.assert_eq(defaults.rollover_keys,
			{ escape = true, delete_or_backspace = true, spacebar = true, tab = true, return_or_enter = true })
		helpers.assert_eq(defaults.tap_dance_fields.taps[2], "tap_action_2")
	end)

	helpers.it("reads each key and combination by its slots, and only those", function()
		local ok, defaults = load({ sections = function(sections)
			sections.hs_tap_hold = { a = { tap = "copy", hold = "ctrl", tap_action_2 = "cut", hold_after_taps_1 = "shift", other = "x" },
				b = { hold = "alt" }, c = "text", description = { tap = "no" }, entries = { tap = "no" } }
			sections.hs_combos = { ab = { combo = "copy", tap = "cut", hold = "paste", other = "x" }, ba = { hold = "alt" },
				c = "text", description = { tap = "no" }, entries = { tap = "no" } }
		end })
		helpers.assert_eq(ok, true)
		helpers.assert_eq(defaults.tap_hold, { a = { "copy", "ctrl", tap_action_2 = "cut", hold_after_taps_1 = "shift" }, b = { [2] = "alt" } })
		helpers.assert_eq(defaults.combos, { ab = { "copy", "cut", "paste" }, ba = { [3] = "alt" } })
	end)
end)

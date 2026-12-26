--- tests/unit/onboarding/test_bridge_initial_data_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Bridge Initial Data Tests
--- DESCRIPTION:
--- Pins the exact data of the first page and every reason it is withheld.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding_bridge_mutation_fixture")
local Paths = require("core.fs.engine.paths")
local with_modules, with_field, script = Fixture.with_modules, Fixture.with_field, Fixture.script
local with_locales, FR, FR_STRINGS = Fixture.with_locales, Fixture.FR, Fixture.FR_STRINGS

--- Every host answer of the first page, from named stand-ins.
local function with_sources(body)
	with_modules({
		["hotstrings.engine.magic_key"] = { default = function() return "ù" end },
		["_generated.locale_table"] = { { code = "en" } },
		["hotstrings.engine.catalogue.import_sources"] = { detected = function() return { "espanso" } end },
		["layouts.engine.emulation.number_row_live"] = { available = function() return true end },
	}, function() with_locales({ en = FR }, body) end)
end

local function expected(config_dir)
	return { platform = "linux",
		capabilities = { gesture_registration = false, literal_absolute_paths = true, number_row_live = true },
		locale = "en", strings = FR_STRINGS, default_config_dir = "/virtual/default",
		empty_config_dir = "/virtual/default", config_dir = config_dir,
		metrics_path = "/virtual/data/metrics.sqlite", magic_key_default = "ù",
		locales = { { code = "en" } }, current = {}, import_detected = { "espanso" } }
end

local function quiet_tap_holds(state)
	state.tap_hold_writer = { FILE_NAME = "tap_hold.toml" }
	state.tap_hold_loader = { key_report = function() return { keys = {} } end }
end

local function initial_data_cases()
	helpers.it("sends exactly the page's initial data and titles the window", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		quiet_tap_holds(state)
		with_sources(function()
			local result = bridge.on_message({ action = "ready" }, state)
			helpers.assert_eq(result, { pushed = true, titled = true, data = expected("") })
			helpers.assert_eq(seen.pushes, { { app = "onboarding", code = script("initData", expected("")) } })
			seen.values.config_dir = "/virtual/custom"
			helpers.assert_eq(bridge._build_init_data(state), expected("/virtual/custom"))
		end)
	end)

	helpers.it("reads the tap-hold file the injected writer names", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local asked = {}
		state.tap_hold_writer = { FILE_NAME = "injected.toml" }
		state.tap_hold_loader = { key_report = function(_, file) asked[#asked + 1] = file; return { keys = {} } end }
		seen.values.config_dir = "/virtual/custom"
		with_sources(function() bridge._build_init_data(state) end)
		helpers.assert_true(#asked > 0, "the tap-hold keys were asked")
		for _, file in ipairs(asked) do helpers.assert_eq(file:match("[^/]+$"), "injected.toml") end
	end)

	helpers.it("sends nothing when an owner, the strings or the catalogue is missing", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		quiet_tap_holds(state)
		local function refused() helpers.assert_eq(bridge.on_message({ action = "ready" }, state), { pushed = false }) end
		with_sources(function()
			with_modules({ ["core.i18n.engine.i18n"] = true, ["settings.engine.paths"] = true }, function()
				local i18n, paths = state.i18n, state.config_paths
				state.i18n = nil; refused()
				state.i18n, state.config_paths = i18n, nil; refused()
				state.config_paths = paths
			end)
			with_field(Paths, "shared", function() return nil end, refused)
			with_locales({}, refused)
			state.number_row_live = nil
		end)
		helpers.assert_eq(#log, 1)
		helpers.assert_contains(log[1], "error|The onboarding catalogue is unavailable: ")
		helpers.assert_contains(log[1], "the onboarding catalogue is unreadable")
		helpers.assert_eq(log[1]:sub(-1), ".")
		helpers.assert_eq(seen.pushes, {})
	end)

	helpers.it("refuses a configuration path that names no folder", function()
		local bridge = Fixture.bridge()
		local state = Fixture.state()
		quiet_tap_holds(state)
		state.config_paths.config = function() return "config.toml" end
		with_sources(function()
			local ok, detail = pcall(bridge.on_message, { action = "ready" }, state)
			helpers.assert_eq(ok, false)
			local message = "a config.toml path names its folder"
			helpers.assert_eq(tostring(detail):match("^[^\n]*"):sub(-#message), message)
		end)
	end)

	helpers.it("greys the number-row order unless the session grants it literally", function()
		local bridge, log = Fixture.bridge()
		local state = Fixture.state()
		quiet_tap_holds(state)
		with_sources(function()
			local function capability(available)
				state.number_row_live = { available = available }
				return bridge._build_init_data(state).capabilities.number_row_live
			end
			helpers.assert_eq(capability(function() return "yes" end), "platform_reason.number_row_live_session")
			helpers.assert_eq(capability(function() return false, "no_source_layout" end),
				"platform_reason.number_row_live_no_layout")
			helpers.assert_eq(log, {})
			helpers.assert_eq(capability(function() error("registry", 0) end), "platform_reason.number_row_live_session")
			helpers.assert_eq(log, { "error|The number-row capability could not be read: registry." })
		end)
	end)
end

helpers.describe("onboarding bridge initial data", initial_data_cases)

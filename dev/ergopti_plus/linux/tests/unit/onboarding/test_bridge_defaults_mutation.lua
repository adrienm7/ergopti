--- tests/unit/onboarding/test_bridge_defaults_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Bridge Default Owners Tests
--- DESCRIPTION:
--- The daemon passes a state that names few owners: every other one is the
--- driver's own module. These cases run each action on an empty state whose
--- modules are recorded stand-ins, so each name is the one really loaded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding_bridge_mutation_fixture")
local Picker = require("settings.ui.dir_picker")
require("settings.engine.migration.file_inverse")
local with_modules, with_field = Fixture.with_modules, Fixture.with_field

--- Maps the fixture's state owners onto the module names the bridge loads.
local function defaults()
	local fake, seen = Fixture.state()
	local ledger = seen.ledger
	local modules = {
		["core.i18n.engine.i18n"] = fake.i18n,
		["hotstrings.engine.magic_key"] = { default = function() return "★" end },
		["settings.engine.paths"] = fake.config_paths,
		["menu.engine.manifest_reader"] = { sparse_operation = function(path, value)
			ledger[#ledger + 1] = "manifest " .. path
			return fake.manifest.sparse_operation(path, value)
		end },
		["core.text.engine.toml_codec.writer"] = nil,
		["core.fs.adapters.file_system"] = fake.file_system,
		["core.fs.adapters.storage"] = fake.storage,
		["core.ui.ui.webview_manager"] = fake.webview_manager,
		["core.process.adapters.shell_runner"] = {},
		["settings.engine.folder_volume"] = fake.folder_volume,
		["platform.focus.application_notifier"] = fake.notifier,
		["tap_hold.engine.writer"] = { FILE_NAME = "tap_hold.toml",
			import_recommended = function(path) ledger[#ledger + 1] = "import " .. path; return true end },
		["tap_hold.engine.loader"] = {
			key_report = function() return { keys = { caps_lock = "recommended" } } end,
			preset_keys = function() return { caps_lock = { hold_layer = "nav" } } end,
		},
		["layouts.engine.layers.preset"] = { IMPORTED = "imported", KEPT = "kept",
			read = function() return { layer_id = "nav" } end,
			import_if_absent = function() ledger[#ledger + 1] = "layer"; return { status = "other" } end },
	}
	return modules, seen, fake
end

helpers.describe("onboarding bridge default owners", function()
	helpers.it("finishes a setup on the driver's own modules", function()
		-- The publication pins the genuine writer module: only its write is replaced.
		local Writer = require("core.text.engine.toml_codec.writer")
		local modules, seen, fake = defaults()
		local bridge = Fixture.bridge()
		with_field(Writer, "batch_write", function(path)
			seen.ledger[#seen.ledger + 1] = "batch_write " .. path
			return true
		end, function()
			with_modules(modules, function()
				local finish = Fixture.finish_message({ operations = {
					{ path = "gestures.enabled", value = true },
					{ path = "tap_holds.keys.caps_lock", value = true },
				} })
				local state = { restart = function() return false end,
					prepare_destination = function() return true end }
				helpers.assert_eq(bridge.on_message(finish, state), { done = true, restarted = false })
			end)
		end)
		helpers.assert_eq(seen.ledger, {
			"manifest gestures.enabled", "manifest gestures.enabled",
			"persist_locale fr", "set_config_dir /virtual/target", "manifest gestures.enabled",
			"batch_write /virtual/target/config.toml", "import /virtual/target/tap_hold.toml", "layer",
			"storage.set true", "hide onboarding", "volume /virtual/target",
		})
		helpers.assert_true(rawequal(seen.volume.notifier, fake.notifier))
	end)

	helpers.it("opens, previews, selects, browses and reloads on the driver's own modules", function()
		local modules, seen = defaults()
		local bridge = Fixture.bridge()
		with_modules(modules, function()
			local ready = bridge.on_message({ action = "ready" }, {})
			helpers.assert_eq(ready.pushed, true)
			helpers.assert_eq(ready.data.metrics_path, "/virtual/data/metrics.sqlite")
			helpers.assert_eq(ready.data.current, { ["tap_holds.keys.caps_lock"] = true })
			helpers.assert_eq(bridge.on_message({ action = "previewLocale", locale = "fr" }, {}).pushed, true)
			helpers.assert_eq(bridge.on_message({ action = "localeSelected", locale = "fr" }, {}), { accepted = true })
			with_field(Picker, "pick", function(shell, paths, translator)
				helpers.assert_true(rawequal(shell, modules["core.process.adapters.shell_runner"]))
				helpers.assert_true(rawequal(paths, modules["settings.engine.paths"]))
				-- A key the chosen strings lack comes from the running language.
				helpers.assert_eq(translator.get("no.such.key"), "running:no.such.key")
				return "/virtual/picked"
			end, function()
				helpers.assert_eq(bridge.on_message({ action = "pickConfigDir" }, {}),
					{ picked = true, path = "/virtual/picked" })
			end)
			helpers.assert_eq(bridge.on_message({ action = "resolveMetricsPath", request = 3 }, {}),
				{ pushed = true, path = "/virtual/data/metrics.sqlite" })
			local loaded = bridge.on_message({ action = "loadExistingConfig", request = 2, config_dir = "" }, {})
			helpers.assert_eq(loaded, { loaded = true, values = { ["tap_holds.keys.caps_lock"] = true } })
		end)
		helpers.assert_eq(#seen.pushes, 5)
	end)

	helpers.it("reads an empty folder field as the state's default folder", function()
		local bridge = Fixture.bridge()
		local state = Fixture.state()
		state.tap_hold_writer = { FILE_NAME = "tap_hold.toml" }
		local asked
		state.tap_hold_loader = { key_report = function(_, path) asked = path; return { keys = {} } end }
		state.config_paths.default_config_dir = function() return "/virtual/own-default" end
		bridge.on_message({ action = "loadExistingConfig", request = 1, config_dir = "" }, state)
		helpers.assert_eq(asked, "/virtual/own-default/tap_hold.toml")
	end)
end)

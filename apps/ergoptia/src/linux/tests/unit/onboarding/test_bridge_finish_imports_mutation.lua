--- tests/unit/onboarding/test_bridge_finish_imports_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Bridge Finish Import Tests
--- DESCRIPTION:
--- Pins the tap-hold and navigation layer imports and the restart that ends
--- a committed setup.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding_bridge_mutation_fixture")
local Paths = require("core.fs.engine.paths")
local TomlCodec = require("core.text.engine.toml_codec")
-- Loaded before any case swaps the migration module it may itself require.
require("settings.engine.migration.file_inverse")
local with_modules = Fixture.with_modules
local message = Fixture.finish_message
local DONE = Fixture.DONE
local TARGET = Fixture.TARGET

local CAPS = { path = "tap_holds.keys.caps_lock", value = true }
local DEFAULTS = "tap_hold/data/defaults.toml"

--- A state whose tap-hold and layer owners are recorded stand-ins.
local function importing(keys)
	local bridge, log = Fixture.bridge()
	local state, seen = Fixture.state()
	local got = { preset_paths = {}, preset = { caps_lock = { hold_layer = "nav" }, tab = {}, lalt = "native" },
		answer = { true }, layer = { { status = "imported", path = "/virtual/target/layers.toml" } } }
	state.tap_hold_loader = { preset_keys = function(path)
		got.preset_paths[#got.preset_paths + 1] = path
		return got.preset
	end }
	state.tap_hold_writer = { FILE_NAME = "tap_hold.toml", import_recommended = function(path, ids, preset)
		got.imported = { path = path, keys = ids, preset = preset }
		return got.answer[1], got.answer[2]
	end }
	state.layer_preset = {
		IMPORTED = "imported", KEPT = "kept",
		read = function(root, decode) got.read = { root, decode }; return { layer_id = "nav" } end,
		import_if_absent = function(opts)
			got.layer_opts = opts
			return got.layer[1], got.layer[2]
		end,
	}
	local finish = message({ operations = keys or { CAPS } })
	local function run()
		helpers.assert_eq(bridge.on_message(finish, state), DONE)
		return log
	end
	return run, state, seen, got
end

local COMMITTED = "success|Onboarding answers committed (0 configuration row(s))."


local NOT_RESTARTED =
	"error|The daemon could not restart on the new configuration; it applies at the next start."

local function import_cases()
	helpers.it("imports the checked keys and the layer their hold enters", function()
		local run, _, seen, got = importing()
		local log = run()
		helpers.assert_eq(got.imported,
			{ path = TARGET .. "/tap_hold.toml", keys = { "caps_lock" }, preset = got.preset })
		helpers.assert_eq(got.preset_paths, { Paths.shared(DEFAULTS), Paths.shared(DEFAULTS) })
		helpers.assert_eq(got.read[1], Paths.shared_root())
		helpers.assert_true(rawequal(got.read[2], TomlCodec.decode))
		helpers.assert_eq(got.layer_opts, { shared_root = Paths.shared_root(), config_dir = TARGET,
			toml_decode = TomlCodec.decode })
		helpers.assert_eq(log, { COMMITTED,
			"success|Recommended navigation layer imported into '/virtual/target/layers.toml'." })
		helpers.assert_eq(seen.errors, {})
	end)

	helpers.it("says why an existing layer file is kept", function()
		for _, case in ipairs({
			{ nil, "info|'/l' is kept: the wizard never replaces a layer file." },
			{ "yours", "info|'/l' is kept: the wizard never replaces a layer file (yours)." },
		}) do
			local run, _, seen, got = importing()
			got.layer = { { status = "kept", path = "/l", detail = case[1] } }
			helpers.assert_eq(run(), { COMMITTED, case[2] })
			helpers.assert_eq(seen.errors, {})
		end
		local run, _, _, got = importing()
		got.layer = { { status = "other" } }
		helpers.assert_eq(run(), { COMMITTED })
	end)

	helpers.it("imports a layer only for a key whose recommended hold enters it", function()
		local run, _, seen, got = importing({ { path = "tap_holds.keys.tab", value = true },
			{ path = "tap_holds.keys.left_alt", value = true } })
		got.preset = { tab = { hold_layer = "other" }, left_alt = "native" }
		helpers.assert_eq(run(), { COMMITTED })
		helpers.assert_nil(got.layer_opts)
		helpers.assert_eq(seen.errors, {})
		run, _, _, got = importing({ CAPS, { path = "tap_holds.keys.tab", value = true } })
		run()
		helpers.assert_true(got.layer_opts ~= nil, "one entering key is enough, whatever follows it")
	end)

	helpers.it("reports a layer that could not be written", function()
		for _, case in ipairs({
			{ function() return nil, "disk full" end, "disk full" },
			{ function() error("broken preset", 0) end, "broken preset" },
		}) do
			local run, state, seen = importing()
			state.layer_preset.import_if_absent = case[1]
			helpers.assert_eq(run(),
				{ COMMITTED, "error|The recommended navigation layer was not imported: " .. case[2] .. "." })
			helpers.assert_eq(seen.errors, { "onboarding.error.nav_layer_import" })
		end
	end)

	helpers.it("imports no layer once the keys were refused", function()
		for _, case in ipairs({
			{ function() return false, "does not parse" end, "does not parse" },
			{ function() return "yes" end, "yes" },
			{ function() error("io", 0) end, "io" },
		}) do
			local run, state, seen, got = importing()
			state.tap_hold_writer.import_recommended = case[1]
			helpers.assert_eq(run(), { COMMITTED, "error|The tap-hold keys were not imported: " .. case[2] .. "." })
			helpers.assert_eq(seen.errors, { "onboarding.error.tap_holds_import" })
			helpers.assert_nil(got.layer_opts)
		end
	end)
end

helpers.describe("onboarding finish imports", import_cases)

local function import_refusal_cases()
	helpers.it("reports an unavailable tap-hold owner", function()
		for _, field in ipairs({ "tap_hold_writer", "tap_hold_loader" }) do
			local run, state, seen, got = importing()
			state[field] = nil
			with_modules({ ["tap_hold.engine.writer"] = true, ["tap_hold.engine.loader"] = true }, function()
				helpers.assert_eq(run(),
					{ COMMITTED, "error|The tap-hold keys were not imported: the tap-hold writer is unavailable." })
			end)
			helpers.assert_eq(seen.errors, { "onboarding.error.tap_holds_import" })
			helpers.assert_nil(got.layer_opts)
		end
	end)

	helpers.it("imports nothing when no key is checked", function()
		local run, _, seen, got = importing({ { path = "tap_holds.keys.caps_lock", value = false } })
		run()
		helpers.assert_nil(got.imported)
		helpers.assert_nil(got.layer_opts)
		helpers.assert_eq(seen.errors, {})
	end)
end

helpers.describe("onboarding finish import refusals", import_refusal_cases)

local function restart_cases()
	helpers.it("warns and checks the folder unless the restart is literally confirmed", function()
		for _, restart in ipairs({
			function() return false end, function() return "yes" end, function() error("no") end, false,
		}) do
			local bridge, log = Fixture.bridge()
			local state, seen = Fixture.state()
			helpers.assert_eq(bridge.on_message(message(), state), DONE)
			for index = #log, 1, -1 do log[index] = nil end
			for index = #seen.ledger, 1, -1 do seen.ledger[index] = nil end
			state.restart = restart or nil
			helpers.assert_eq(bridge.on_message(message(), state), { done = true, restarted = false })
			helpers.assert_eq({ seen.ledger[7], seen.ledger[8] }, { "notify_restart_required", "volume " .. TARGET })
			helpers.assert_true(rawequal(seen.volume.notifier, state.notifier))
			helpers.assert_eq(log[2], NOT_RESTARTED)
		end
	end)

	helpers.it("finishes without the optional notice, volume check, view or storage", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		state.restart = function() return false end
		state.notify_restart_required = nil
		state.folder_volume = nil
		state.storage = nil
		state.webview_manager = nil
		with_modules({ ["settings.engine.folder_volume"] = true, ["core.fs.adapters.storage"] = true,
			["core.ui.ui.webview_manager"] = true }, function()
			helpers.assert_eq(bridge.on_message(message(), state), { done = true, restarted = false })
		end)
		helpers.assert_eq(log, { "success|Onboarding answers committed (1 configuration row(s)).",
			"error|The answers that open a window were not stored: the storage adapter is unavailable.", NOT_RESTARTED })
		helpers.assert_eq(seen.errors, {})
	end)

	helpers.it("tolerates a failing window close and restart notice", function()
		local bridge = Fixture.bridge()
		local state = Fixture.state()
		state.restart = function() return false end
		state.webview_manager.hide = function() error("gone") end
		state.notify_restart_required = function() error("gone") end
		helpers.assert_eq(bridge.on_message(message(), state), { done = true, restarted = false })
		state.webview_manager.hide = nil
		helpers.assert_eq(bridge.on_message(message(), state), { done = true, restarted = false })
	end)
end

helpers.describe("onboarding finish restart", restart_cases)

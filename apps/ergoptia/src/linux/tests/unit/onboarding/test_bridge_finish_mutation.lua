--- tests/unit/onboarding/test_bridge_finish_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Bridge Finish Tests
--- DESCRIPTION:
--- Pins the order of every Finish side effect and each refusal with its
--- message and log, before anything is written.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding_bridge_mutation_fixture")
local Paths = require("core.fs.engine.paths")
-- Loaded before any case swaps the migration module it may itself require.
require("settings.engine.migration.file_inverse")
local with_modules = Fixture.with_modules
local with_field = Fixture.with_field
local message = Fixture.finish_message
local committed_ledger = Fixture.committed_ledger
local DONE = Fixture.DONE
local REFUSED = Fixture.REFUSED
local TARGET = Fixture.TARGET

local function commit_cases()
	helpers.it("applies language, folder, rows, import answer and restart in order", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		helpers.assert_eq(bridge.on_message(message(), state), DONE)
		helpers.assert_eq(seen.ledger, committed_ledger())
		helpers.assert_eq(seen.write.rows, { { section = "gestures", key = "enabled", value = true, origin = "state" } })
		helpers.assert_true(rawequal(seen.write.files, state.file_system))
		helpers.assert_eq(seen.write.source, { status = "absent" })
		helpers.assert_eq(seen.errors, {})
		helpers.assert_eq(log, { "success|Onboarding answers committed (1 configuration row(s))." })
	end)

	helpers.it("refuses when a persistence authority is missing, before any change", function()
		local bridge, log = Fixture.bridge()
		local absent = { ["core.i18n.engine.i18n"] = true, ["settings.engine.paths"] = true,
			["menu.engine.manifest_reader"] = true, ["core.text.engine.toml_codec.writer"] = true }
		local arrangements = {
			function(state) state.i18n = nil end,
			function(state) state.config_paths = nil end,
			function(state) state.manifest = nil end,
			function(state) state.writer = nil end,
			function(state) state.writer = {} end,
		}
		for _, arrange in ipairs(arrangements) do
			local state, seen = Fixture.state()
			arrange(state)
			with_modules(absent, function()
				helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
			end)
			helpers.assert_eq(seen.ledger, {})
			helpers.assert_eq(seen.errors, { "onboarding.error.write_failed" })
		end
		helpers.assert_eq(#log, 5)
		for _, line in ipairs(log) do
			helpers.assert_eq(line, "error|Onboarding finish refused — a persistence authority is unavailable.")
		end
	end)

	helpers.it("names why a payload is refused and changes nothing", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		local function refused(finish, line, key)
			for index = #log, 1, -1 do log[index] = nil end
			seen.errors = {}
			state.notify_error = function(reported) seen.errors[#seen.errors + 1] = reported end
			helpers.assert_eq(bridge.on_message(finish, state), REFUSED)
			helpers.assert_eq(log, { line })
			helpers.assert_eq(seen.errors, { key or "onboarding.error.invalid_answers" })
			helpers.assert_eq(seen.ledger, {})
		end
		local invalid = "error|Onboarding finish refused — the language or the configuration folder is invalid."
		refused({ action = "finish" }, "error|Onboarding finish refused — answers are missing.")
		refused({ action = "finish", answers = "yes" }, "error|Onboarding finish refused — answers are missing.")
		refused(message({ locale = "de" }), invalid)
		refused(message({ config_dir = "relative" }), invalid)
		refused(message({ import_now = "yes" }),
			"error|Onboarding finish refused — the import answer is not true or false.")
		refused(message({ operations = { { path = "nowhere", value = true } } }),
			"error|Onboarding finish refused — operation 1 names no wizard path.")
		refused(message({ operations = { { path = "hotstrings.trigger_char", value = " " } } }),
			"error|Onboarding finish refused — hotstrings.trigger_char: the trigger character must be visible text.",
			"dialog.magic_key.error_empty")
	end)
end

helpers.describe("onboarding finish commit", commit_cases)

local function refusal_cases()
	helpers.it("refuses answers it cannot validate without a catalogue", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		with_field(Paths, "shared", function() return nil end, function()
			helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		end)
		helpers.assert_eq(#log, 1)
		helpers.assert_contains(log[1], "error|Onboarding finish refused — ")
		helpers.assert_contains(log[1], "the onboarding catalogue is unreadable")
		helpers.assert_eq(log[1]:sub(-1), ".")
		helpers.assert_eq(seen.errors, { "onboarding.error.invalid_answers" })
		helpers.assert_eq(seen.ledger, {})
	end)

	helpers.it("needs a file system able to read a classified source", function()
		local bridge, log = Fixture.bridge()
		for _, files in ipairs({ false, {} }) do
			local state, seen = Fixture.state()
			state.file_system = files or nil
			with_modules({ ["core.fs.adapters.file_system"] = true }, function()
				helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
			end)
			helpers.assert_eq(seen.errors, { "onboarding.error.write_failed" })
			helpers.assert_eq(seen.ledger, {})
		end
		helpers.assert_eq(log, {}, "refused before any publication is built")
	end)

	helpers.it("versions the destination with the folder's own tap-hold file by default", function()
		local bridge, log = Fixture.bridge()
		local booted, result = nil, {}
		local migrate = { REGISTRY_PATH = "registry.toml", boot = function(opts) booted = opts; return result end }
		with_modules({ ["settings.engine.migration.migrate"] = migrate,
			["tap_hold.engine.shared_file"] = { FILE_NAME = "tap_hold.toml" } }, function()
			local state = Fixture.state()
			state.prepare_destination = nil
			helpers.assert_eq(bridge.on_message(message(), state), DONE)
			helpers.assert_eq(booted, { path = TARGET .. "/config.toml", driver = "linux",
				registry_path = Paths.shared("registry.toml"),
				companions = { ["tap_hold.toml"] = TARGET .. "/tap_hold.toml" } })
			for index = #log, 1, -1 do log[index] = nil end
			result = { read_only = true, detail = "newer version" }
			local refused_state, seen = Fixture.state()
			refused_state.prepare_destination = "not a function"
			helpers.assert_eq(bridge.on_message(message(), refused_state), REFUSED)
			helpers.assert_nil(seen.write)
			helpers.assert_eq(seen.errors, { "onboarding.error.write_failed" })
			helpers.assert_eq(log, {
				"error|Onboarding config write failed: the destination cannot be written: newer version." })
		end)
	end)
end

helpers.describe("onboarding finish refusals", refusal_cases)

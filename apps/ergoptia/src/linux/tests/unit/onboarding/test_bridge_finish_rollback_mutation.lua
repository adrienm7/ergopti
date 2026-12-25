--- tests/unit/onboarding/test_bridge_finish_rollback_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Bridge Finish Rollback Tests
--- DESCRIPTION:
--- Pins the rollback of language and folder, the retained debt, the owner
--- checks, the crash reports and the reentrancy gate.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding_bridge_mutation_fixture")
-- Loaded before any case swaps the migration module it may itself require.
require("settings.engine.migration.file_inverse")
local message = Fixture.finish_message
local committed_ledger = Fixture.committed_ledger
local DONE = Fixture.DONE
local REFUSED = Fixture.REFUSED
local TARGET = Fixture.TARGET

local function rollback_cases()
	helpers.it("restores nothing that never changed when the language is refused", function()
		local bridge, log = Fixture.bridge()
		for _, case in ipairs({
			{ function() return false end, "operation was not confirmed" },
			{ function() return "saved" end, "operation was not confirmed" },
			{ function() error("store locked", 0) end, "store locked" },
		}) do
			for index = #log, 1, -1 do log[index] = nil end
			local state, seen = Fixture.state()
			state.i18n.persist_locale = case[1]
			helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
			helpers.assert_eq(seen.ledger, {})
			helpers.assert_eq(seen.errors, { "onboarding.error.locale_persist_failed" })
			helpers.assert_eq(log, { "error|Onboarding locale failed: " .. case[2] .. "." })
		end
	end)

	helpers.it("accepts any truthy folder answer and reports each refused one with its detail", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		local genuine = state.config_paths.set_config_dir
		state.config_paths.set_config_dir = function(value) genuine(value); return "moved" end
		helpers.assert_eq(bridge.on_message(message(), state), DONE)
		for _, case in ipairs({
			{ function() return false, "read only" end, "read only" },
			{ function() return nil end, "operation was not confirmed" },
		}) do
			for index = #log, 1, -1 do log[index] = nil end
			state, seen = Fixture.state()
			state.config_paths.set_config_dir = case[1]
			helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
			helpers.assert_eq(seen.ledger, { "persist_locale fr", "set_locale en" })
			helpers.assert_eq(seen.errors, { "paths_editor.save_failed" })
			helpers.assert_eq(log, { "error|Onboarding config directory failed: " .. case[2] .. "." })
		end
	end)

	helpers.it("restores the folder then the language after a failed write", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		state.writer.batch_write = function() return false, "disk full" end
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		helpers.assert_eq(seen.ledger, { "persist_locale fr", "set_config_dir " .. TARGET,
			"prepare " .. TARGET .. "/config.toml", "set_config_dir /virtual/default", "set_locale en" })
		helpers.assert_eq(seen.errors, { "onboarding.error.write_failed" })
		helpers.assert_eq(log, { "error|Onboarding config write failed: disk full." })
	end)

	helpers.it("never overwrites a value someone else changed meanwhile", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		state.writer.batch_write = function()
			seen.values.config_dir, seen.values.locale = "/virtual/foreign", "de"
			return false, "conflict"
		end
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		helpers.assert_eq(seen.ledger,
			{ "persist_locale fr", "set_config_dir " .. TARGET, "prepare " .. TARGET .. "/config.toml" })
		helpers.assert_eq(log, {
			"error|Onboarding config write failed: conflict.",
			"error|Onboarding rollback refused after an external config directory change.",
			"error|Onboarding rollback refused after an external locale change.",
		})
	end)
end

helpers.describe("onboarding finish rollback", rollback_cases)

local function foreign_value_cases()
	helpers.it("holds the setup back while a foreign value stands, then resumes", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local conflict = true
		state.writer.batch_write = function()
			if not conflict then return true end
			seen.values.config_dir = "/virtual/foreign"
			return false, "conflict"
		end
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		conflict = false
		local before = #seen.ledger
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		helpers.assert_eq(#seen.ledger, before)
		seen.values.config_dir = "/virtual/default"
		helpers.assert_eq(bridge.on_message(message(), state), DONE)
	end)

	helpers.it("never reopens a settled folder restore", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		state.config_paths.set_config_dir = function() return false end
		local restore = false
		local persist = state.i18n.persist_locale
		state.i18n.set_locale = function(value)
			if restore then seen.values.locale = value end
			return restore
		end
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		-- Changed after its phase settled: no business of this wizard any more.
		seen.values.config_dir = "/virtual/foreign"
		restore = true
		state.writer = state.writer
		state.i18n.persist_locale = persist
		local result = bridge.on_message({ action = "loadExistingConfig", request = 1, config_dir = "relative" }, state)
		helpers.assert_eq(result, { loaded = false }, "the debt is settled, only the folder is refused")
	end)

	helpers.it("treats an unreadable value as changed by someone else", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		state.writer.batch_write = function()
			state.broken = true
			return false, "conflict"
		end
		local genuine = state.i18n.get_locale
		state.i18n.get_locale = function()
			if state.broken then error("gone", 0) end
			return genuine()
		end
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		helpers.assert_eq(log[2], "error|Onboarding rollback refused after an external locale change.")
		helpers.assert_eq(seen.ledger[#seen.ledger], "set_config_dir /virtual/default")
	end)
end

helpers.describe("onboarding finish foreign values", foreign_value_cases)

local function debt_cases()
	helpers.it("keeps a refused restore as debt and settles it before anything else", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		local genuine = state.config_paths.set_config_dir
		local acknowledge = false
		-- The inverse restores the value but only later confirms it literally.
		state.config_paths.set_config_dir = function(value)
			genuine(value)
			if value == TARGET then return true end
			return acknowledge or "unconfirmed"
		end
		local full = true
		state.writer.batch_write = function()
			if full then return false, "disk full" end
			return true
		end
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		helpers.assert_eq(log[2], "error|Onboarding rollback debt remains for config directory.")
		local function inverses()
			local directory, locale = 0, 0
			for _, line in ipairs(seen.ledger) do
				if line == "set_config_dir /virtual/default" then directory = directory + 1 end
				if line == "set_locale en" then locale = locale + 1 end
			end
			return directory, locale
		end
		helpers.assert_eq({ inverses() }, { 1, 1 })
		local before = #seen.ledger
		for _, action in ipairs({ "ready", "loadExistingConfig" }) do
			seen.errors = {}
			helpers.assert_eq(bridge.on_message({ action = action, request = 1 }, state), { pushed = false })
			helpers.assert_eq(seen.errors, { "onboarding.error.write_failed" })
		end
		seen.errors = {}
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		helpers.assert_eq(seen.errors, { "onboarding.error.write_failed" })
		helpers.assert_eq({ inverses() }, { 4, 1 }, "the unconfirmed inverse is retried, the confirmed one is not")
		helpers.assert_eq(#seen.ledger, before + 3, "nothing but that retry happens while the debt remains")
		acknowledge = true
		full = false
		helpers.assert_eq(bridge.on_message(message(), state), DONE)
		helpers.assert_eq(seen.ledger[before + 4], "set_config_dir /virtual/default")
	end)

	helpers.it("starts a new publication once an idle one lost its owners", function()
		local bridge = Fixture.bridge()
		local state = Fixture.state()
		helpers.assert_eq(bridge.on_message(message(), state), DONE)
		state.writer = { batch_write = function() return true end }
		helpers.assert_eq(bridge.on_message(message(), state), DONE)
		state.writer = { batch_write = function() return true end }
		state.tap_hold_writer = { FILE_NAME = "tap_hold.toml" }
		state.tap_hold_loader = { key_report = function() return { keys = {} } end }
		local result = bridge.on_message({ action = "loadExistingConfig", request = 1, config_dir = "/virtual/x" }, state)
		helpers.assert_eq(result.loaded, true)
	end)
end

helpers.describe("onboarding finish restore debt", debt_cases)

local function owner_cases()
	helpers.it("writes nothing once any owner it started with was replaced", function()
		local swaps = {
			writer = function(state) state.writer = { batch_write = state.writer.batch_write } end,
			file_system = function(state) state.file_system = { read_with_status = state.file_system.read_with_status } end,
			config_paths = function(state)
				local copy = {}
				for key, value in pairs(state.config_paths) do copy[key] = value end
				state.config_paths = copy
			end,
			i18n = function(state)
				local copy = {}
				for key, value in pairs(state.i18n) do copy[key] = value end
				state.i18n = copy
			end,
			batch_write = function(state) state.writer.batch_write = function() return true end end,
		}
		for _, owner in ipairs({ { "config_paths", "set_config_dir" }, { "config_paths", "get_config_dir" },
			{ "i18n", "set_locale" }, { "i18n", "get_locale" }, { "i18n", "persist_locale" } }) do
			swaps[owner[2]] = function(state)
				local original = state[owner[1]][owner[2]]
				state[owner[1]][owner[2]] = function(...) return original(...) end
			end
		end
		for name, swap in pairs(swaps) do
			local bridge, log = Fixture.bridge()
			local state, seen = Fixture.state()
			state.prepare_destination = function() swap(state); return true end
			helpers.assert_eq(bridge.on_message(message(), state), REFUSED, name)
			helpers.assert_nil(seen.write, name)
			helpers.assert_eq(log[1],
				"error|Onboarding config write failed: the previous wizard publication remains unsettled.", name)
		end
	end)

	helpers.it("has no side effect when its owners are unstable from the start", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local writer = state.writer
		state.writer = nil
		local reads = 0
		setmetatable(state, { __index = function(_, key)
			if key ~= "writer" then return nil end
			reads = reads + 1
			return reads == 1 and writer or { batch_write = writer.batch_write }
		end })
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		helpers.assert_eq(seen.ledger, {})
		helpers.assert_eq(seen.errors, {})
	end)

	helpers.it("reports a crash while applying and stays usable", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		local genuine = state.i18n.get_locale
		local crash = true
		state.i18n.get_locale = function()
			if crash then error("no locale", 0) end
			return genuine()
		end
		helpers.assert_eq(bridge.on_message(message(), state), REFUSED)
		helpers.assert_eq(seen.errors, { "onboarding.error.write_failed" })
		helpers.assert_contains(log[1], "error|Onboarding commit refused after a native callback failure: ")
		helpers.assert_contains(log[1], "no locale")
		helpers.assert_eq(log[1]:sub(-1), ".")
		crash = false
		helpers.assert_eq(bridge.on_message(message(), state), DONE)
	end)
end

helpers.describe("onboarding finish owner changes", owner_cases)

local function gate_cases()
	helpers.it("reports a crash while validating and releases its gate", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		local genuine = state.config_paths.default_config_dir
		state.config_paths.default_config_dir = function() error("no home", 0) end
		helpers.assert_eq(bridge.on_message(message({ config_dir = "" }), state), REFUSED)
		helpers.assert_eq(seen.errors, { "onboarding.error.write_failed" })
		helpers.assert_contains(log[1], "error|Onboarding finish refused after a native handler failure: ")
		helpers.assert_contains(log[1], "no home")
		helpers.assert_eq(log[1]:sub(-1), ".")
		state.config_paths.default_config_dir = genuine
		helpers.assert_eq(bridge.on_message(message(), state), DONE)
	end)

	helpers.it("refuses every reentrant request while a finish runs", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local nested = {}
		local genuine = state.i18n.persist_locale
		state.i18n.persist_locale = function(value)
			nested.finish = bridge.on_message(message(), state)
			nested.ready = bridge.on_message({ action = "ready" }, state)
			nested.load = bridge.on_message({ action = "loadExistingConfig", request = 1 }, state)
			return genuine(value)
		end
		helpers.assert_eq(bridge.on_message(message(), state), DONE)
		helpers.assert_eq(nested, { finish = REFUSED, ready = { pushed = false }, load = { pushed = false } })
		helpers.assert_eq(seen.ledger, committed_ledger())
		helpers.assert_eq(seen.errors, {})
	end)

	helpers.it("logs a failure it cannot show the user", function()
		local bridge, log = Fixture.bridge()
		local state = Fixture.state()
		state.notify_error = nil
		bridge.on_message({ action = "finish" }, state)
		helpers.assert_eq(log[2],
			"error|Onboarding failure 'onboarding.error.invalid_answers' has no notifier to reach the user.")
		state.notify_error = function() error("no dialog", 0) end
		helpers.assert_eq(bridge.on_message({ action = "finish" }, state), REFUSED)
		helpers.assert_eq(log[4],
			"error|Onboarding failure 'onboarding.error.invalid_answers' could not be shown: no dialog.")
	end)
end

helpers.describe("onboarding finish gate and notices", gate_cases)

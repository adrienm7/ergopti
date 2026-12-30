--- tests/unit/settings/ui/test_paths_bridge_saving_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Bridge Saving
--- DESCRIPTION:
--- Pins what a save does, in order, and when the window stays open.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("tests.unit.settings.ui.paths_bridge_fixture")
local with_bridge = Bridge.with_bridge
local fixture = Bridge.fixture
local send = Bridge.send
local owned = Bridge.owned

local SAVE = { action = "save", configDir = "/new", logsDir = "/typed" }

local function register_persisted_save_cases()
	helpers.it("stores, moves the logger, reloads and closes", function()
		with_bridge(function(bridge, env)
			local state, calls = fixture()
			helpers.assert_eq(send(bridge, state, SAVE), { saved = true, hidden = true, reloaded = true })
			helpers.assert_eq(calls.saved, { { config = "/new", logs = "/typed" } })
			helpers.assert_eq(calls.prepared, { "/typed/n" })
			helpers.assert_eq(calls.repoints, 1)
			helpers.assert_eq(calls.reloads, 1)
			helpers.assert_eq(#calls.checks, 0)
			helpers.assert_eq(calls.hidden, { "paths_editor" })
			helpers.assert_eq(env.logs, { "info: Logs now written to /logs.",
				"success: Configuration directory persisted: /config" })
		end)
	end)

	helpers.it("keeps the stored logs folder when the page sends none", function()
		for _, sent in ipairs({ false, 4 }) do
			with_bridge(function(bridge)
				local state, calls = fixture()
				state.config_paths.normalize_logs_dir = nil
				local result = send(bridge, state, { action = "save", configDir = "/new", logsDir = sent })
				helpers.assert_eq(result.saved, true)
				helpers.assert_eq(calls.saved, { { config = "/new" } })
				helpers.assert_eq(#calls.prepared, 0)
				helpers.assert_eq(calls.repoints, 0)
			end)
		end
	end)

	helpers.it("prepares no folder for the default or an emptied logs folder", function()
		for _, normalized in ipairs({ "", "/logs-default" }) do
			with_bridge(function(bridge)
				local state, calls = fixture()
				state.logger_sink.prepare_dir = function() error("must not prepare") end
				state.config_paths.normalize_logs_dir = function() return normalized end
				helpers.assert_eq(send(bridge, state, SAVE).saved, true)
				helpers.assert_eq(calls.saved, { { config = "/new", logs = "/typed" } })
			end)
		end
	end)
end

local function register_refused_logs_cases()
	helpers.it("saves nothing when the logs folder is refused", function()
		local function refusal(reason)
			return "error: Logs folder '/typed' was refused (" .. reason .. "); nothing was saved and the editor "
				.. "remains open."
		end
		local cases = {
			{ "bad path", function(state)
				state.config_paths.normalize_logs_dir = function() return nil, "bad path" end
				state.logger_sink.prepare_dir = function() error("a refused folder is never prepared") end
			end },
			{ "the logs folder cannot be prepared", function(state) state.logger_sink = {} end },
			{ "read only", function(state)
				state.logger_sink.prepare_dir = function() return false, "read only" end
			end },
			{ "odd", function(state)
				state.logger_sink.prepare_dir = function() return "yes", "odd" end
			end },
		}
		for _, case in ipairs(cases) do
			with_bridge(function(bridge, env)
				local state, calls = fixture()
				case[2](state)
				helpers.assert_eq(send(bridge, state, SAVE), { saved = false }, case[1])
				helpers.assert_eq(#calls.saved, 0, case[1])
				helpers.assert_eq(#calls.prepared, 0, case[1])
				helpers.assert_eq(calls.reloads, 0, case[1])
				helpers.assert_eq(env.logs, { refusal(case[1]) })
			end)
		end
		with_bridge(function(bridge, env)
			local state, calls = fixture()
			state.logger_sink = nil
			helpers.assert_eq(send(bridge, state, SAVE), { saved = false })
			helpers.assert_eq(#calls.saved, 0)
			helpers.assert_eq(env.logs, { refusal("the logs folder cannot be prepared") })
		end, { ["core.logger.engine.sink"] = true })
	end)

	helpers.it("saves nothing without the logs writer", function()
		local breaks = {
			function(state) state.config_paths.normalize_logs_dir = nil end,
			function(state) state.config_paths.set_paths = nil end,
			function(state) state.config_paths = nil end,
		}
		for _, change in ipairs(breaks) do
			with_bridge(function(bridge, env)
				local state, calls = fixture()
				change(state)
				helpers.assert_eq(send(bridge, state, SAVE), { saved = false })
				helpers.assert_eq(env.logs,
					{ "error: The logs folder cannot be saved without its writer; editor remains open." })
				helpers.assert_eq(calls.reloads, 0)
			end, { ["settings.engine.paths"] = true })
		end
	end)
end

local function register_unsaved_cases()
	helpers.it("stays open when the folders were not persisted", function()
		local writers = { false, function() return false end, function() return "yes" end }
		for _, writer in ipairs(writers) do
			with_bridge(function(bridge, env)
				local state, calls = fixture()
				state.config_paths.set_paths = writer or nil
				helpers.assert_eq(send(bridge, state, { action = "save", configDir = "/new" }), { saved = false })
				helpers.assert_eq(env.logs,
					{ "error: Configuration directory was not persisted; editor remains open." })
				helpers.assert_eq(calls.reloads + #calls.hidden, 0)
			end)
		end
		with_bridge(function(bridge)
			local state = fixture()
			state.config_paths = nil
			helpers.assert_eq(send(bridge, state, { action = "save" }), { saved = false })
		end, { ["settings.engine.paths"] = true })
	end)

	helpers.it("stores nothing once the page is gone", function()
		with_bridge(function(bridge)
			local state, calls, page, context = owned()
			state.config_paths.normalize_logs_dir = function() page.epoch = 2; return "" end
			helpers.assert_eq(send(bridge, state, SAVE, context), { saved = false })
			helpers.assert_eq(#calls.saved, 0)
		end)
	end)

	helpers.it("stays open when the logger cannot move", function()
		local function failure(reason)
			return "error: Logs folder saved, but the logger could not move there (" .. reason
				.. "); editor remains open."
		end
		local cases = {
			{ "busy", function() return false, "busy" end },
			{ "nil", function() return "yes" end },
			{ "the logger sink cannot be moved", false },
		}
		for _, case in ipairs(cases) do
			with_bridge(function(bridge, env)
				local state, calls = fixture()
				state.logger_sink.repoint = case[2] or nil
				helpers.assert_eq(send(bridge, state, SAVE), { saved = false }, case[1])
				helpers.assert_eq(env.logs, { failure(case[1]) })
				helpers.assert_eq(calls.reloads, 0)
			end)
		end
		with_bridge(function(bridge, env)
			local state = fixture()
			state.logger_sink = nil
			state.config_paths.normalize_logs_dir = function() return "" end
			helpers.assert_eq(send(bridge, state, SAVE), { saved = false })
			helpers.assert_eq(env.logs, { failure("the logger sink cannot be moved") })
		end, { ["core.logger.engine.sink"] = true })
	end)
end

local function register_reload_cases()
	helpers.it("checks the folder's volume when no restart will", function()
		local reloads = {
			{ function() return false end, "error: Configuration reload was refused after save." },
			{ function() return "yes" end, "error: Configuration reload was refused after save." },
			{ function() error("boom") end, "error: Configuration reload was refused after save." },
			{ false, "warn: Configuration directory saved; daemon reload is unavailable." },
		}
		for _, case in ipairs(reloads) do
			with_bridge(function(bridge, env)
				local state, calls = fixture()
				state.on_reload = case[1] or nil
				local result = send(bridge, state, { action = "save", configDir = "/new" })
				helpers.assert_eq(result, { saved = true, hidden = false, reloaded = false })
				helpers.assert_eq(env.logs, { case[2] })
				helpers.assert_eq(#calls.hidden, 0)
				helpers.assert_eq(calls.checks[1].dir, "/config")
				helpers.assert_true(calls.checks[1].notifier == state.notifier)
			end)
		end
	end)

	helpers.it("resolves the volume check and notifier from their modules", function()
		local notifier, checks = {}, {}
		with_bridge(function(bridge)
			local state = fixture()
			state.on_reload, state.folder_volume, state.notifier = nil, nil, nil
			send(bridge, state, { action = "save", configDir = "/new" })
			helpers.assert_eq(#checks, 1)
			helpers.assert_true(checks[1] == notifier)
		end, {
			["settings.engine.folder_volume"] = { check = function(_, options) checks[#checks + 1] = options.notifier end },
			["platform.focus.application_notifier"] = notifier,
		})
		with_bridge(function(bridge)
			local state = fixture()
			state.on_reload, state.folder_volume = nil, nil
			helpers.assert_eq(send(bridge, state, { action = "save", configDir = "/new" }).saved, true)
		end, { ["settings.engine.folder_volume"] = true })
	end)

	helpers.it("keeps the window when the page is lost during the reload", function()
		with_bridge(function(bridge, env)
			local state, calls, page, context = owned()
			state.on_reload = function() page.epoch = 2; return true end
			helpers.assert_eq(send(bridge, state, { action = "save", configDir = "/new" }, context),
				{ saved = true, hidden = false, reloaded = true })
			helpers.assert_eq(#calls.hidden, 0)
			helpers.assert_eq(env.logs, {})
		end)
	end)
end

local function register_concurrent_save_cases()
	helpers.it("refuses a second save and a cancel while one is running", function()
		with_bridge(function(bridge)
			local state, calls, _, context = owned()
			local other = fixture()
			local nested = {}
			state.on_reload = function()
				nested.save = send(bridge, state, { action = "save", configDir = "/again" }, context)
				nested.cancel = send(bridge, state, { action = "cancel" }, context)
				nested.other_manager = send(bridge, other, { action = "cancel" })
				return true
			end
			helpers.assert_eq(send(bridge, state, { action = "save", configDir = "/new" }, context).saved, true)
			helpers.assert_eq(nested.save, { saved = false, busy = true })
			helpers.assert_eq(nested.cancel, { cancelled = false, hidden = false, busy = true })
			helpers.assert_eq(nested.other_manager, { cancelled = true, hidden = true })
			helpers.assert_eq(#calls.saved, 1)
			helpers.assert_eq(send(bridge, state, { action = "cancel" }, context).cancelled, true)
		end)
		with_bridge(function(bridge)
			local state = owned()
			local nested
			state.on_reload = function()
				-- The same manager, but a message that is not from the saving page.
				nested = send(bridge, state, { action = "cancel" })
				return true
			end
			send(bridge, state, { action = "save", configDir = "/new" }, { app_name = "paths_editor", epoch = 1 })
			helpers.assert_eq(nested.cancelled, true)
		end)
	end)

	helpers.it("releases the save after a failure and passes the error on", function()
		with_bridge(function(bridge)
			local state = fixture()
			local failure = { reason = "disk" }
			state.config_paths.set_paths = function() error(failure) end
			local ok, err = pcall(send, bridge, state, { action = "save", configDir = "/new" })
			helpers.assert_eq(ok, false)
			helpers.assert_true(err == failure)
			state.config_paths.set_paths = function() error("plain text", 0) end
			ok, err = pcall(send, bridge, state, { action = "save", configDir = "/new" })
			helpers.assert_eq({ ok, err }, { false, "plain text" })
			state.config_paths.set_paths = function() return true end
			helpers.assert_eq(send(bridge, state, { action = "save", configDir = "/new" }).saved, true)
		end)
	end)
end

helpers.describe("paths bridge: saving (paths-bridge-mutation)", function()
	register_persisted_save_cases()
	register_refused_logs_cases()
	register_unsaved_cases()
	register_reload_cases()
	register_concurrent_save_cases()
end)

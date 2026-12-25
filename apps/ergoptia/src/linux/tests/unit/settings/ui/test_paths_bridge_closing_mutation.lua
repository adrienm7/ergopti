--- tests/unit/settings/ui/test_paths_bridge_closing_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Bridge Closing And Module Authorities
--- DESCRIPTION:
--- Pins when the window closes and which driver modules stand in for absent authorities.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("tests.unit.settings.ui.paths_bridge_fixture")
local with_bridge = Bridge.with_bridge
local fixture = Bridge.fixture
local strings = Bridge.strings
local send = Bridge.send
local owned = Bridge.owned

helpers.describe("paths bridge: closing (paths-bridge-mutation)", function()
	helpers.it("closes through the owning page when it can", function()
		for _, case in ipairs({ { true, true }, { false, false }, { "yes", false } }) do
			with_bridge(function(bridge)
				local state, calls = fixture()
				local result = send(bridge, state, { action = "cancel" },
					{ close_owned_window = function() return case[1] end })
				helpers.assert_eq(result, { cancelled = true, hidden = case[2] })
				helpers.assert_eq(#calls.hidden, 0)
			end)
		end
	end)

	helpers.it("hides through the manager otherwise", function()
		local cases = {
			{ { hide = function() end }, true },
			{ { hide = function() return true end }, true },
			{ { hide = function() return false end }, false },
			{ { hide = function() error("gone") end }, false },
			{ { hide = "no" }, false },
			{ {}, false },
		}
		for index, case in ipairs(cases) do
			with_bridge(function(bridge)
				local state = fixture()
				state.webview_manager = case[1]
				helpers.assert_eq(send(bridge, state, { action = "cancel" }),
					{ cancelled = true, hidden = case[2] }, "case " .. index)
			end)
		end
		with_bridge(function(bridge)
			helpers.assert_eq(send(bridge, {}, { action = "cancel" }), { cancelled = true, hidden = false })
		end, { ["core.ui.ui.webview_manager"] = true })
	end)
end)

local function register_module_authority_cases()
	helpers.it("browses, saves and closes through the driver's modules", function()
		local state, calls, _, context = owned()
		local shell = {}
		local repoints = 0
		with_bridge(function(bridge, env)
			local bare = {}
			helpers.assert_eq(send(bridge, bare, { action = "browse" }, context),
				{ picked = true, path = "/picked", pushed = true })
			helpers.assert_true(env.picks[1].shell == shell)
			helpers.assert_true(env.picks[1].config_paths == state.config_paths)
			helpers.assert_true(env.picks[1].i18n == state.i18n)
			helpers.assert_eq(env.picks[1].current, "/config")
			helpers.assert_eq(send(bridge, bare, { action = "save", configDir = "/new", logsDir = "/typed" }, context),
				{ saved = true, hidden = false, reloaded = false })
			helpers.assert_eq(calls.saved, { { config = "/new", logs = "/typed" } })
			helpers.assert_eq(calls.prepared, { "/typed/n" })
			helpers.assert_eq(repoints, 1)
			helpers.assert_eq(send(bridge, bare, { action = "ready" }, context).data.strings, strings("T:"))
			send(bridge, bare, { action = "cancel" }, context)
			helpers.assert_eq(calls.hidden, { "paths_editor" })
		end, {
			["core.ui.ui.webview_manager"] = state.webview_manager,
			["settings.engine.paths"] = state.config_paths,
			["core.i18n.engine.i18n"] = state.i18n,
			["core.process.adapters.shell_runner"] = shell,
			["core.logger.engine.sink"] = {
				prepare_dir = state.logger_sink.prepare_dir,
				repoint = function() repoints = repoints + 1; return true end,
			},
			["settings.engine.folder_volume"] = { check = function() end },
			["platform.focus.application_notifier"] = {},
		})
	end)

	helpers.it("does nothing to a page without any webview manager", function()
		with_bridge(function(bridge)
			local state, calls = fixture()
			state.webview_manager = nil
			helpers.assert_eq(send(bridge, state, { action = "ready" }).pushed, false)
			helpers.assert_eq(send(bridge, state, { action = "browse" }),
				{ picked = true, path = "/picked", pushed = false })
			helpers.assert_eq(#calls.scripts, 0)
		end, { ["core.ui.ui.webview_manager"] = true })
	end)
end

local function register_replaced_authority_cases()
	helpers.it("asks a replaced manager or epoch source nothing further", function()
		local changes = {
			function(state)
				local copy = {}
				for key, value in pairs(state.webview_manager) do copy[key] = value end
				state.webview_manager = copy
			end,
			function(state) state.webview_manager.current_epoch = function() return 1 end end,
		}
		for _, change in ipairs(changes) do
			with_bridge(function(bridge)
				local state, calls, page, context = owned()
				state.config_paths.get_logs_dir = function()
					change(state)
					return "/logs"
				end
				helpers.assert_eq(send(bridge, state, { action = "ready" }, context), { pushed = false })
				helpers.assert_eq(#calls.scripts, 0)
				helpers.assert_eq(#page.asked, 1)
			end)
		end
	end)

	helpers.it("does not reread an epoch source replaced during the native probe", function()
		with_bridge(function(bridge, env)
			local state, _, page, context = owned()
			state.webview_manager.page_current = function()
				state.webview_manager.current_epoch = function() return 1 end
				return true
			end
			helpers.assert_eq(send(bridge, state, { action = "browse" }, context), nil)
			helpers.assert_eq(#page.asked, 1)
			helpers.assert_eq(#env.picks, 0)
		end)
	end)

	helpers.it("refuses a manager replaced while a cancel is being checked", function()
		with_bridge(function(bridge)
			local state, calls, _, context = owned()
			local original = state.webview_manager
			original.current_epoch = function()
				state.webview_manager = { current_epoch = original.current_epoch }
				return 1
			end
			helpers.assert_eq(send(bridge, state, { action = "cancel" }, context), nil)
			helpers.assert_eq(#calls.hidden, 0)
		end)
	end)
end

helpers.describe("paths bridge: module authorities (paths-bridge-mutation)", function()
	register_module_authority_cases()
	register_replaced_authority_cases()
end)

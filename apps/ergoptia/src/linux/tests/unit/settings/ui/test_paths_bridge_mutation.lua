--- tests/unit/settings/ui/test_paths_bridge_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Bridge Initial Page
--- DESCRIPTION:
--- Pins what the paths editor page receives and which messages are ignored.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Bridge = require("tests.unit.settings.ui.paths_bridge_fixture")
local with_bridge = Bridge.with_bridge
local fixture = Bridge.fixture
local logged = Bridge.logged
local strings = Bridge.strings
local send = Bridge.send

local function register_payload_cases()
	helpers.it("pushes the exact folders, version and strings", function()
		with_bridge(function(bridge)
			local state, calls = fixture()
			helpers.assert_eq(bridge.bridge_name, "hsPaths")
			local result = send(bridge, state, { action = "ready" })
			local data = {
				configDir = "/config", defaultConfigDir = "/config-default", logsDir = "/logs",
				defaultLogsDir = "/logs-default", version = "9.9", strings = strings("T:"),
			}
			helpers.assert_eq(result, { pushed = true, data = data })
			helpers.assert_eq(#calls.scripts, 1)
			helpers.assert_eq(calls.scripts[1][1], "paths_editor")
			local encoded = calls.scripts[1][2]:match("^if%(window%.initData%) window%.initData%((.*)%)$")
			helpers.assert_eq(Json.decode(encoded), data)
		end)
	end)

	helpers.it("uses the shipped version and the raw keys without a translator", function()
		for _, i18n in ipairs({ {}, { get = "x" }, { get = function() return nil end } }) do
			with_bridge(function(bridge)
				local state = fixture()
				state._version, state.i18n = nil, i18n
				local data = bridge._build_initial_payload(state)
				helpers.assert_eq(data.version, require("updater.engine.version").VERSION)
				helpers.assert_eq(data.strings, strings(""))
			end)
		end
	end)

	helpers.it("pushes nothing from an incomplete path authority", function()
		for _, missing in ipairs({ "get_config_dir", "default_config_dir", "get_logs_dir", "default_logs_dir" }) do
			with_bridge(function(bridge)
				local state, calls = fixture()
				state.config_paths[missing] = "no"
				helpers.assert_eq(send(bridge, state, { action = "ready" }), { pushed = false }, missing)
				helpers.assert_eq(#calls.scripts, 0, missing)
			end)
		end
	end)

	helpers.it("resolves absent authorities from their modules", function()
		local state, calls = fixture()
		local paths, manager, i18n = state.config_paths, state.webview_manager, state.i18n
		with_bridge(function(bridge)
			local bare = { _version = "1", config_paths = "not a table" }
			helpers.assert_eq(send(bridge, bare, { action = "ready" }).pushed, true)
			helpers.assert_eq(#calls.scripts, 1)
		end, { ["settings.engine.paths"] = paths, ["core.ui.ui.webview_manager"] = manager,
			["core.i18n.engine.i18n"] = i18n })
		with_bridge(function(bridge)
			helpers.assert_eq(send(bridge, {}, { action = "ready" }), { pushed = false })
		end, { ["settings.engine.paths"] = true, ["core.ui.ui.webview_manager"] = manager })
	end)

	helpers.it("reports a page that did not accept the script", function()
		local refusals = {
			{ eval_js = "no" }, {},
			{ eval_js = function() return false end },
			{ eval_js = function() return "yes" end },
			{ eval_js = function() error("page gone") end },
		}
		for index, manager in ipairs(refusals) do
			with_bridge(function(bridge)
				local state = fixture()
				state.webview_manager = manager
				helpers.assert_eq(send(bridge, state, { action = "ready" }).pushed, false, "case " .. index)
			end)
		end
	end)
end

local function register_refused_payload_cases()
	helpers.it("logs a payload that cannot be encoded", function()
		local encoders = { function() error("cycle") end, function() return nil end }
		for _, encode in ipairs(encoders) do
			with_bridge(function(bridge, env)
				local state, calls = fixture()
				helpers.assert_eq(send(bridge, state, { action = "ready" }).pushed, false)
				helpers.assert_eq(#calls.scripts, 0)
				helpers.assert_true(logged(env, "error: Could not encode the initData paths-editor payload."))
			end, { ["core.text.engine.json"] = { encode = encode } })
		end
	end)

	helpers.it("ignores anything that is not a known action", function()
		with_bridge(function(bridge, env)
			local state, calls = fixture()
			helpers.assert_eq(send(bridge, state, "ready"), nil)
			helpers.assert_eq(send(bridge, state, nil), nil)
			helpers.assert_eq(env.logs, {})
			helpers.assert_eq(send(bridge, state, { action = "other" }), nil)
			helpers.assert_eq(env.logs, { "debug: Unknown action: other" })
			helpers.assert_eq(#calls.scripts + #calls.saved, 0)
		end)
		with_bridge(function(bridge)
			helpers.assert_eq(send(bridge, "state", { action = "other" }), nil)
			helpers.assert_eq(send(bridge, nil, { action = "other" }), nil)
		end, { ["core.ui.ui.webview_manager"] = true })
	end)
end

helpers.describe("paths bridge: initial page (paths-bridge-mutation)", function()
	register_payload_cases()
	register_refused_payload_cases()
end)

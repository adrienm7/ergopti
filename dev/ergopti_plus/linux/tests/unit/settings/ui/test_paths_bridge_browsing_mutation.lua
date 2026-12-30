--- tests/unit/settings/ui/test_paths_bridge_browsing_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Bridge Browsing
--- DESCRIPTION:
--- Pins what a browse does, in order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Bridge = require("tests.unit.settings.ui.paths_bridge_fixture")
local with_bridge = Bridge.with_bridge
local fixture = Bridge.fixture
local logged = Bridge.logged
local send = Bridge.send
local owned = Bridge.owned

local function register_seed_cases()
	helpers.it("seeds each field from its own folder and answers that field", function()
		local cases = {
			{ target = "logs", current = "/logs", field = "logs" },
			{ target = "config", current = "/config", field = "config" },
			{ target = "anything", current = "/config", field = "config" },
		}
		for _, case in ipairs(cases) do
			with_bridge(function(bridge, env)
				local state, calls = fixture()
				local result = send(bridge, state, { action = "browse", target = case.target })
				helpers.assert_eq(result, { picked = true, path = "/picked", pushed = true })
				local pick = env.picks[1]
				helpers.assert_true(pick.shell == state.shell and pick.config_paths == state.config_paths
					and pick.i18n == state.i18n)
				helpers.assert_eq(pick.current, case.current)
				local script = calls.scripts[1][2]
				helpers.assert_eq(calls.scripts[1][1], "paths_editor")
				helpers.assert_eq(script, "if(window.applyBrowseResult) window.applyBrowseResult("
					.. Json.encode("/picked") .. "," .. Json.encode(case.field) .. ")")
			end)
		end
	end)

	helpers.it("keeps the folder the page shows", function()
		with_bridge(function(bridge, env)
			local state = fixture()
			send(bridge, state, { action = "browse", current = "/typed" })
			helpers.assert_eq(env.picks[1].current, "/typed")
		end)
	end)

	helpers.it("browses without a seed when no folder can be read", function()
		with_bridge(function(bridge, env)
			local state = fixture()
			state.config_paths.get_config_dir = "no"
			helpers.assert_eq(send(bridge, state, { action = "browse" }).picked, true)
			helpers.assert_eq(env.picks[1].current, nil)
		end)
		with_bridge(function(bridge, env)
			local state = fixture()
			state.config_paths = nil
			helpers.assert_eq(send(bridge, state, { action = "browse" }).picked, true)
			helpers.assert_eq(env.picks[1].current, nil)
		end, { ["settings.engine.paths"] = true })
	end)

	helpers.it("pushes nothing for a cancelled pick", function()
		with_bridge(function(bridge, env)
			local state, calls = fixture()
			env.on_pick = function() return nil, "cancelled" end
			helpers.assert_eq(send(bridge, state, { action = "browse" }), { picked = false })
			helpers.assert_eq(#calls.scripts, 0)
			helpers.assert_eq(env.logs, { "debug: Folder picker returned no directory: cancelled." })
		end)
	end)
end

local function register_refused_push_cases()
	helpers.it("drops a pick whose page was closed meanwhile", function()
		with_bridge(function(bridge, env)
			local state, calls, page, context = owned()
			env.on_pick = function() page.epoch = 2; return "/late" end
			helpers.assert_eq(send(bridge, state, { action = "browse" }, context), { picked = false })
			helpers.assert_eq(#calls.scripts, 0)
		end)
	end)

	helpers.it("reports a picked folder the page did not take", function()
		local managers = { {}, { eval_js = function() return false end },
			{ eval_js = function() return "yes" end }, { eval_js = function() error("gone") end } }
		for _, manager in ipairs(managers) do
			with_bridge(function(bridge)
				local state = fixture()
				state.webview_manager = manager
				helpers.assert_eq(send(bridge, state, { action = "browse" }),
					{ picked = true, path = "/picked", pushed = false })
			end)
		end
	end)

	helpers.it("refuses to push a folder that cannot be encoded", function()
		for _, refused in ipairs({ "/picked", "config" }) do
			with_bridge(function(bridge, env)
				local state, calls = fixture()
				helpers.assert_eq(send(bridge, state, { action = "browse" }).pushed, false, refused)
				helpers.assert_eq(#calls.scripts, 0)
				helpers.assert_true(logged(env, "error: Could not encode the picked folder for the paths editor."))
			end, { ["core.text.engine.json"] = { encode = function(value)
				if value == refused then error("bad bytes") end
				return Json.encode(value)
			end } })
		end
	end)
end

helpers.describe("paths bridge: browsing (paths-bridge-mutation)", function()
	register_seed_cases()
	register_refused_push_cases()
end)

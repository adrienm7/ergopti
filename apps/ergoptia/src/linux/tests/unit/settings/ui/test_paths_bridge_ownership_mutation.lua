--- tests/unit/settings/ui/test_paths_bridge_ownership_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Bridge Page Ownership
--- DESCRIPTION:
--- Pins which page may act, also when the ownership changes under a check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("tests.unit.settings.ui.paths_bridge_fixture")
local with_bridge = Bridge.with_bridge
local send = Bridge.send
local owned = Bridge.owned

local function register_current_page_cases()
	helpers.it("lets the current page browse", function()
		with_bridge(function(bridge)
			local state, calls, page, context = owned()
			helpers.assert_eq(send(bridge, state, { action = "browse" }, context).picked, true)
			helpers.assert_eq(calls.probe, { "paths_editor", 1 })
			helpers.assert_eq(page.asked[1], "paths_editor")
		end)
	end)

	helpers.it("refuses another application, a missing epoch source or a stale epoch", function()
		local cases = {
			function(_, _, context) context.app_name = "other" end,
			function(state) state.webview_manager.current_epoch = nil end,
			function(_, page) page.epoch = 2 end,
			function(state) state.webview_manager.current_epoch = function() error("gone") end end,
		}
		for index, change in ipairs(cases) do
			for _, action in ipairs({ "ready", "cancel", "browse" }) do
				with_bridge(function(bridge, env)
					local state, calls, page, context = owned()
					change(state, page, context)
					helpers.assert_eq(send(bridge, state, { action = action }, context), nil,
						"case " .. index .. " " .. action)
					helpers.assert_eq(#env.picks + #calls.scripts + #calls.hidden, 0)
				end)
			end
		end
	end)

	helpers.it("needs the native page probe to browse or save, not to fill or cancel", function()
		local probes = { false, function() return false end, function() return "live" end,
			function() error("native gone") end }
		for index, probe in ipairs(probes) do
			with_bridge(function(bridge, env)
				local state, calls, _, context = owned()
				state.webview_manager.page_current = probe or nil
				helpers.assert_eq(send(bridge, state, { action = "browse" }, context), nil, "probe " .. index)
				helpers.assert_eq(send(bridge, state, { action = "save", configDir = "/c" }, context), nil)
				helpers.assert_eq(#env.picks + #calls.saved, 0)
				helpers.assert_eq(send(bridge, state, { action = "ready" }, context).pushed, true)
				helpers.assert_eq(send(bridge, state, { action = "cancel" }, context).cancelled, true)
			end)
		end
	end)
end

local function register_changing_ownership_cases()
	helpers.it("refuses an ownership that changes while it is being checked", function()
		--- Installs `change` to run during one of the three native reads.
		local function during(state, stage, change)
			local reads = 0
			local epoch_fn = function()
				reads = reads + 1
				if (stage == "first" and reads == 1) or (stage == "reread" and reads == 2) then change(state) end
				return 1
			end
			state.webview_manager.current_epoch = epoch_fn
			if stage == "probe" then
				state.webview_manager.page_current = function() change(state); return true end
			end
		end
		local changes = {
			manager = function(state)
				local copy = {}
				for key, value in pairs(state.webview_manager) do copy[key] = value end
				state.webview_manager = copy
			end,
			epoch_source = function(state) state.webview_manager.current_epoch = function() return 1 end end,
			probe = function(state) state.webview_manager.page_current = function() return true end end,
		}
		for _, stage in ipairs({ "first", "probe", "reread" }) do
			for name, change in pairs(changes) do
				with_bridge(function(bridge, env)
					local state, _, _, context = owned()
					during(state, stage, change)
					helpers.assert_eq(send(bridge, state, { action = "browse" }, context), nil, stage .. " " .. name)
					helpers.assert_eq(#env.picks, 0, stage .. " " .. name)
				end)
			end
		end
		local rereads = { function() return 2 end, function() error("gone") end }
		for _, reread in ipairs(rereads) do
			with_bridge(function(bridge, env)
				local state, _, _, context = owned()
				local reads = 0
				state.webview_manager.current_epoch = function()
					reads = reads + 1
					if reads == 2 then return reread() end
					return 1
				end
				helpers.assert_eq(send(bridge, state, { action = "browse" }, context), nil)
				helpers.assert_eq(#env.picks, 0)
			end)
		end
	end)

	helpers.it("pushes nothing when the page is lost while the payload is built", function()
		with_bridge(function(bridge)
			local state, calls, page, context = owned()
			state.config_paths.get_logs_dir = function() page.epoch = 2; return "/logs" end
			helpers.assert_eq(send(bridge, state, { action = "ready" }, context), { pushed = false })
			helpers.assert_eq(#calls.scripts, 0)
		end)
	end)
end

helpers.describe("paths bridge: page ownership (paths-bridge-mutation)", function()
	register_current_page_cases()
	register_changing_ownership_cases()
end)

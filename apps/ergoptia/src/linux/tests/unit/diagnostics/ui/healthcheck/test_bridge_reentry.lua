--- tests/unit/diagnostics/ui/healthcheck/test_bridge_reentry.lua

--- ==============================================================================
--- MODULE: Diagnostics Window Bridge Reentry (Linux)
--- DESCRIPTION:
--- Cancelling a pending action or probe can hand the page's next message to the
--- bridge before the first one is done: the newer message wins and the older one
--- answers nothing. A slow first snapshot also names what made it slow.
--- ==============================================================================

local helpers = require("tests.helpers")

local BRIDGE = "diagnostics.ui.healthcheck.bridge"
local STUBBED = { BRIDGE, "diagnostics.ui.healthcheck.report", "diagnostics.ui.healthcheck.probes",
	"core.ui.ui.webview_manager" }

--- Runs body(bridge, world) over the real bridge whose pending action and probes
--- call world.on_action_cancel and world.on_probe_cancel once when cancelled.
local function reentrant(body)
	local loaded = {}
	for _, name in ipairs(STUBBED) do loaded[name] = package.loaded[name] end
	local ok, err = pcall(function()
		local world = { epoch = 7, starts = 0, closed = 0, performed = {} }
		local function fire(name)
			local hook = world[name]
			world[name] = nil
			if hook then hook() end
		end
		package.loaded[STUBBED[2]] = {
			redaction_context = function() return { home = "/home/jdoe" } end,
			perform = function(action)
				world.performed[#world.performed + 1] = action.action
				return { cancel = function() fire("on_action_cancel") end }
			end,
		}
		package.loaded[STUBBED[3]] = { start = function()
			world.starts = world.starts + 1
			local run = { cancelled = false }
			world.newest = run
			return { cancel = function()
				run.cancelled = true
				fire("on_probe_cancel")
			end }
		end }
		package.loaded[STUBBED[4]] = {
			current_epoch = function() return world.epoch end,
			eval_js = function() return true end,
			get_daemon_state = function() return {} end,
		}
		package.loaded[BRIDGE] = nil
		local bridge = require(BRIDGE)
		function world.send(payload)
			return bridge.on_message(payload, {}, { epoch = world.epoch, close_owned_window = function()
				world.closed = world.closed + 1
				return true
			end })
		end
		body(bridge, world)
	end)
	for _, name in ipairs(STUBBED) do package.loaded[name] = loaded[name] end
	if not ok then error(err, 0) end
end

local MESSAGES = {
	cancel = { action = "cancel" },
	refresh = { action = "refresh" },
	close = { action = "close" },
	copy = { action = "copy", text = "shared" },
}

helpers.describe("diagnostics bridge (linux): a newer message during a cancel", function()
	for name, message in pairs(MESSAGES) do
		for _, hook in ipairs({ "on_action_cancel", "on_probe_cancel" }) do
			-- A page action cancels the pending action only, never the probes
			if not (name == "copy" and hook == "on_probe_cancel") then
				helpers.it("answers nothing for " .. name .. " overtaken in " .. hook, function()
					reentrant(function(_, world)
						world.send("ready")
						world.send(MESSAGES.copy)
						world[hook] = function() world.send(MESSAGES.cancel) end
						local performed, starts = #world.performed, world.starts
						helpers.assert_nil(world.send(message))
						helpers.assert_eq(world.starts, starts, "no probe restarts")
						helpers.assert_eq(world.closed, 0, "no window closes")
						helpers.assert_eq(#world.performed, performed, "no action starts")
					end)
				end)
			end
		end
	end

	for _, hook in ipairs({ "on_action_cancel", "on_probe_cancel" }) do
		helpers.it("builds no second page when one asks to cancel in " .. hook, function()
			reentrant(function(_, world)
				world.send("ready")
				world.send(MESSAGES.copy)
				world[hook] = function() world.send(MESSAGES.cancel) end
				local starts = world.starts
				helpers.assert_nil(world.send("ready"))
				helpers.assert_eq(world.starts, starts)
			end)
		end)
	end
end)

helpers.describe("diagnostics bridge (linux): probes a newer message started", function()
	for _, name in ipairs({ "cancel", "refresh", "close", "ready" }) do
		helpers.it("are left running by an overtaken " .. name, function()
			reentrant(function(_, world)
				world.send("ready")
				world.send(MESSAGES.copy)
				world.on_action_cancel = function() world.send(MESSAGES.refresh) end
				helpers.assert_nil(world.send(MESSAGES[name] or name))
				helpers.assert_eq(world.newest.cancelled, false)
				helpers.assert_eq(world.starts, 2)
			end)
		end)
	end
end)

helpers.describe("diagnostics bridge (linux): a slow first snapshot", function()
	helpers.it("names each section it timed", function()
		reentrant(function(bridge, world)
			local schema = bridge.config().schema
			local budget, named = schema.phase_a_budget_ms, schema.phase_a_slowest_named
			schema.phase_a_budget_ms, schema.phase_a_slowest_named = -1, 100
			local logger, told = require("core.logger.engine.shim"), {}
			local info = logger.info
			logger.info = function(_, message, ...) told[#told + 1] = string.format(message, ...) end
			local ok, err = pcall(world.send, "ready")
			logger.info = info
			schema.phase_a_budget_ms, schema.phase_a_slowest_named = budget, named
			if not ok then error(err, 0) end
			helpers.assert_contains(table.concat(told, "\n"), "system facts")
		end)
	end)
end)

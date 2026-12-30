--- tests/support/metrics/dashboard_world.lua

--- ==============================================================================
--- MODULE: Statistics Dashboard World
--- DESCRIPTION:
--- A dashboard page, the daemon's statistics and their write state, all in
--- memory: a test sends the page's messages and reads what the page receives.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Base64 = require("core.lifecycle.engine.compat.base64")
local World = require("tests.support.metrics.module_world")

local FRESH = { "metrics.ui.flush_bridge", "metrics.ui.metrics_apps.bridge", "metrics.ui.metrics_typing.bridge" }

--- What one script run in the page carries: a reply or a page function call.
local function received(script)
	local bridge, body = script:match("__hostBridgeResponse%('([%w_]+)',true,'([^']*)'%)")
	if bridge then return { bridge = bridge, reply = Json.decode(Base64.decode(body)), script = script } end
	local name, args = script:match("window%.([%w_]+)%.apply%(null,(.*)%)$")
	return { call = name, args = args and Json.decode(args), script = script }
end

--- Statistics with no write under way; `over` replaces or removes methods.
local function statistics(world, over)
	local keystats = {
		get_flush_status = function()
			local writing = world.writing
			return { phase = writing and "writing" or "idle", pending = writing, has_debt = writing,
				read_safe = not writing, committed = not writing, stopping = world.stopping, generation = world.generation }
		end,
		is_flush_pending = function() return world.writing end,
		has_flush_debt = function() return world.writing end,
		when_flush_settled = function(callback)
			world.waiting[#world.waiting + 1] = callback
			return true
		end,
		get_dashboard_payload = function(options)
			world.reads[#world.reads + 1] = options.include_prefetch
			return { metrics_manifest = { reads = #world.reads }, driver_meta = { os = "linux" },
				_prefetch_data = options.include_prefetch and { historical = { n = #world.reads }, today = {} } or nil }
		end,
		get_today_payload = function() return { today = { n = 1 } } end,
	}
	for name, value in pairs(over or {}) do keystats[name] = value or nil end
	return keystats
end

--- Runs body over fresh bridges.
--- @param spec table { app = "metrics_typing"|"metrics_apps", keystats = overrides|false,
---   shipped = true to keep the typing bridge's own loop and layout channels }
--- @param body function body(world, bridge, lines)
function M.with(spec, body)
	World.with({}, FRESH, function(lines)
		local world = { generation = 1, epoch = 1, writing = false, stopping = false, reads = {}, waiting = {},
			scripts = {}, deferred = {} }
		local keystats = nil
		if spec.keystats ~= false then keystats = statistics(world, spec.keystats) end
		world.state = { keystats = keystats, webview_manager = {
			page_current = function(app, epoch) return app == spec.app and epoch == world.epoch end,
			eval_js = function(_, script) world.scripts[#world.scripts + 1] = script; return true end,
		} }
		local bridge = require("metrics.ui." .. spec.app .. ".bridge")
		if spec.app == "metrics_typing" and not spec.shipped then
			bridge._legend = function() return nil end
			bridge._defer = function(run, delay)
				world.deferred[#world.deferred + 1] = { run = run, delay = delay }
				return true
			end
		end
		--- Sends a page message as the native page of `epoch`.
		world.ask = function(message, epoch)
			return bridge.on_message(message, world.state, { app_name = spec.app, epoch = epoch or world.epoch })
		end
		--- Runs the oldest deferred turn of the daemon loop.
		world.turn = function() table.remove(world.deferred, 1).run() end
		--- Every script the page has run, decoded.
		world.page = function()
			local out = {}
			for index, script in ipairs(world.scripts) do out[index] = received(script) end
			return out
		end
		--- The write finishes and its subscribers run.
		world.settle = function()
			world.writing = false
			local callbacks = world.waiting
			world.waiting = {}
			for _, callback in ipairs(callbacks) do callback() end
		end
		body(world, bridge, lines)
	end)
end

return M

--- tests/support/metrics/engine/engine_ports_world.lua

--- The real engine over the provenance fixture, with the native ports a test
--- needs to steer replaced before the engine starts.
local M = {}
local helpers = require("tests.helpers")
local Provenance = require("tests.support.metrics.provenance_fixture")

local OWNERS = {
	"metrics.engine.init", "metrics.engine.journal.log_manager", "metrics.engine.context_tracker",
	"metrics.adapters.kc_bridge", "metrics.adapters.clipboard_telemetry", "metrics.engine.system.watchers",
	"core.process.adapters.lifecycle", "platform.input.keyboard_hook", "platform.input.synthetic_input",
	"diagnostics.adapters.event_provenance", "layouts.adapters.input_source_broker",
	"menu.engine.manifest_reader", "settings.engine.paths", "core.ui.engine.dialog_util",
	"core.logger.engine.logger", "keyboard.adapters.event_tap_gate", "metrics.engine.privacy.vault",
	"metrics.adapters.transfer_host", "metrics.engine.privacy.trigger_roi",
	"metrics.adapters.private_copies",
}

local function caffeinate_watcher(world)
	return { new = function()
		return { start = function(self) return self end,
			stop = function(self)
				if world.refuse_caffeinate_stop then return false end
				return self
			end }
	end }
end

local function install(world)
	local lifecycle = package.loaded["core.process.adapters.lifecycle"]
	lifecycle.onAppActivate = function(callback) world.activate = callback; return true end
	local hook = package.loaded["platform.input.keyboard_hook"]
	hook.start = function(options)
		if world.refuse_tap then return false end
		if options then world.dispatch = options.onEvent end
		return true
	end
	hook.isRunning = function() return not world.tap_down end
	require("keyboard.adapters.event_tap_gate").on_change = function(_, callback) world.gate = callback end
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(_, message, ...) world.lines[#world.lines + 1] = string.format(message, ...) end
	end
	logger.pcall = function(_, callback, ...) return pcall(callback, ...) end
	local tracker = package.loaded["metrics.engine.context_tracker"]
	local capture = tracker.capture_frontmost_app
	tracker.capture_frontmost_app = function()
		world.captures = world.captures + 1
		return capture()
	end
	world.tracker = tracker
	world.log = package.loaded["metrics.engine.journal.log_manager"]
	world.log.log_shortcut = function(key) world.shortcuts[#world.shortcuts + 1] = key end
	world.log.log_clipboard_event = function(kind) world.clipboard[#world.clipboard + 1] = kind end
	world.hs.caffeinate = { watcher = caffeinate_watcher(world) }
	local roi = require("metrics.engine.privacy.trigger_roi")
	roi.key = function(_, key) world.roi[#world.roi + 1] = "key " .. key end
	roi.tick = function(_, _, app) world.roi[#world.roi + 1] = "tick " .. app end
	roi.discard = function() world.roi[#world.roi + 1] = "discard" end
	roi.text = function() end
	roi.drain = function() return true end
end

--- Builds one untagged physical event; `unmodified` is what the key types with
--- its modifiers ignored.
function M.event(world, event_type, code, chars, flags, unmodified)
	local properties = world.hs.eventtap.event.properties
	return {
		getType = function() return event_type end,
		getKeyCode = function() return code end,
		getFlags = function() return flags or {} end,
		getCharacters = function(_, clean)
			if clean and unmodified then return unmodified end
			return chars
		end,
		getProperty = function(_, property)
			if property == properties.eventSourceUserData then return 0 end
			return world.hs.processInfo.processID
		end,
	}
end

--- Runs a scenario over one engine; `world.start()` starts it.
--- @param scenario function Receives the world.
function M.run(scenario)
	helpers.with_stub_scope(OWNERS, function()
		local fixture = Provenance.load_keystats()
		local world = { engine = fixture.keystats, state = fixture.state, hs = fixture.hs, now = 100000,
			lines = {}, shortcuts = {}, clipboard = {}, roi = {}, captures = 0, drain = fixture.drain, flushes = fixture.flushes }
		fixture.hs.timer.absoluteTime = function() return world.now * 1000000 end
		install(world)
		function world.start()
			fixture.start({ is_paused = function() return world.paused == true end })
			world.state.active_app_name = "Editor"
		end
		function world.key(code, chars, flags, unmodified)
			return world.dispatch(M.event(world, world.hs.eventtap.event.types.keyDown, code, chars, flags,
				unmodified))
		end
		function world.logged(fragment)
			return table.concat(world.lines, "\n"):find(fragment, 1, true) ~= nil
		end
		--- Fires every repeating timer the engine holds.
		function world.tick()
			for _, timer in ipairs(world.hs.timer.__timers) do
				if timer.delay > 0 and timer.running then timer:fire() end
			end
		end
		scenario(world)
	end)
end

return M

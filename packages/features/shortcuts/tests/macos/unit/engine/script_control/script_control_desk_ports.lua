--- tests/unit/shortcuts/engine/script_control/script_control_desk_ports.lua

--- ==============================================================================
--- MODULE: Script Control Desk Ports
--- DESCRIPTION:
--- The recording doubles the script control desk hands to the module: logger,
--- pausable surfaces, native remapper, synthetic input, timers and event tap.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- Records one call and applies the failure a scenario asked for this name.
--- A failure is "false", "nil" or "throw"; a hook runs before it.
--- @param desk table
--- @param name string
--- @return function operation
local function operation(desk, name)
	return function(...)
		desk.calls[#desk.calls + 1] = name
		desk.args[name] = table.pack(...)
		if desk.hooks[name] then desk.hooks[name](...) end
		local failure = desk.fail[name]
		if failure == "throw" then error(name .. " exploded", 0) end
		if failure == "false" then return false, name .. " refused" end
		if failure == "nil" then return nil end
		return true
	end
end

function M.recording_logger(desk)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			desk.logs[#desk.logs + 1] = { level = level, text = string.format(format, ...) }
		end
	end
	logger.callback = function(_, label, fn, ...)
		local results = table.pack(xpcall(fn, debug.traceback, ...))
		if not results[1] then
			desk.logs[#desk.logs + 1] = { level = "callback", text = label .. ": " .. tostring(results[2]) }
		end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

--- The default pausable surfaces. A scenario edits them before start().
function M.surfaces(desk)
	local function op(name) return operation(desk, name) end
	local function reader(name)
		return function()
			local failure = desk.fail[name]
			if failure == "throw" then error(name .. " exploded", 0) end
			if failure == "nil" then return nil end
			return desk.state[name]
		end
	end
	desk.state = {
		["shortcuts.is_bindings_started"] = true,
		["shortcuts.has_bindings_pause_debt"] = false,
		["gestures.is_enabled"] = true,
		["wpm_menubar.is_running"] = true,
		["wpm_widget.is_running"] = true,
	}
	desk.keymap = {
		pause_processing = op("keymap.pause"),
		resume_processing = op("keymap.resume"),
		reset_predictions = op("keymap.reset"),
		reset_predictions_for_pause = op("keymap.reset_for_pause"),
	}
	desk.shortcuts = {
		is_bindings_started = reader("shortcuts.is_bindings_started"),
		has_bindings_pause_debt = reader("shortcuts.has_bindings_pause_debt"),
		pause_bindings = op("shortcuts.pause_bindings"),
		resume_bindings = op("shortcuts.resume_bindings"),
		resume_bindings_after_pause = op("shortcuts.resume_after_pause"),
		release_bindings_pause_claim = op("shortcuts.release_claim"),
		pause_layer_wheel = op("shortcuts.pause_wheel"),
		resume_layer_wheel = op("shortcuts.resume_wheel"),
		stop = op("shortcuts.stop"),
		start = op("shortcuts.start"),
	}
	desk.gestures = {
		is_enabled = reader("gestures.is_enabled"),
		suspend = op("gestures.suspend"),
		resume = op("gestures.resume"),
		disable_all = op("gestures.disable_all"),
		enable_all = op("gestures.enable_all"),
	}
	desk.modules = {
		["ai.engine.api.mlx"] = {
			pause_warmup = op("mlx.pause"), stop_warmup = op("mlx.stop"), resume_warmup = op("mlx.resume"),
		},
		["ai.engine.local_servers.warmup_controller"] = {
			pause_warmup = op("warmup.pause"), stop = op("warmup.stop"),
			resume_warmup = op("warmup.resume"), schedule_warmup_with_retry = op("warmup.schedule"),
		},
		["ai.engine.api.ollama"] = {
			pause_warmup = op("ollama.pause"), stop_warmup = op("ollama.stop"), resume_warmup = op("ollama.resume"),
		},
		["ai.engine.api.remote"] = {
			pause_warmup = op("remote.pause"), stop_warmup = op("remote.stop"), resume_warmup = op("remote.resume"),
			pause_local_discovery = op("discovery.pause"), resume_local_discovery = op("discovery.resume"),
		},
		["metrics.ui.wpm.menubar"] = {
			is_running = reader("wpm_menubar.is_running"), stop = op("menubar.stop"),
			start = op("menubar.start"), resume_after_pause = op("menubar.resume"),
		},
		["metrics.ui.wpm.widget"] = {
			is_running = reader("wpm_widget.is_running"), stop = op("widget.stop"),
			start = op("widget.start"), resume_after_pause = op("widget.resume"),
		},
		["keyboard.engine.runtime.onboarding"] = { stop = op("onboarding.stop") },
		["keyboard.engine.runtime.watchers"] = { end_capsword_for_pause = op("capsword.end") },
		["metrics.engine"] = {
			close_app_interval_for_pause = op("keystats.close"),
			resync_context = op("keystats.resync"),
			log_shortcut = function(label, app) desk.shortcut_log[#desk.shortcut_log + 1] = { label, app } end,
		},
		["core.ui.ui.tooltip"] = { hide_forced = op("tooltip.hide") },
	}
end

--- The native remapper double: it keeps every callback for the scenario to fire.
function M.remapper(desk)
	local function request(name)
		return function(callback)
			desk.calls[#desk.calls + 1] = "remapper." .. name
			local mode = desk.fail["remapper." .. name]
			if mode == "throw" then error("remapper " .. name .. " exploded", 0) end
			desk.native[#desk.native + 1] = { name = name, done = callback }
			if desk.sync_callback then callback(desk.sync_callback.ok, desk.sync_callback.reason) end
			if mode == "false" then return false end
			return true
		end
	end
	return {
		get_enabled = function()
			if desk.fail["remapper.get_enabled"] == "throw" then error("enabled state exploded", 0) end
			return desk.enabled
		end,
		pause = request("pause"),
		resume = request("resume"),
		regenerate = function(callback)
			if desk.fail["remapper.regenerate"] == "throw" then error("regenerate exploded", 0) end
			desk.regenerations[#desk.regenerations + 1] = callback
			return true
		end,
	}
end

function M.input_double(desk)
	return {
		when_idle = function(callback)
			if desk.fail["input.when_idle"] == "throw" then error("drain exploded", 0) end
			if desk.defer_idle then desk.idle[#desk.idle + 1] = callback else callback() end
			return desk.fail["input.when_idle"] ~= "false"
		end,
		acquire_admission_fence = function(owner)
			desk.fence_owners[#desk.fence_owners + 1] = owner
			if desk.fail["input.acquire"] == "throw" then error("acquire exploded", 0) end
			if desk.fail["input.acquire"] == "nil" or desk.fence then return nil end
			desk.fence = { serial = #desk.fence_owners }
			return desk.fence
		end,
		release_admission_fence = function(token)
			desk.releases = desk.releases + 1
			if desk.fail["input.release"] == "throw" then error("release exploded", 0) end
			if desk.fail["input.release"] == "false" or token ~= desk.fence then return false end
			desk.fence = nil
			return true
		end,
		defer_after_callback = function(label, callback)
			desk.deferred[#desk.deferred + 1] = { label = label, run = callback }
			return true
		end,
	}
end

function M.scheduler_double(desk)
	return {
		every = function(seconds, callback)
			if desk.fail["timer.every"] == "throw" then error("every exploded", 0) end
			local handle = { seconds = seconds, callback = callback }
			desk.watchdogs[#desk.watchdogs + 1] = handle
			return handle, desk.fail["timer.every"] ~= "false"
		end,
		after = function(seconds, callback)
			if desk.fail["timer.after"] == "throw" then error("after exploded", 0) end
			local handle = { seconds = seconds, callback = callback }
			desk.later[#desk.later + 1] = handle
			return handle, desk.fail["timer.after"] ~= "false"
		end,
		cancel = function(handle)
			if desk.fail["timer.cancel"] == "throw" then error("cancel exploded", 0) end
			if desk.fail["timer.cancel"] == "false" then return false end
			handle.cancelled = true
			return true
		end,
	}
end

function M.tap_double(desk)
	return {
		new = function(types, callback)
			if desk.fail["tap.new"] == "throw" then error("tap constructor exploded", 0) end
			if desk.fail["tap.new"] == "nil" then return nil end
			local tap = { types = types, fn = callback, enabled = false, starts = 0, stops = 0 }
			if desk.fail["tap.no_start"] ~= "true" then
				function tap.start()
					tap.starts = tap.starts + 1
					if desk.fail["tap.start"] == "throw" then error("start exploded", 0) end
					if desk.fail["tap.start"] == "false" then return false end
					if desk.fail["tap.start"] ~= "disabled" then tap.enabled = true end
					return tap
				end
			end
			if desk.fail["tap.no_query"] ~= "true" then
				function tap.isEnabled()
					if desk.fail["tap.query"] == "throw" then error("query exploded", 0) end
					return tap.enabled
				end
			end
			if desk.fail["tap.no_stop"] ~= "true" then
				function tap.stop()
					tap.stops = tap.stops + 1
					if desk.fail["tap.stop"] == "throw" then error("stop exploded", 0) end
					if desk.fail["tap.stop"] == "false" then return false end
					tap.enabled = false
					return tap
				end
			end
			desk.tap = tap
			desk.taps[#desk.taps + 1] = tap
			return tap
		end,
		on_change = function(name, listener)
			desk.gate_listener, desk.gate_name = listener, name
		end,
	}
end

return M

--- tests/unit/gestures/engine/engine/lifecycle_natives.lua

--- ==============================================================================
--- MODULE: Gesture Lifecycle Native Doubles
--- DESCRIPTION:
--- The native boundaries of the lifecycle harness: recurring timers, touch
--- devices and their watchers, the gated primer tap and the wake watcher. Each
--- records what it was asked and reads `ctl` at call time.
--- ==============================================================================

local M = {}

function M.note(ctx, entry)
	ctx.trace[#ctx.trace + 1] = entry
end

function M.hook(ctx, point)
	local fn = ctx.ctl.hooks[point]
	if fn then
		ctx.ctl.hooks[point] = nil
		fn(ctx.gestures, ctx)
	end
end

function M.install_scheduler(ctx)
	local scheduler = {}
	function scheduler.every(interval, callback)
		local handle = { id = #ctx.timers + 1, interval = interval, callback = callback, active = true }
		if ctx.ctl.every == "no_handle" then return nil, false end
		ctx.timers[#ctx.timers + 1] = handle
		M.note(ctx, "timer.every:" .. tostring(interval))
		M.hook(ctx, "timer")
		if ctx.ctl.every == "uncommitted" then return handle, false end
		return handle, true
	end
	function scheduler.cancel(handle)
		M.note(ctx, "timer.cancel:" .. handle.id)
		if ctx.ctl.cancel_timer == "refuse" or handle.refuse then return false end
		handle.active = false
		return true
	end
	package.loaded["core.events.timer_scheduler"] = scheduler
end

local function new_watcher(ctx, id)
	local watcher = { id = id, running_state = false, start_calls = 0, stop_calls = 0 }
	local function mode(key) return watcher[key] or ctx.ctl[key] end
	function watcher:start()
		self.start_calls = self.start_calls + 1
		M.hook(ctx, "watcher_start")
		local how = mode("watcher_start")
		if how == "partial_throw" then
			self.running_state = true
			error("raised after activation")
		end
		if how == "throw" then
			self.running_state = true
			error("start raised")
		end
		if how == "false" then
			self.running_state = true
			return false
		end
		if how == "idle" then return self end
		self.running_state = true
		return self
	end
	function watcher:stop()
		self.stop_calls = self.stop_calls + 1
		M.note(ctx, "watcher.stop:" .. tostring(id))
		local how = mode("watcher_stop")
		if how == "stuck_false" then return false end
		if how == "stuck" then return self end
		self.running_state = false
		if how == "throw_stopped" then error("stop raised after release") end
		if how == "false_stopped" then return false end
		return self
	end
	function watcher:running()
		local how = mode("watcher_running")
		if how == "throw" then error("running raised") end
		if how == "text" then return "yes" end
		if how == "nil" then return nil end
		return self.running_state
	end
	function watcher:alive()
		if mode("watcher_alive") == "throw" then error("alive raised") end
		return mode("watcher_alive") == true
	end
	return watcher
end

local function new_device(ctx, id)
	local device = {
		deviceID = function() return id end,
		builtin = function() return "built-in" end,
		alive = function() return "alive-yes" end,
		running = function() error("device running raised") end,
		MTHIDDevice = function() return "hid" end,
		driverReady = function() return "ready" end,
	}
	function device:frameCallback(callback)
		ctx.callbacks[id] = callback
		M.hook(ctx, "frame_callback")
		if ctx.ctl.frame_callback == "throw" then error("registration raised") end
		if ctx.ctl.frame_callback == "nil" then return nil end
		if ctx.ctl.frame_callback == "number" then return 7 end
		local watcher = new_watcher(ctx, id)
		if ctx.ctl.frame_callback == "no_start" then watcher.start = nil end
		if ctx.ctl.frame_callback == "no_stop" then watcher.stop = nil end
		if ctx.ctl.frame_callback == "no_running" then watcher.running = nil end
		ctx.watchers[#ctx.watchers + 1] = watcher
		ctx.watcher_of[id] = watcher
		return watcher
	end
	return device
end

function M.new_touchdevice(ctx)
	return {
		devices = function()
			ctx.enumerations = ctx.enumerations + 1
			M.hook(ctx, "devices")
			if ctx.ctl.devices_mode == "throw" then error("enumeration raised") end
			if ctx.ctl.devices_mode == "junk" then return "junk" end
			local list = {}
			for i, id in ipairs(ctx.ctl.devices) do list[i] = id end
			return list
		end,
		forDeviceID = function(id)
			if ctx.ctl.for_device == "throw" then error("lookup raised") end
			if ctx.ctl.for_device == "nil" then return nil end
			ctx.devices_of[id] = new_device(ctx, id)
			return ctx.devices_of[id]
		end,
	}
end

function M.install_primer_gate(ctx)
	local gate = {}
	function gate.is_open() return ctx.ctl.gate_open end
	function gate.on_change(name, callback) ctx.listeners[name] = callback end
	function gate.new(types, callback)
		ctx.primer_types = types
		M.hook(ctx, "primer_factory")
		if ctx.ctl.primer_new == "throw" then error("tap construction raised") end
		if ctx.ctl.primer_new == "nil" then return nil end
		if ctx.ctl.primer_new == "no_start" then return {} end
		local tap = { callback = callback, running = false, start_calls = 0 }
		function tap:start()
			self.start_calls = self.start_calls + 1
			M.hook(ctx, "primer_start")
			if ctx.ctl.primer_start == "throw" then error("tap start raised") end
			if ctx.ctl.primer_start == "false" then return false end
			self.running = ctx.ctl.primer_start ~= "idle"
			return self
		end
		function tap:stop()
			M.note(ctx, "primer.stop")
			local how = ctx.ctl.primer_stop
			if how == "throw" then error("tap stop raised") end
			if how == "false" then return false end
			if how == "nil" then return nil end
			self.running = false
			return self
		end
		if ctx.ctl.primer_new ~= "no_enabled" then
			function tap:isEnabled()
				if ctx.ctl.primer_enabled == "throw" then error("state raised") end
				return self.running
			end
		end
		ctx.primers[#ctx.primers + 1] = tap
		return tap
	end
	package.loaded["keyboard.adapters.event_tap_gate"] = gate
end

function M.install_wake(ctx)
	if ctx.ctl.wake_module == "junk" then
		package.loaded["hs.caffeinate.watcher"] = "junk"
		return
	end
	if ctx.ctl.wake_module == "number" then
		package.loaded["hs.caffeinate.watcher"] = 7
		return
	end
	if ctx.ctl.wake_module == "no_new" then
		package.loaded["hs.caffeinate.watcher"] = {}
		return
	end
	local module = { systemDidWake = 11, screensDidUnlock = 12, other = 13 }
	function module.new(callback)
		M.hook(ctx, "wake_factory")
		if ctx.ctl.wake_new == "throw" then error("wake construction raised") end
		if ctx.ctl.wake_new == "nil" then return nil end
		if ctx.ctl.wake_new == "no_start" then return {} end
		local handle = { callback = callback, running = false }
		function handle:start()
			M.hook(ctx, "wake_start")
			if ctx.ctl.wake_start == "throw" then error("wake start raised") end
			if ctx.ctl.wake_start == "other" then return {} end
			self.running = true
			return self
		end
		function handle:stop()
			M.note(ctx, "wake.stop")
			local how = ctx.ctl.wake_stop
			if how == "throw" then error("wake stop raised") end
			if how == "false" then return false end
			if how == "nil" then return nil end
			self.running = false
			return self
		end
		ctx.wakes[#ctx.wakes + 1] = handle
		return handle
	end
	package.loaded["hs.caffeinate.watcher"] = module
end

return M

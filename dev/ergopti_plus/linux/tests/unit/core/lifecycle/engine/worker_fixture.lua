--- tests/unit/core/lifecycle/engine/worker_fixture.lua

--- ==============================================================================
--- MODULE: Native Worker Recording Ports
--- DESCRIPTION:
--- Builds a worker owner over recording process and timer ports. Each option
--- overrides one behaviour and receives the fixture first.
--- ==============================================================================

local Worker = require("core.lifecycle.engine.native_worker_owner")

--- Runs the override of one port, or its default behaviour.
local function hook(f, name, fallback, ...)
	if f.options[name] then return f.options[name](f, ...) end
	return fallback(...)
end

local function process_handle(f)
	return {
		start = function() f.starts = f.starts + 1; return hook(f, "start", function() return true end) end,
		isSettled = function()
			f.probes = f.probes + 1
			return hook(f, "is_settled", function() return f.settled end)
		end,
		terminate = function(force)
			f.terminated[#f.terminated + 1] = force
			return hook(f, "terminate", function() return false end)
		end,
		onSettled = function(callback)
			f.notify = callback
			return hook(f, "on_settled", function() return true end, callback)
		end,
	}
end

local function native_timers(f)
	return {
		new_timer = function()
			f.new_timers = f.new_timers + 1
			return hook(f, "new_timer", function() return { "timer" } end)
		end,
		timer_start = function(timer, first, repeated, tick)
			f.tick = tick
			f.timer_starts[#f.timer_starts + 1] = { timer, first, repeated }
			return hook(f, "timer_start", function() return 0 end, tick)
		end,
		timer_stop = function()
			f.stops = f.stops + 1
			return hook(f, "timer_stop", function() return 0 end)
		end,
		close = function(_, callback)
			f.closes[#f.closes + 1] = callback
			return hook(f, "close", function() callback(); return 0 end, callback)
		end,
	}
end

local function worker_ports(f)
	local o = f.options
	local ports = {
		timeout_ms = 1000, retry_ms = 250,
		parse = function(value)
			f.parsed[#f.parsed + 1] = { value = value }
			return hook(f, "parse", function(v) return v end, value)
		end,
		complete = function(status, binding)
			f.done[#f.done + 1] = { status, binding }
			if o.complete then o.complete(f) end
		end,
		observed = function(status) f.observed[#f.observed + 1] = status end,
		runner = { spawn = function(executable, arguments, completed, admitted)
			f.spawns[#f.spawns + 1] = { executable, arguments }
			f.completed, f.admitted = completed, admitted
			local handle = process_handle(f)
			return hook(f, "spawn", function() return handle end, handle)
		end },
		native = native_timers(f),
	}
	if o.retire then
		ports.retire = function(binding, status, cancelled)
			f.retires[#f.retires + 1] = { binding, status, cancelled }
			return o.retire(f)
		end
	end
	if o.pulse then
		ports.pulse = function(binding)
			f.pulses[#f.pulses + 1] = binding
			return o.pulse(f)
		end
	end
	for key, value in pairs(o.ports or {}) do ports[key] = value end
	return ports
end

return function(options)
	local f = { options = options or {}, spawns = {}, terminated = {}, done = {}, observed = {}, pulses = {},
		retires = {}, timer_starts = {}, stops = 0, closes = {}, probes = 0, admissions = 0, starts = 0,
		captured = {}, parsed = {}, new_timers = 0, settled = false, admit = true }
	f.ports = worker_ports(f)
	f.owner = Worker.new(function(binding)
		f.captured[#f.captured + 1] = binding
		return hook(f, "capture", function()
			return { executable = "exe", arguments = { "a" } }, function()
				f.admissions = f.admissions + 1
				return hook(f, "admission", function() return f.admit end)
			end
		end, binding)
	end, f.ports)
	function f.run(binding) return f.owner.run(binding or "b") end
	function f.finish(status)
		f.completed(status)
		f.settled = true
		f.notify()
	end
	return f
end

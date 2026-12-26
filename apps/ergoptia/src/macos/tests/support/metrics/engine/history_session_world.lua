--- tests/support/metrics/engine/history_session_world.lua

--- Scripted collaborators around the physical history session: every port it
--- consumes is a recorder the test can steer, so each answer the session gives
--- is observed without a native clock, capture child or coordinator.
local M = {}

local NAMES = {
	"metrics.engine.capture.physical_history_session", "metrics.engine.capture.physical_history_coordinator",
	"shortcuts.adapters.physical_history_context", "shortcuts.adapters.physical_observation_clock",
	"metrics.engine.capture.physical_capture", "metrics.engine", "metrics.engine.context_tracker",
	"metrics.engine.system.watchers", "shortcuts.engine.script_control", "core.process.adapters.shell_runner",
	"metrics.engine.capture.physical_key_identity", "metrics.engine.journal.log_manager",
	"metrics.engine.capture.physical_lease_policy", "core.events.timer_scheduler",
	"metrics.engine.capture.physical_media_metrics",
}
local helpers = require("tests.helpers")

--- Runs the named hook of the world when the test installed one.
local function hook(w, name, ...)
	if w.hooks[name] then return w.hooks[name](...) end
end

--- Answers the scripted value of a port, or its default.
local function answer(w, name, default)
	local scripted = w.answers[name]
	if scripted == nil then return default end
	return scripted
end

local function coordinator_model(w)
	return { MAX_HISTORY = 64, new = function(subscriber, capacity, dependencies)
		w.subscriber, w.capacity, w.dependencies = subscriber, capacity, dependencies
		local coordinator = {}
		function coordinator.status() return { state = answer(w, "coordinator_state", "bound"), retained_count = 3 } end
		function coordinator.stop() w.coordinator_stops = w.coordinator_stops + 1 end
		function coordinator.retired()
			hook(w, "coordinator_retired")
			return answer(w, "coordinator_retired", true)
		end
		function coordinator.capture_ready()
			w.capture_readies = w.capture_readies + 1
			return answer(w, "capture_ready", true)
		end
		function coordinator.context(ticks) hook(w, "context", ticks); return { allowed = true, at = ticks } end
		function coordinator.context_interval(first, last) return { allowed = true, at = first, to = last } end
		function coordinator.on_retirement_hint(callback)
			w.hint = callback
			return answer(w, "hint_accepted", true)
		end
		return coordinator
	end }
end

local function capture_model(w)
	local capture = {}
	function capture.init(ports)
		w.ports = ports
		if w.answers.init_raises then error("native initializer raised") end
		return answer(w, "init", true)
	end
	function capture.stop(observer)
		w.capture_stops = w.capture_stops + 1
		if observer then w.native_observer = observer end
		w.capture_settled = not w.answers.stop_pending
		return true
	end
	function capture.bind_history_scope()
		hook(w, "capture_bind")
		local token = {}
		return answer(w, "capture_bound", true), {
			identity = function() return token end,
			current = function() return answer(w, "capture_current", true) end,
			admitted = function() return nil end,
			clock = function() return nil end,
			settled = function() return w.capture_settled == true end,
			release = function()
				w.releases = w.releases + 1
				return answer(w, "release", true)
			end,
		}
	end
	function capture.bind_managed_source(owner)
		w.manager_owner = owner
		return w.source
	end
	return capture
end

local function clock_model(w)
	return { bind_history_scope = function()
		if w.answers.clock_refused then return nil, "clock_scope_refused" end
		local token = {}
		return {
			identity = function() return token end,
			current = function() return true end,
			read = function() return 1 end,
			detach = function() return answer(w, "clock_detach", true) end,
			retired = function() return answer(w, "clock_retired", true) end,
			on_retired = function(_, _, callback)
				w.clock_hint = callback
				return answer(w, "clock_hint_accepted", true)
			end,
		}
	end }
end

local function source_model(w)
	local token = {}
	return {
		identity = function() return token end,
		current = function() return answer(w, "source_current", true) end,
		lease_identity = function() return w.lease_token end,
		start = function(_, _, options)
			w.starts[#w.starts + 1] = options
			w.lease_token = {}
			hook(w, "start", options)
			return answer(w, "start", true), w.lease_token
		end,
		stop_lease = function(_, _, observer)
			w.lease_stops = w.lease_stops + 1
			w.lease_observer = observer
			return answer(w, "stop_lease", true)
		end,
		shutdown = function(_, _, observer)
			w.shutdowns = w.shutdowns + 1
			w.shutdown_observer = observer
			return true
		end,
		retired = function() return answer(w, "source_retired", true) end,
	}
end

local function policy_model(w)
	return { new = function(_, ports)
		local scope_token = {}
		return {
			begin = function() w.state = "starting"; return {} end,
			captured = function() return answer(w, "captured", true) end,
			admitted = function() return answer(w, "admitted", { action = "arm_rotation", delay = 600 }) end,
			verdict = function(_, _, record) w.verdicts[#w.verdicts + 1] = record; return w.answers.verdict end,
			rotate = function() return answer(w, "rotate", { action = "retire" }) end,
			-- The real policy only continues once the owner proves the lease retired.
			continue = function(_, request)
				hook(w, "continue")
				if not ports.retired(request) then return nil, "policy_retirement_pending" end
				return w.answers.continue, w.answers.continue_refusal
			end,
			retry_ready = function() return answer(w, "retry_ready", { action = "start" }) end,
			stop = function() w.policy_stops = w.policy_stops + 1 end,
			status = function()
				hook(w, "policy_status")
				return { state = w.state, retries = 2 }
			end,
			subscription = function()
				return {
					identity = function() return scope_token end,
					detach = function() return true end,
					retired = function() return answer(w, "policy_retired", true) end,
				}
			end,
		}
	end }
end

local function scheduler_model(w)
	return {
		after = function(delay, callback)
			local timer = { delay = delay, callback = callback, settled_observers = 0 }
			w.timers[#w.timers + 1] = timer
			return timer, true
		end,
		cancel = function() return not w.answers.cancel_pending end,
		onSettled = function(timer, observer)
			timer.settled_observers = timer.settled_observers + 1
			timer.settled = observer
			return true
		end,
	}
end

--- Returns a binder that records what the session asked it and answers as scripted.
local function binder(w, name, boolean_result)
	return function(...)
		local call = { name = name, arguments = table.pack(...) }
		w.binds[name] = call
		local scope = {}
		call.scope = scope
		if boolean_result then
			if w.answers.bind_refused then return false, "bind_refused", scope end
			return true, name .. "_token", scope
		end
		return name .. "_token", nil, scope
	end
end

local function install(w)
	local loaded = package.loaded
	loaded["metrics.engine.capture.physical_history_coordinator"] = coordinator_model(w)
	loaded["metrics.engine.capture.physical_capture"] = capture_model(w)
	loaded["shortcuts.adapters.physical_observation_clock"] = clock_model(w)
	loaded["shortcuts.adapters.physical_history_context"] = { new = function() return {} end }
	loaded["metrics.engine"] = { bind_physical_configuration_observer = binder(w, "configuration", true),
		bind_physical_lifecycle_observer = binder(w, "engine"), may_persist = function() return true end }
	loaded["metrics.engine.context_tracker"] = {
		bind_physical_correlated_context_observer = binder(w, "context", true),
		sample_physical_context = function(_, token)
			w.samples[#w.samples + 1] = token
			return w.answers.sample
		end }
	loaded["metrics.engine.system.watchers"] = { bind_physical_lifecycle_observer = binder(w, "system") }
	loaded["shortcuts.engine.script_control"] = { bind_physical_pause_observer = binder(w, "pause") }
	loaded["core.process.adapters.shell_runner"] = { spawn = function() end }
	loaded["metrics.engine.capture.physical_key_identity"] = { resolve = function() end }
	loaded["metrics.engine.journal.log_manager"] = { log_physical_press = function() end,
		log_physical_release = function() end }
	loaded["metrics.engine.capture.physical_lease_policy"] = policy_model(w)
	loaded["core.events.timer_scheduler"] = scheduler_model(w)
	loaded["metrics.engine.capture.physical_media_metrics"] = { new = function() return w.answers.media end }
end

--- Builds one isolated world and hands it to the test with the session module loaded.
--- @param callback function Receives the world; `w.adapter` is the module under test.
function M.run(callback)
	helpers.with_fresh_modules(NAMES, function()
		local w = { answers = {}, hooks = {}, binds = {}, starts = {}, timers = {}, samples = {}, verdicts = {},
			refusals = {}, coordinator_stops = 0, capture_stops = 0, capture_readies = 0, releases = 0,
			lease_stops = 0, shutdowns = 0, policy_stops = 0, state = "prepared" }
		w.source = source_model(w)
		install(w)
		w.adapter = require("metrics.engine.capture.physical_history_session")
		function w.refused(reason)
			w.refusals[#w.refusals + 1] = reason
			hook(w, "refused", reason)
		end
		callback(w)
	end)
end

--- Prepares the per-lease session with its recorded ports.
function M.legacy(callback)
	M.run(function(w)
		w.session = w.adapter.init(32, w.refused)
		callback(w, w.session)
	end)
end

--- Prepares the managed successor owner; `script` steers answers before init.
function M.managed(callback, script)
	M.run(function(w)
		if script then script(w) end
		w.manager, w.reason = w.adapter.init(32, w.refused, { managed = true })
		callback(w, w.manager)
	end)
end

M.TIMEBASE = { version = 1, domain = "mach_absolute_time", numer = 1, denom = 1 }

--- Acknowledges the clock of the per-lease session, which binds every source.
function M.bound(w)
	assert(w.ports.clock_ready(M.TIMEBASE) == true, "the scripted world refused its clock")
end

--- Returns explicit start options acceptable to the manager.
function M.options()
	return { executable = "/owned/capture", requirement = "pinned", batch_limit = 8, frame_limit = 32,
		arguments = { "--capture", "25" } }
end

--- Fires every armed timer of the given delay once, in arming order.
function M.fire(w, delay)
	for index = 1, #w.timers do
		local timer = w.timers[index]
		if timer.delay == delay and not timer.fired then
			timer.fired = true
			timer.callback()
		end
	end
end

return M

--- tests/support/ai/models_mutation/ollama/ollama_native_doubles.lua

--- ==============================================================================
--- MODULE: Ollama Manager Native Doubles
--- DESCRIPTION:
--- Stands in for the asynchronous boundaries of the Ollama models manager:
--- native tasks, spawned probes, timers, HTTP, the daemon and the window.
---
--- FEATURES & RATIONALE:
--- 1. Nothing completes by itself: a test delivers each terminal, chunk, timer
---    and answer, in the order it studies.
--- 2. Real settlement order: a timer loses its native part, then its observers
---    run, then its callback, as in the real scheduler.
--- ==============================================================================

local M = {}

local Record = require("tests.support.ai.models_mutation.ollama.ollama_record")

local render, render_all, answer = Record.render, Record.render_all, Record.answer

--- Builds one native task double, driven by `modes["<label>.<method>"]`.
--- @param w table World.
--- @param label string
--- @param on_done function
--- @param on_chunk_or_args function|table|nil
--- @return table task
local function task_double(w, label, on_done, on_chunk_or_args)
	local task = {
		world_name = label,
		chunk = type(on_chunk_or_args) == "function" and on_chunk_or_args or nil,
		running = false,
	}
	--- Ends the native process, then delivers its completion.
	function task.done(...)
		task.running = false
		return on_done(...)
	end
	local function method(name, default)
		if w.modes[label .. "." .. name] == Record.ABSENT then return end
		task[name] = function(self)
			assert(self == task, "a native task method received another handle")
			if name ~= "isRunning" then w.note("%s '%s'", name, label) end
			return answer(w.modes[label .. "." .. name], default(), task)
		end
	end
	method("isRunning", function() return task.running end)
	method("terminate", function() return task end)
	method("closeInput", function() return task end)
	w.tasks[label] = task
	return task
end

--- Installs the native task lifecycle.
--- @param w table World.
local function install_tasks(w)
	local Lifecycle = {}
	package.loaded["core.process.adapters.task_lifecycle"] = Lifecycle
	--- Builds one native task double, driven by `modes["<label>.<method>"]`.
	function Lifecycle.native(label, executable, on_done, on_chunk_or_args, args)
		label = tostring(label)
		local streaming = type(on_chunk_or_args) == "function" or args ~= nil
		w.note("task '%s': %s %s%s", label, tostring(executable),
			render(args or on_chunk_or_args), streaming and " (five arguments)" or "")
		local built = answer(w.modes[label .. ".create"], true)
		if built ~= true then return built end
		return task_double(w, label, on_done, on_chunk_or_args)
	end
	function Lifecycle.start(task, label)
		w.note("start '%s' as '%s'", task.world_name, tostring(label))
		task.running = true
		local started = answer(w.modes[task.world_name .. ".start"], true, task)
		if started ~= true and w.modes[task.world_name .. ".acquired"] ~= true then task.running = false end
		return started
	end
	function Lifecycle.terminate(task, label)
		w.note("signal '%s' as '%s'", task.world_name, tostring(label))
		return answer(w.modes[task.world_name .. ".signal"], true)
	end
end

--- Builds one spawned probe double.
--- @param w table World.
--- @param on_done function
--- @return table handle
local function probe_double(w, on_done)
	local handle = { world_name = "probe", done = on_done, settled = false, observers = {} }
	function handle.start()
		w.note("probe.start()")
		return answer(w.modes["spawn.start"], true, handle)
	end
	if w.modes["spawn.terminate"] ~= Record.ABSENT then
		function handle.terminate()
			w.note("probe.terminate()")
			local accepted = answer(w.modes["spawn.terminate"], true, handle)
			return accepted, w.modes["spawn.terminate_state"] or (accepted and "settled" or "refused")
		end
	end
	if w.modes["spawn.isSettled"] ~= Record.ABSENT then
		function handle.isSettled() return answer(w.modes["spawn.isSettled"], handle.settled, handle) end
	end
	if w.modes["spawn.onSettled"] ~= Record.ABSENT then
		function handle.onSettled(observer)
			w.note("probe.onSettled()")
			handle.observers[#handle.observers + 1] = observer
			return answer(w.modes["spawn.onSettled"], true, handle)
		end
	end
	w.probe = handle
	w.probes[#w.probes + 1] = handle
	return handle
end

--- Installs the shell runner.
--- @param w table World.
local function install_probes(w)
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(executable, args, on_done)
			w.note("spawn %s %s", tostring(executable), render(args))
			if w.modes["spawn.handle"] ~= nil then return answer(w.modes["spawn.handle"]) end
			return probe_double(w, on_done)
		end,
	}
end

--- Installs the timer scheduler, and the controls that deliver its timers.
--- @param w table World.
local function install_timers(w)
	local Timer = {}
	package.loaded["core.events.timer_scheduler"] = Timer
	--- Settles one timer handle as the real scheduler does: the native timer
	--- goes first, then its observers run.
	local function settle(handle)
		local observers = handle.observers
		handle.observers = {}
		handle.timer = nil
		for _, observer in ipairs(observers) do observer() end
	end
	function Timer.after(delay, fn)
		w.note("timer after %s s", tostring(delay))
		local handle = { world_name = "timer", timer = {}, observers = {}, fn = fn }
		w.timer = handle
		w.timers[#w.timers + 1] = handle
		if w.modes["timer.after"] ~= nil then return answer(w.modes["timer.after"], nil, handle) end
		return handle, true
	end
	function Timer.onSettled(handle, observer)
		w.note("timer observed")
		if w.modes["timer.onSettled"] ~= nil then
			return answer(w.modes["timer.onSettled"], nil, handle, observer)
		end
		if handle.timer == nil then observer(); return true end
		handle.observers[#handle.observers + 1] = observer
		return true
	end
	function Timer.cancel(handle)
		w.note("timer cancel")
		if w.modes["timer.cancel"] ~= nil then return answer(w.modes["timer.cancel"], nil, handle) end
		settle(handle)
		return true
	end
	w.settle_timer = settle
	--- Delivers one due timer; `stuck` keeps the native timer, as after a refused stop.
	function w.fire(handle, stuck)
		w.note("-- timer fires")
		if not stuck then settle(handle) end
		return handle.fn()
	end
end

--- Installs the HTTP client.
--- @param w table World.
local function install_http(w)
	package.loaded["core.network.adapters.http_client"] = {
		new = function()
			local client = { world_name = "http" }
			function client.post(url, headers, body, on_result)
				w.note("post %s %s %s", tostring(url), render(headers), tostring(body))
				client.respond = on_result
				return answer(w.modes["http.post"], true, client)
			end
			function client.cancel()
				w.note("http.cancel()")
				return answer(w.modes["http.cancel"], true)
			end
			if w.modes["http.onSettled"] ~= Record.ABSENT then
				function client.onSettled(observer)
					w.note("http.onSettled()")
					client.settled = observer
					return true
				end
			end
			w.http = client
			return client
		end,
	}
end

--- Installs the daemon starter.
--- @param w table World.
local function install_daemon(w)
	package.loaded["ai.engine.api.ollama"] = {
		ensure_running = function(options)
			w.note("daemon.ensure_running()")
			w.daemon = options
			return answer(w.modes["daemon.accept"], true, options)
		end,
	}
end

--- Installs the progress window.
--- @param w table World.
local function install_window(w)
	local window = { session = 0, active = false }
	w.window = window
	package.loaded["updater.ui.download_window"] = {
		session_id = function() return answer(w.modes["window.session_id"], window.session, window) end,
		is_active = function() return answer(w.modes["window.is_active"], window.active) end,
		show = function(options)
			w.note("window.show(%s)", render({ kind = options.kind, model = options.model,
				terminal_cmd = options.terminal_cmd, abort = options.on_abort, retry_start = options.on_retry_start }))
			window.options = options
			window.session = window.session + 1
			window.active = true
			return answer(w.modes["window.show"], true)
		end,
		update = function(...) w.note("window.update(%s)", render_all(...)) end,
		complete = function(...) w.note("window.complete(%s)", render_all(...)) end,
	}
	if w.modes.window ~= nil then
		package.loaded["updater.ui.download_window"] = answer(w.modes.window, nil,
			package.loaded["updater.ui.download_window"])
	end
end

--- Installs every asynchronous boundary double.
--- @param w table World.
function M.install_native(w)
	install_tasks(w)
	install_probes(w)
	install_timers(w)
	install_http(w)
	install_daemon(w)
	install_window(w)
end

return M

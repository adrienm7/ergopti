--- tests/support/ai/ollama/ollama_deps_fixture.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Fixture
--- DESCRIPTION:
--- Loads the real checker with the real pause controller, timer scheduler and
--- task lifecycle over a modelled Hammerspoon. Every other port is a recorder,
--- so a test reads exactly what the checker asked of the window, the daemon,
--- the native task and the logger.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"ai.engine.ollama.deps_checker", "ai.engine.ollama.binary", "ai.engine.api.ollama",
	"ai.engine.api.common", "updater.ui.download_window", "ai.engine.bootstrap.pty_process_group",
	"ai.adapters.python_interpreter", "core.lifecycle.engine.dev_source",
	"core.logger.engine.logger", "core.events.timer_scheduler",
	"core.process.adapters.task_lifecycle", "ai.adapters.managed_ollama_bootstrap",
	"ai.adapters.native_bootstrap_pty", "core.network.adapters.system_curl",
	"ai.engine.bootstrap.dependency_bootstrap_pause_owner",
}

M.ROOT = "/repo"
-- Where the driver sits under a project root, as the checker expects it.
M.DRIVER_REL = "/apps/" .. require("core.fs.engine.app_dirs").macos.folder_name:lower() .. "/src/macos"
M.DRIVER = M.ROOT .. M.DRIVER_REL
M.RESOLVED_BIN = "/fixture/ollama"
M.NATIVE_DIR = "/fixture/ollama-native-http"
M.PYTHON = "/fixture/python3"
M.WRAPPER = "/tmp/fixture-wrapper.py"

local function set_upvalue(fn, wanted, replacement)
	for index = 1, 200 do
		local name = debug.getupvalue(fn, index)
		if not name then break end
		if name == wanted then
			debug.setupvalue(fn, index, replacement)
			return true
		end
	end
	return false
end

--- A recording progress window. `hooks[name]` runs after the call is recorded.
local function new_window(state)
	local window = {}
	local function record(name, ...)
		state.ui[#state.ui + 1] = { name = name, args = table.pack(...) }
		if state.hooks[name] then state.hooks[name](...) end
	end
	function window.is_active()
		local active = state.ui_active
		record("is_active")
		return active
	end
	function window.session_id()
		local session = state.ui_session
		record("session_id")
		return session
	end
	function window.show(opts)
		state.ui_active = true
		state.ui_session = state.ui_session + 1
		record("show", opts)
		return true
	end
	function window.hide()
		state.ui_active = false
		record("hide")
	end
	for _, name in ipairs({ "set_step", "set_detail", "set_progress", "set_error", "append_log" }) do
		window[name] = function(...) record(name, ...) end
	end
	return window
end

local function new_logger(state)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success" }) do
		logger[level] = function(tag, format, ...)
			local ok, message = pcall(string.format, format, ...)
			state.logs[#state.logs + 1] = { level = level, tag = tag,
				message = ok and message or ("UNFORMATTABLE " .. tostring(format)) }
		end
	end
	return logger
end

local function timer_api(state)
	local api = {}
	function api.new(delay, callback)
		local timer = { delay = delay, callback = callback, live = false }
		function timer:start()
			local mode = state.timer_start_mode(self)
			if mode == "false" then return false end
			self.live = true
			if mode == "sync" then self.callback() end
			return self
		end
		function timer:stop()
			if state.timer_stop_mode(self) == "false" then return false end
			self.live = false
			return self
		end
		function timer:running() return self.live end
		--- Delivers the callback the way the native run loop would.
		function timer:fire()
			if not self.live then return false end
			self.callback()
			return true
		end
		state.timers[#state.timers + 1] = timer
		return timer
	end
	function api.absoluteTime() return math.floor(state.now * 1e9) end
	function api.secondsSinceEpoch() return 1000 + state.now end
	return api
end

local function task_api(state)
	return {
		new = function(executable, done, stream, args)
			if state.task_refused then return nil end
			local task = { executable = executable, args = args, done = done,
				stream = stream, starts = 0, terminations = 0 }
			function task:start()
				self.starts = self.starts + 1
				if state.start_hook then state.start_hook(self) end
				if state.start_result == false then return false end
				return self
			end
			function task:terminate()
				self.terminations = self.terminations + 1
				if state.terminate_hook then state.terminate_hook(self) end
				if state.terminate_result == false then return false end
				return self
			end
			--- Native completion with the status and the final buffered streams.
			function task:complete(code, stdout, stderr)
				return self.done(code or 0, stdout or "", stderr or "")
			end
			--- One native read callback.
			function task:chunk(stdout, stderr)
				return self.stream(self, stdout or "", stderr or "")
			end
			state.tasks[#state.tasks + 1] = task
			return task
		end,
	}
end

local function new_state(options)
	local state = {
		ui = {}, logs = {}, timers = {}, tasks = {}, hooks = {}, daemon_requests = {},
		wrappers_removed = {}, ui_active = false, ui_session = 0, now = 0,
		paused = false, transition = false, epoch = 0,
		resolve = { M.RESOLVED_BIN, nil, "native_managed" },
		candidate = { M.RESOLVED_BIN, {} },
		python = M.PYTHON,
		wrapper = M.WRAPPER,
		missing_files = {},
		developer = false,
		curl = { true },
		timer_start_mode = function() return "true" end,
		timer_stop_mode = function() return "true" end,
	}
	for key, value in pairs(options or {}) do state[key] = value end
	return state
end

local function install(state)
	package.loaded["core.logger.engine.logger"] = new_logger(state)
	package.loaded["core.events.timer_scheduler"] = nil
	package.loaded["core.process.adapters.task_lifecycle"] = nil
	package.loaded["updater.ui.download_window"] = new_window(state)
	package.loaded["core.lifecycle.engine.dev_source"] = {
		is_active = function() return state.developer end,
	}
	package.loaded["ai.engine.ollama.binary"] = {
		resolve = function() return table.unpack(state.resolve, 1, 3) end,
		native_candidate = function()
			state.candidate_reads = (state.candidate_reads or 0) + 1
			if state.candidate_hook then state.candidate_hook() end
			return table.unpack(state.candidate, 1, 3)
		end,
		native_managed_install_dir = function() return M.NATIVE_DIR end,
	}
	package.loaded["ai.engine.api.ollama"] = {
		ensure_running = function(transaction)
			state.daemon_requests[#state.daemon_requests + 1] = transaction
			if state.daemon then return state.daemon(transaction) end
			return true
		end,
	}
	package.loaded["ai.engine.api.common"] = {
		protected_call = function(callback, name, ...)
			state.callback_names = state.callback_names or {}
			state.callback_names[#state.callback_names + 1] = name
			return callback(...)
		end,
	}
	package.loaded["ai.engine.bootstrap.pty_process_group"] = {
		create = function(label)
			state.wrapper_label = label
			if state.wrapper_hook then state.wrapper_hook() end
			if state.wrapper == false then return nil, "disk refused" end
			return state.wrapper
		end,
		remove = function(path)
			state.wrappers_removed[#state.wrappers_removed + 1] = path
			return true
		end,
	}
	package.loaded["ai.adapters.python_interpreter"] = {
		resolve = function() return state.python or nil end,
		native_arch = function() return state.native_arch end,
		native_candidates = function() return { "/fixture/py-a", "/fixture/py-b" } end,
	}
	package.loaded["core.network.adapters.system_curl"] = {
		PATH = "/usr/bin/curl",
		check = function(label)
			state.curl_label = label
			return table.unpack(state.curl, 1, 2)
		end,
	}
	package.loaded["ai.adapters.managed_ollama_bootstrap"] = {
		prepare = function(...) state.native_prepare = table.pack(...); return state.managed_prepare(...) end,
	}
	package.loaded["ai.adapters.native_bootstrap_pty"] = {
		prepare = function(...) state.pty_prepare = table.pack(...); return state.native_pty_prepare(...) end,
	}
end

local function make_control(state)
	return {
		is_paused = function() return state.paused end,
		is_pause_transition_pending = function() return state.transition end,
		get_pause_epoch = function()
			if state.epoch_hook then state.epoch_hook() end
			return state.epoch
		end,
		register_pause_owner = function(name, owner)
			state.owner_name, state.owner = name, owner
			return true
		end,
	}
end

--- Runs `body(state, checker)` over one freshly loaded checker.
--- @param options table|nil State overrides; `keep_root` keeps the real root
---   resolver and `unconfigured` leaves the pause owner unregistered.
--- @param body function
function M.run(options, body)
	helpers.with_stub_scope(MODULES, function()
		local state = new_state(options)
		install(state)
		local checker = helpers.load_with_stubs("ai.engine.ollama.deps_checker", {
			fs = { attributes = function(path, attribute)
				state.stats = state.stats or {}
				state.stats[#state.stats + 1] = { path, attribute }
				if state.missing_files[path] then return nil end
				return "file"
			end },
			timer = timer_api(state),
			task = task_api(state),
		})
		-- load_with_stubs installs its own interpreter model and timings port.
		package.loaded["ai.adapters.python_interpreter"] = nil
		install(state)
		package.loaded["ai.engine.ollama.deps_checker"] = nil
		-- The controller captured the first load's logger and scheduler.
		package.loaded["ai.engine.bootstrap.dependency_bootstrap_pause_owner"] = nil
		checker = require("ai.engine.ollama.deps_checker")
		if not state.keep_root then
			assert(set_upvalue(checker.check_and_install_deps, "resolve_project_root",
				function() return M.ROOT end), "the checker resolves its root through an upvalue")
		end
		if not state.unconfigured then
			assert(checker.configure_pause_owner(make_control(state)))
		end
		body(state, checker)
	end)
end

--- Returns the recorded window calls of one name, in order.
function M.ui(state, name)
	local calls = {}
	for _, call in ipairs(state.ui) do
		if call.name == name then calls[#calls + 1] = call end
	end
	return calls
end

--- Returns the window writes, leaving the two read-only queries out.
function M.writes(state)
	local names = {}
	for _, call in ipairs(state.ui) do
		if call.name ~= "is_active" and call.name ~= "session_id" then names[#names + 1] = call.name end
	end
	return table.concat(names, ",")
end

--- True when a log line of `level` contains `text`.
function M.logged(state, level, text)
	for _, line in ipairs(state.logs) do
		if line.level == level and line.message:find(text, 1, true) then return true end
	end
	return false
end

--- True when one log call used exactly this level, tag and message. The checker
--- logs under its own tag unless another owner is named.
function M.wrote(state, level, message, tag)
	for _, line in ipairs(state.logs) do
		if line.level == level and line.message == message and line.tag == (tag or "ollama_deps") then
			return true
		end
	end
	return false
end

--- Makes the managed preparation answer a guardian that accepts every step.
--- @param options table|nil `lapses_at` numbers the currency query from which
---   the choice stops being current; `mark` and `settle` set to false refuse.
function M.managed_preparation(state, options)
	options = options or {}
	local queries = 0
	local function accept() return true end
	local guardian = { executable = "/fixture/guardian", arguments = {}, rollback = accept,
		bind_input = accept,
		mark_start_attempted = function() return options.mark ~= false end,
		settle = function() return options.settle ~= false end }
	local context = { bind_environment = accept, is_current = function()
		queries = queries + 1
		return queries < (options.lapses_at or math.huge)
	end }
	state.managed_prepare = function() return guardian, true, context end
end

--- Returns the live timer of one delay, newest first.
function M.live_timer(state, delay)
	for index = #state.timers, 1, -1 do
		local timer = state.timers[index]
		if timer.live and (delay == nil or timer.delay == delay) then return timer end
	end
	return nil
end

--- A second caller's completion that records every verdict it receives.
--- @return function callback
--- @return table verdicts
function M.completion()
	local verdicts = {}
	return function(ok) verdicts[#verdicts + 1] = ok end, verdicts
end

M.set_upvalue = set_upvalue

return M

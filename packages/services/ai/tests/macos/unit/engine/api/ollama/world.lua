--- tests/unit/ai/engine/api/ollama/world.lua

--- ==============================================================================
--- MODULE: Ollama API World
--- DESCRIPTION:
--- Runs the real ai/engine/api/ollama.lua over scripted ports: HTTP owners,
--- curl tasks, timers, the managed daemon, the pause state and the clock. The
--- request common module, the parser, the JSON codec, the payload cleanup and
--- the timing registry are the real ones, so a test reads what production sends
--- and publishes.
---
--- FEATURES & RATIONALE:
--- 1. Every port records what it received and is answered by the test, in the
---    order the test chooses, so a late or synchronous answer is scripted.
--- 2. The log is formatted for real and kept in order: a lost or additional
---    diagnostic is visible to expect_logs.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")
local lfs = require("lfs")

M.MODULE = "ai.engine.api.ollama"
M.PORT = 11435
M.ORIGIN = "http://127.0.0.1:11435"
M.UUID = "0123ABCD-4567-89ab-cdef-0123456789AB"
M.NONCE = "0123abcd456789abcdef0123456789ab"

local OWNED = {
	M.MODULE, "ai.engine", "ai.engine.api.common", "ai.engine.api.parser", "ai.engine.api.thinking_families",
	"ai.engine.api.stream_payload_cleanup", "ai.engine.ollama.binary", "ai.engine.ollama.endpoint",
	"ai.engine.ollama.server_command", "ai.engine.prediction.engine", "ai.engine.prediction.progressive_reveal",
	"ai.engine.settings.profiles", "ai.adapters.managed_ollama_daemon", "core.events.timer_scheduler",
	"core.fs.adapters.file_system", "core.fs.adapters.json_codec", "core.i18n.engine.i18n",
	"core.logger.engine.logger", "core.logger.engine.perf_budget", "core.network.adapters.http_client",
	"core.process.adapters.shell_runner", "core.timing.engine.timings", "core.ui.engine.notifications",
	"metrics.engine", "shortcuts.engine.script_control",
}

local CLIENT_NAMES = { "infer", "check", "warmup", "vision", "listing" }





-- ========================
-- ========================
-- ======= 1/ Ports =======
-- ========================
-- ========================

--- One scripted HTTP owner (core/network/adapters/http_client.lua surface).
--- @param name string Name shown in failures.
--- @return table client
local function new_client(name)
	local client = { name = name, requests = {}, cancels = 0, active = false, settled = true, observers = {} }
	local function send(method, url, headers, body, callback)
		local request = { method = method, url = url, headers = headers, body = body, callback = callback }
		client.requests[#client.requests + 1] = request
		client.active = true
		if client.on_send then
			local answered, result = client.on_send(request)
			if answered then return result end
		end
		return true
	end
	function client.get(url, headers, callback) return send("GET", url, headers, nil, callback) end
	function client.post(url, headers, body, callback) return send("POST", url, headers, body, callback) end
	function client.cancel()
		client.cancels = client.cancels + 1
		if client.on_cancel then return client.on_cancel() end
		client.active = false
		return true
	end
	function client.isActive() return client.active end
	function client.isSettled() return client.settled end
	function client.onSettled(observer)
		-- Like the real owner, a settled client reports at once
		if client.settled then observer(); return true end
		client.observers[#client.observers + 1] = observer
		return true
	end
	--- Answers one request, the newest by default.
	function client.answer(response, index)
		local request = client.requests[index or #client.requests]
		client.active, client.settled = false, true
		request.callback(response)
	end
	--- Reports the physical settlement to every waiting observer.
	function client.settle()
		client.settled = true
		local observers = client.observers
		client.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	return client
end

--- One scripted foreground task: a curl stream or the managed daemon.
--- @param extra table Fields the port adds.
--- @return table task
local function new_task(extra)
	local task = { settled = false, starts = 0, terminations = 0, observers = {} }
	for key, value in pairs(extra) do task[key] = value end
	function task.start()
		task.starts = task.starts + 1
		if task.on_start then return task.on_start() end
		return true
	end
	function task.terminate()
		task.terminations = task.terminations + 1
		if task.on_terminate then return task.on_terminate() end
		task.settled = true
		return true, "settled"
	end
	function task.isSettled() return task.settled end
	function task.onSettled(observer)
		task.observers[#task.observers + 1] = observer
		return true
	end
	--- Settles the task and reports it to every observer.
	function task.settle()
		task.settled = true
		local observers = task.observers
		task.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	return task
end

--- The scripted one-shot scheduler (core/events/timer_scheduler.lua surface).
--- @param world table
--- @return table scheduler
local function new_scheduler(world)
	local scheduler = {}
	function scheduler.now()
		if world.on_now then world.on_now() end
		return world.clock
	end
	function scheduler.after(delay, callback)
		local handle = { timer = {}, delay = delay, callback = callback, observers = {}, cancels = 0 }
		world.timers[#world.timers + 1] = handle
		if world.on_after then return world.on_after(handle) end
		return handle, true
	end
	function scheduler.cancel(handle)
		handle.cancels = handle.cancels + 1
		if world.on_timer_cancel then return world.on_timer_cancel(handle) end
		world.settle_handle(handle)
		return true
	end
	function scheduler.onSettled(handle, observer)
		if handle.timer == nil then observer(); return true end
		handle.observers[#handle.observers + 1] = observer
		return true
	end
	return scheduler
end

--- The private payload files, kept on the real disk so their bytes are real.
--- @param world table
--- @return table files
local function new_files(world)
	local files = {}
	function files.read(path)
		local handle = io.open(path, "rb")
		if not handle then return nil, "absent" end
		local content = handle:read("*a")
		handle:close()
		return content
	end
	function files.create_secure_temp_file()
		if world.allocation then return table.unpack(world.allocation, 1, 3) end
		local path = os.tmpname()
		world.payload_paths[#world.payload_paths + 1] = path
		local identity = assert(lfs.symlinkattributes(path))
		return path, nil, { dev = identity.dev, ino = identity.ino }
	end
	function files.classify_no_follow(path)
		local attributes = lfs.symlinkattributes(path)
		if attributes then return attributes, "ok" end
		return nil, "absent"
	end
	function files.remove_if_unchanged(path, expected, _, admitted)
		if world.refuse_unlink then return false, "refused" end
		if files.read(path) ~= expected.content or not admitted() then return false, "changed" end
		return os.remove(path) == true
	end
	return files
end

--- A logger that formats each line and keeps it.
--- @param world table
--- @return table logger
local function new_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(module, format, ...)
			helpers.assert_eq(type(module), "string", "a log line names its module")
			local text = select("#", ...) > 0 and string.format(format, ...) or format
			if module == "llm.api_ollama" then world.logs[#world.logs + 1] = { level = level, text = text } end
			if world.on_log then world.on_log(level, text) end
		end
	end
	logger.pcall = function(module, callback, ...)
		local outcome = table.pack(pcall(callback, ...))
		if not outcome[1] then logger.error(module, "Exception: %s", tostring(outcome[2])) end
		return table.unpack(outcome, 1, outcome.n)
	end
	logger.callback = function(module, label, callback, ...)
		local outcome = table.pack(xpcall(callback, debug.traceback, ...))
		if not outcome[1] then logger.error(module, "Callback '%s' raised: %s.", label, tostring(outcome[2])) end
		return table.unpack(outcome, 1, outcome.n)
	end
	logger.today_log_path = function() return "/fixture/today.log" end
	return logger
end





-- ========================
-- ========================
-- ======= 2/ World =======
-- ========================
-- ========================

--- Installs the scripted transport side: logger, timers, files, HTTP and daemon.
--- @param world table
local function install_transport(world)
	local loaded = package.loaded
	loaded["core.logger.engine.logger"] = new_logger(world)
	helpers.provide_timings()
	loaded["core.events.timer_scheduler"] = new_scheduler(world)
	loaded["core.fs.adapters.file_system"] = new_files(world)
	loaded["core.network.adapters.http_client"] = { new = function()
		local name = CLIENT_NAMES[#world.clients + 1] or ("candidate" .. (#world.clients + 1 - #CLIENT_NAMES))
		local client = new_client(name)
		world.clients[#world.clients + 1] = client
		world[name] = client
		return client
	end }
	local codec = require("core.fs.adapters.json_codec")
	loaded["core.fs.adapters.json_codec"] = setmetatable({
		encode = function(value)
			if world.on_encode then world.on_encode(value) end
			if world.encode_error then return nil, world.encode_error end
			return codec.encode(value)
		end,
		decode = function(text)
			if world.on_decode then world.on_decode(text) end
			return codec.decode(text)
		end,
	}, { __index = codec })
	loaded["core.process.adapters.shell_runner"] = { spawn = function(program, args, on_done, on_chunk)
		local task = new_task({ program = program, args = args, on_done = on_done, on_chunk = on_chunk })
		world.tasks[#world.tasks + 1] = task
		if world.on_spawn then return world.on_spawn(task) end
		return task
	end }
	loaded["ai.engine.ollama.endpoint"] = {
		get_base_url = function()
			if world.on_origin then world.on_origin() end
			return world.origin
		end,
		get_default_port = function() return M.PORT end,
		read_port_override = function() return world.port_override end,
	}
	loaded["ai.engine.ollama.binary"] = { resolve = function()
		if world.on_resolve then world.on_resolve() end
		return table.unpack(world.binary, 1, 3)
	end }
	loaded["ai.engine.ollama.server_command"] = { build = function(...)
		world.command_args = table.pack(...)
		return world.command, world.command_error
	end }
	loaded["ai.adapters.managed_ollama_daemon"] = { prepare = function(command, nonce, callbacks)
		local daemon = new_task({ command = command, nonce = nonce, callbacks = callbacks })
		--- Reports the daemon's own READY receipt.
		function daemon.ready() callbacks.on_ready(daemon) end
		--- Joins the daemon's exit, then reports it.
		function daemon.exit() daemon.settled = true; callbacks.on_done(daemon, 0) end
		world.daemons[#world.daemons + 1] = daemon
		if world.on_prepare then return world.on_prepare(daemon) end
		return daemon, nil, nil
	end }
end

--- Installs the scripted engine side: what the API reports to and reads from.
--- @param world table
local function install_engine(world)
	local loaded = package.loaded
	loaded["core.ui.engine.notifications"] = { notify = function(...)
		world.notifications[#world.notifications + 1] = { ... }
		if world.on_notify then world.on_notify() end
	end }
	loaded["core.logger.engine.perf_budget"] = { judge = function(...)
		world.budgets[#world.budgets + 1] = table.pack(...)
		return false
	end }
	loaded["metrics.engine"] = {
		log_llm = function(...) world.metrics[#world.metrics + 1] = table.pack("ok", ...) end,
		log_llm_failed = function(...) world.metrics[#world.metrics + 1] = table.pack("failed", ...) end,
	}
	loaded["ai.engine.settings.profiles"] = { resolve_system_prompt = function(profile, count)
		world.prompt_counts[#world.prompt_counts + 1] = count
		return profile.system
	end }
	loaded["ai.engine.prediction.progressive_reveal"] = { deliver = function(...)
		world.reveals[#world.reveals + 1] = table.pack(...)
		return true
	end }
	loaded["ai.engine"] = { DEFAULT_STATE = {
		llm_ollama_owned_port = M.PORT, llm_ollama_port = 11434, llm_min_words = 1, llm_max_words = 5,
	} }
	loaded["shortcuts.engine.script_control"] = {
		is_paused = function() return world.paused end,
		get_pause_epoch = function() return world.epoch end,
	}
	loaded["ai.engine.prediction.engine"] = { on_ollama_daemon_exit = function()
		world.daemon_exits = world.daemon_exits + 1
		return world.recovery_result
	end }
end

--- Installs every scripted port and loads a fresh API.
--- @param world table
local function load_api(world)
	install_transport(world)
	install_engine(world)
	if world.configure then world.configure(package.loaded) end
	world.api = helpers.load_with_stubs(M.MODULE, { host = { uuid = function()
		if world.on_uuid then world.on_uuid() end
		return world.uuid
	end } })
	world.logs = {}
end

--- Runs one scenario over a fresh API.
--- @param options table|nil World fields set before the module loads.
--- @param body function Receives the world; world.api is the real module.
function M.run(options, body)
	helpers.with_stub_scope(OWNED, function()
		local world = {
			clients = {}, tasks = {}, timers = {}, daemons = {}, logs = {}, metrics = {}, notifications = {},
			budgets = {}, reveals = {}, payload_paths = {}, prompt_counts = {}, clock = 100, origin = M.ORIGIN,
			uuid = M.UUID, binary = { "/fixture/ollama", nil, "native_managed" }, command = "exec /fixture/owner",
			paused = false, epoch = 1, daemon_exits = 0, recovery_result = true,
		}
		for key, value in pairs(options or {}) do world[key] = value end

		--- Fires one armed timer, the newest by default.
		function world.fire(index)
			local handle = world.timers[index or #world.timers]
			handle.timer = nil
			handle.callback()
		end
		--- Settles one retained timer and reports it to its observers.
		function world.settle_timer(index) world.settle_handle(world.timers[index or #world.timers]) end
		--- Clears one native timer, then reports it, as the real scheduler's stop does.
		function world.settle_handle(handle)
			handle.timer = nil
			local observers = handle.observers
			handle.observers = {}
			for _, observer in ipairs(observers) do observer() end
		end
		--- Requires the exact ordered log lines since the last call, by level and fragment.
		function world.expect_logs(expected)
			local seen = world.logs
			world.logs = {}
			local shown = {}
			for _, line in ipairs(seen) do shown[#shown + 1] = line.level .. ": " .. line.text end
			local listing = table.concat(shown, "\n")
			helpers.assert_eq(#seen, #expected, "log lines:\n" .. listing)
			for index, want in ipairs(expected) do
				local level, fragment = want:match("^(%a+): (.*)$")
				helpers.assert_eq(seen[index].level, level, "level of line " .. index .. ":\n" .. listing)
				helpers.assert_true(seen[index].text:find(fragment, 1, true) ~= nil,
					"line " .. index .. " must say « " .. fragment .. " »:\n" .. listing)
			end
		end

		load_api(world)
		local outcome = table.pack(xpcall(body, debug.traceback, world))
		for _, path in ipairs(world.payload_paths) do os.remove(path) end
		if not outcome[1] then error(outcome[2], 0) end
	end)
end





-- ==========================
-- ==========================
-- ======= 3/ Answers =======
-- ==========================
-- ==========================

--- Decodes one JSON text with the real codec.
--- @param text string
--- @return table value
function M.decode(text)
	return assert(require("core.text.engine.json").decode(text))
end

--- Encodes one value with the real codec.
--- @param value table
--- @return string text
function M.encode(value)
	return assert(require("core.text.engine.json").encode(value))
end

--- A chat answer of the local server.
--- @param content any The message content.
--- @param thinking any The message reasoning.
--- @return table response
function M.chat(content, thinking)
	return { status = 200, body = M.encode({ message = { content = content, thinking = thinking } }) }
end

--- A model listing of the local server.
--- @param ... string The model names it holds.
--- @return table response
function M.tags(...)
	local rows = {}
	for _, name in ipairs({ ... }) do rows[#rows + 1] = '{"name":"' .. name .. '"}' end
	return { status = 200, body = '{"models":[' .. table.concat(rows, ",") .. "]}" }
end

--- One NDJSON record of a chat stream.
--- @param content string The token text.
--- @param done boolean Whether the generation ended.
--- @return string line
function M.record(content, done)
	return M.encode({ message = { content = content }, done = done }) .. "\n"
end

--- A recorder of calls: recorder.calls holds each packed argument list.
--- @param result any What each call returns.
--- @return table recorder Callable through recorder.fn.
function M.recorder(result)
	local recorder = { calls = {} }
	recorder.fn = function(...)
		recorder.calls[#recorder.calls + 1] = table.pack(...)
		return result
	end
	return recorder
end

return M

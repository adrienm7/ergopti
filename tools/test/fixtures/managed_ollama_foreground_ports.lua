--- tools/test/fixtures/managed_ollama_foreground_ports.lua
--- Share explicit controlled ports for the canonical API/manager receiving fixtures.
--- Actual task, HTTP and SDK qualification remains outside this Lua model.
local M = {}
M.NONCE = "0123456789abcdef0123456789abcdef"
M.BINARY, M.LOG, M.PORT = "/private/owned/ollama", "/private/logs/today.log", 45678
M.LAUNCH = "exec /native/python -I /source/serve.py"

function M.new(root, production, options)
	local path_ids = dofile(production .. "/manifest/_generated/paths.lua").ids
	package.path = production .. "/" .. path_ids["ergoptia.macos"] .. "/?.lua;"
		.. production .. "/" .. path_ids["ergoptia.shared"] .. "/?.lua;"
		.. production .. "/" .. path_ids["ergoptia.shared"] .. "/?/init.lua;" .. package.path
	local path = root .. "/" .. path_ids["ergoptia.macos"] .. "/ai/ui/menu/models/manager_ollama.lua"
	local file = assert(io.open(path, "rb")); local source = assert(file:read("*a")); assert(file:close())
	local body = assert(source:match("\t\tstart_restart = function%(%)\n(.-)\n\t\tend\n\n\t\tstart_probe"),
		"The canonical manager must delegate restart through its owned foreground callback")
	local text_utils = assert(loadfile(production .. "/" .. path_ids["ergoptia.macos"] .. "/core/text/engine/utils.lua"))()
	local BINARY, LOG, PORT, LAUNCH = M.BINARY, M.LOG, M.PORT, M.LAUNCH
	local state = { calls = {}, tasks = {}, errors = {}, retries = 0, pull_calls = 0,
		operation = {}, live = true, notices = {} }
	local modules, cache = {}, {}
	local logger = { today_log_path = function() return LOG end,
		error = function(_, _, ...) state.errors[#state.errors + 1] = table.pack(...) end }
	for _, name in ipairs({ "debug", "warn", "info", "success" }) do logger[name] = function() end end
	modules["core.logger.engine.logger"] = logger
	modules["core.text.engine.utils"] = text_utils
	modules["core.ui.engine.notifications"] = { notify = function() return true end }
	modules["core.i18n.engine.i18n"] = { get = function(key) return key end }
	modules["ai.engine.api.parser"], modules["ai.engine.settings.profiles"] = {}, {}
	modules["ai.engine.prediction.progressive_reveal"], modules["ai.engine.ollama.local_model_policy"] = {}, {}
	modules["ai.engine.api.common"] = { DEFAULT_DEDUPLICATION_ENABLED = true,
		get_retry_policy = function() return 1, 0, 0 end }
	modules["core.fs.adapters.json_codec"] = { encode = function() return "{}" end, decode = function() return {} end }
	-- The backend imports its stream file owner too; foreground restarts must
	-- never allocate inference payloads through that independent dependency.
	modules["core.fs.adapters.file_system"] = { create_secure_temp_file = function()
		error("Streaming payload allocation is not admitted by this foreground fixture")
	end }
	modules["core.network.adapters.http_client"] = { new = function()
		return { cancel = function() return true end, isActive = function() return false end,
			isSettled = function() return true end, onSettled = function(callback) callback(); return true end }
	end }
	modules["core.events.timer_scheduler"] = { after = function() error("No restart delay or detached timer is admitted") end }
	modules["ai.engine.ollama.endpoint"] = {
		read_port_override = function() return PORT end, get_default_port = function() return PORT end,
	}
	modules["ai.engine.ollama.binary"] = { resolve = function()
		if options.absent then return nil, "absent-binary" end
		return BINARY, nil, options.foreign and "path" or "native_managed"
	end }
	modules["ai.engine.ollama.server_command"] = { build = function(binary, log, port, kind, nonce)
		state.calls[#state.calls + 1] = { binary, log, port, kind, nonce }
		if options.refused then return nil, "guarded-unavailable" end
		return LAUNCH
	end }
	modules["ai.adapters.managed_ollama_pull"] = { handles = function()
		state.pull_calls = state.pull_calls + 1; return options.pull_supported
	end }
	modules["keyboard.adapters.karabiner.lease_helper"], modules["core.text.engine.json"] = {}, {}
	modules["core.process.adapters.shell_runner"] = { spawn = function(executable, arguments, done, streaming, environment, private, owned)
		local task = { executable = executable, arguments = arguments, streaming = streaming,
			environment = environment, private = private, owned = owned, attempted = false,
			settled = false, observers = {}, terminate_calls = 0 }
		function task.start()
			task.attempted = true
			if options.start then return options.start(task) end
			return true
		end
		function task.wasStartAttempted() return task.attempted end
		function task.isSettled() return task.settled end
		function task.terminate()
			task.terminate_calls = task.terminate_calls + 1
			if options.terminate then return options.terminate(task) end
			return true, "pending"
		end
		function task.onSettled(callback) task.observers[#task.observers + 1] = callback; return true end
		function task.emit(value) return streaming(task, value, "") end
		function task.complete(...)
			local status, stdout, stderr = ...
			if select("#", ...) == 0 then status, stdout, stderr = 0, "", "" end
			task.settled = true
			done(status, stdout, stderr)
			for _, callback in ipairs(task.observers) do callback() end
		end
		state.tasks[#state.tasks + 1] = task
		return task
	end }
	local environment = setmetatable({
		hs = { host = { uuid = function() return "01234567-89ab-cdef-0123-456789abcdef" end } },
		package = { loaded = {} },
	}, { __index = _G })
	local owned_paths = {
		["ai.engine.api.ollama"] = "macos/ai/engine/api/ollama.lua",
		["ai.engine.request_plan.token_budget"] = "common/ai/engine/request_plan/token_budget.lua",
		["ai.engine.request_plan.ports"] = "common/ai/engine/request_plan/ports.lua",
		["diagnostics._generated.adapter_errors"] = "common/diagnostics/_generated/adapter_errors.lua",
		["ai.adapters.managed_ollama_daemon"] = "macos/ai/adapters/managed_ollama_daemon.lua",
		["core.process.adapters.owned_program_runner"] = "macos/core/process/adapters/owned_program_runner.lua",
		["_generated.registry_limits"] = "macos/_generated/registry_limits.lua",
		["core.lifecycle.engine.core.ollama_runtime_choice"] = "common/core/lifecycle/engine/core/ollama_runtime_choice.lua",
		["core.lifecycle.engine.core.managed_ollama_daemon_receipt"] = "common/core/lifecycle/engine/core/managed_ollama_daemon_receipt.lua",
		["core.lifecycle.engine.core.managed_ollama_daemon_lifecycle"] = "common/core/lifecycle/engine/core/managed_ollama_daemon_lifecycle.lua",
	}
	function environment.require(name)
		if modules[name] then return modules[name] end
		if cache[name] then return cache[name] end
		local relative = assert(owned_paths[name], "Unexpected restart receiving dependency: " .. name)
		local value = assert(loadfile(root .. "/" .. path_ids["ergoptia"] .. "/src/" .. relative, "t", environment))()
		cache[name] = value
		return value
	end
	state.api = environment.require("ai.engine.api.ollama")
	-- The extracted body reads the manager's module-level `Errors` upvalue (the
	-- closed adapter error ids); provide the same real module it requires.
	local manager_environment = setmetatable({
		require = environment.require, operation = state.operation,
		Errors = environment.require("diagnostics._generated.adapter_errors"),
		owns_operation = function() return state.live end,
		retain_current_waiters = function() return true end,
		observe_command_settlement = function(handle) state.observed = handle; return true end,
		schedule_retry = function() state.retries = state.retries + 1; return true end,
		notify_start_failure = function(key) state.notices[#state.notices + 1] = key; return true end,
		settle_operation = function(value, reason)
			state.live = false; state.result, state.reason = value, reason; return true
		end,
	}, { __index = _G })
	state.restart = assert(load("return function()\n" .. body .. "\nend", path .. "#foreground-restart", "t", manager_environment))()
	return state
end

return M

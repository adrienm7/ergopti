--- tests/support/ai/engine/backends/runtime_selection_install_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for test_ai_runtime_selection_install
--- DESCRIPTION:
--- Prelude shared by the test_ai_runtime_selection_install_* test files: their modules, default
--- state and scenario fixture. Each test file loads it fresh, so no state
--- leaks from one file to the next.
--- ==============================================================================

-- The application folder names, from the generated app_dirs table.
local APP_FOLDER = require("core.fs._generated.app_dirs").macos.folder_name
local helpers = require("tests.helpers")

local HOME = "/Users/fixture"
local PATH_DIR = "/fixture/path/bin"
local MANAGED_DIR = HOME .. "/Library/Application Support/" .. APP_FOLDER .. "/ollama"
local MANAGED_BIN = MANAGED_DIR .. "/ollama"
local NATIVE_DIR = HOME .. "/Library/Application Support/" .. APP_FOLDER .. "/ollama-native-http"
local NATIVE_BIN = NATIVE_DIR .. "/ollama"
local MLX_VENV = HOME .. "/Library/Application Support/" .. APP_FOLDER .. "/mlx-venv"

local CANDIDATES = {
	{ path = "/Applications/Ollama.app/Contents/Resources/ollama", source = "app" },
	{ path = HOME .. "/Applications/Ollama.app/Contents/Resources/ollama", source = "user_app" },
	{ path = "/opt/homebrew/bin/ollama", source = "homebrew" },
	{ path = "/usr/local/bin/ollama", source = "homebrew" },
	{ path = MANAGED_BIN, source = "managed" },
	{ path = PATH_DIR .. "/ollama", source = "path" },
}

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

--- Runs a callback with a fixed HOME, PATH and launcher environment.
local function with_environment(env, callback)
	local original = os.getenv
	os.getenv = function(name)
		if env[name] ~= nil then
			if env[name] == false then return nil end
			return env[name]
		end
		return original(name)
	end
	local ok, err = xpcall(callback, debug.traceback)
	os.getenv = original
	if not ok then error(err, 0) end
end

local DEFAULT_ENV = {
	HOME = HOME,
	PATH = PATH_DIR,
	ERGOPTI_CONFIG_DIR = "/Applications/Ergoptia.app/Contents/Resources/apps",
	ERGOPTI_OLLAMA_BIN = false,
}

--- Fake filesystem: executables answer the resolver's stat, absent paths
--- answer nothing, a path holding a known file is a folder, and every other
--- mode query (scripts, roots) exists. Nothing is a link, so lstat answers
--- what stat answers, as on a real Mac without links.
local function fake_fs(state)
	local function attributes(path, attribute)
		if state.bundled_files[path] then
			if attribute == "mode" then return "file" end
			return { mode = "file", permissions = "rw-r--r--" }
		end
		for file in pairs(state.files) do
			if file:sub(1, #path + 1) == path .. "/" then
				if attribute == "mode" then return "directory" end
				return { mode = "directory", permissions = "rwxr-xr-x" }
			end
		end
		if state.executables[path] then
			if attribute == "mode" then return "file" end
			return { mode = "file", permissions = "rwxr-xr-x" }
		end
		if state.files[path] then
			if attribute == "mode" then return "file" end
			return { mode = "file", permissions = "rw-r--r--" }
		end
		if state.absent[path] then return nil end
		if attribute == "mode" then return "file" end
		return nil
	end
	return { attributes = attributes, symlinkAttributes = attributes }
end

local function new_state()
	return {
		executables = {},
		files = {},
		bundled_files = { [helpers.driver_root() .. "ai/engine/network-retry.sh"] = true },
		absent = {
			[MLX_VENV .. "/bin/python"] = true,
			[MLX_VENV .. "/.last_sync_hash"] = true,
		},
		tasks = {},
	}
end

local function task_api(state)
	return {
		new = function(_, callback, stream, args)
			local task = { args = args, done = callback, stream = stream }
			function task:setStreamingCallback(callback) self.stream = callback; return true end
			function task:start() return self end
			function task:terminate() return self end
			state.tasks[#state.tasks + 1] = task
			return task
		end,
	}
end

local WINDOW_STUB = {
	is_active = function() return false end,
	show = function() end, set_step = function() end, set_detail = function() end,
	set_progress = function() end, set_error = function() end,
	append_log = function() end, hide = function() end,
	session_id = function() return 1 end,
}

--- Keeps the real API's five HTTP and daemon owners over literal transports.
--- The native case models receipt delivery; it does not qualify a native image.
local function load_api(state, daemon)
	daemon = daemon or { calls = 0 }
	state.daemon = daemon
	state.host = { uuid = function() return "00000000-0000-0000-0000-0000000a0062" end }
	state.http_clients = {}
	state.daemon_tasks = {}
	state.model_tasks = {}
	state.model_requirement_pending = false
	local nonce = "000000000000000000000000000a0062"
	state.daemon_frame = function(role)
		return "ERGOPTI_MANAGED_DAEMON_V1 " .. nonce .. " " .. role .. "\n"
	end
	package.loaded["ai.adapters.managed_ollama_hint"] = {
		get = function(directory, driver)
			helpers.assert_eq(directory, NATIVE_DIR)
			helpers.assert_eq(driver, helpers.driver_root():gsub("/+$", ""))
			if state.native_hint ~= true then return nil end
			return { candidate = NATIVE_BIN, budgets = { admission = 1, idle = 1, retirement = 1 } }
		end,
	}
	package.loaded["ai.engine.ollama.binary"] = nil
	helpers.load_with_stubs("ai.engine.ollama.binary", { fs = fake_fs(state) })
	package.loaded["core.network.adapters.http_client"] = { new = function()
		local client = { settled = true, cancel_calls = 0 }
		function client.isSettled() return client.settled end
		function client.isActive() return false end
		function client.cancel() client.cancel_calls = client.cancel_calls + 1; return client.settled == true end
		function client.get() error("selection fixture must not acquire an HTTP request") end
		function client.post() error("selection fixture must not acquire an HTTP request") end
		function client.onSettled(observer)
			if client.settled ~= true then return false end
			observer(); return true
		end
		state.http_clients[#state.http_clients + 1] = client
		return client
	end }
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(program, args, done, chunk, environment, private, owned)
		helpers.assert_eq(program, "/bin/sh")
		helpers.assert_eq(private, true)
		helpers.assert_eq(owned, true)
		local task = { settled = false, attempted = false, observers = {}, emitted = "" }
		function task.start() task.attempted = true; return true end
		function task.terminate() return true, task.settled and "settled" or "pending" end
		function task.isSettled() return task.settled end
		function task.wasStartAttempted() return task.attempted end
		function task.onSettled(observer)
			if task.settled then observer() else task.observers[#task.observers + 1] = observer end
			return true
		end
		function task.emit(bytes)
			task.emitted = task.emitted .. bytes
			return chunk(task, bytes, "")
		end
		function task.complete()
			if task.settled then return false end
			task.settled = true
			local status = task.emitted:find(state.daemon_frame("READY"), 1, true) and 0 or 78
			done(status, state.daemon_frame("RETIRED " .. status), "")
			local observers = task.observers; task.observers = {}
			for _, observer in ipairs(observers) do observer() end
			return true
		end
		state.daemon_tasks[#state.daemon_tasks + 1] = task
		return task
	end }
	package.loaded["ai.engine.ollama.server_command"] = { build = function(binary, _, _, kind, actual_nonce)
		helpers.assert_eq(binary, NATIVE_BIN)
		helpers.assert_eq(kind, "native_managed")
		helpers.assert_eq(actual_nonce, nonce)
		return "exec /fixture/native-runtime --caller-nonce '" .. nonce .. "' --owned-stdin"
	end }
	package.loaded["core.fs.adapters.json_codec"] = { encode = function() return "{}" end, decode = function() return {} end }
	package.loaded["ai.engine.api.parser"] = {}
	package.loaded["ai.engine.settings.profiles"] = {}
	package.loaded["ai.engine.prediction.progressive_reveal"] = {}
	package.loaded["ai.engine.prediction.engine"] = { on_ollama_daemon_exit = function() return true end }
	-- This selection fixture has no keyboard inference consumer.
	package.loaded["metrics.engine"] = {}
	package.loaded["ai.adapters.managed_ollama_daemon"] = nil
	package.loaded["ai.engine.api.ollama"] = nil
	local api = helpers.load_with_stubs("ai.engine.api.ollama", {
		fs = fake_fs(state), host = state.host,
	})
	local ensure_running = api.ensure_running
	api.ensure_running = function(...)
		daemon.calls = daemon.calls + 1
		return ensure_running(...)
	end
	state.model_manager = {
		migration_idle = function()
			return next(state.model_tasks) == nil and state.model_requirement_pending == false
		end,
	}
	package.loaded["ai.ui.menu.models.manager_ollama"] = state.model_manager
	state.api = api
	return api
end

--- Loads the real Ollama checker (and resolver) over the fake filesystem.
local function load_ollama_checker(state, daemon)
	package.loaded["updater.ui.download_window"] = state.window or WINDOW_STUB
	load_api(state, daemon)
	package.loaded["ai.engine.bootstrap.pty_process_group"] = {
		create = function() return "/tmp/fixture-pty.py" end,
		remove = function() return true end,
	}
	package.loaded["core.process.adapters.task_lifecycle"] = nil
	package.loaded["core.events.timer_scheduler"] = nil
	local checker = helpers.load_with_stubs("ai.engine.ollama.deps_checker", {
		fs = fake_fs(state),
		task = task_api(state),
		host = state.host,
	})
	helpers.assert_true(set_upvalue(checker.check_and_install_deps,
		"resolve_project_root", function() return "/repo" end))
	return checker
end

--- Loads the real MLX checker over the fake filesystem.
local function load_mlx_checker(state)
	-- A fresh checker must consume this fixture's filesystem, not a cached
	-- policy admission bound to the preceding fake native table.
	package.loaded["ai.engine.api.network_env"] = nil
	package.loaded["core.fs.adapters.file_system"] = nil
	package.loaded["updater.ui.download_window"] = state.window or WINDOW_STUB
	package.loaded["ai.engine.bootstrap.pty_process_group"] = {
		create = function() return "/tmp/fixture-pty.py" end,
		remove = function() return true end,
	}
	package.loaded["core.process.adapters.task_lifecycle"] = nil
	package.loaded["core.events.timer_scheduler"] = nil
	return helpers.load_with_stubs("ai.engine.local_servers.mlx_deps_checker", {
		fs = fake_fs(state),
		task = task_api(state),
	})
end

--- Starts the plain check over the app's own resolved runtime: the verifier
--- task every bootstrap stream and terminal goes through. The stock download
--- entry that tests once used is retired (owned-runtimes row "Ollama
--- installers (legacy)").
--- @param state table Fixture state.
--- @param checker table The loaded Ollama checker.
--- @param on_complete function|nil Terminal callback.
--- @return boolean accepted
local function start_verification(state, checker, on_complete)
	state.native_hint = true
	state.executables[NATIVE_BIN] = true
	return checker.check_and_install_deps(on_complete)
end

local STUBBED_MODULES = {
	"updater.ui.download_window", "ai.engine.ollama.binary", "ai.engine.api.ollama",
	"ai.engine.bootstrap.pty_process_group", "core.process.adapters.task_lifecycle",
	"core.events.timer_scheduler", "ai.engine.ollama.deps_checker",
	"ai.engine.local_servers.mlx_deps_checker", "core.ui.engine.dialog_util", "core.ui.engine.notifications",
	"ai.ui.menu.runtime_install_offer",
	"ai.engine.api.network_env", "core.fs.adapters.file_system",
	"ai.adapters.managed_ollama_hint", "ai.adapters.managed_ollama_daemon",
	"core.network.adapters.http_client", "core.process.adapters.shell_runner", "core.fs.adapters.json_codec",
	"ai.engine.ollama.server_command", "ai.engine.api.parser", "ai.engine.settings.profiles",
	"ai.engine.prediction.progressive_reveal", "ai.engine.prediction.engine",
	"ai.ui.menu.models.manager_ollama", "ai.engine.api.common",
	"ai.engine.ollama.endpoint", "core.fs.adapters.storage", "core.process.adapters.owned_program_runner",
	"keyboard.adapters.karabiner.lease_helper", "shortcuts.engine.script_control", "metrics.engine",
	"core.lifecycle.engine.core.ollama_runtime_choice", "core.lifecycle.engine.core.managed_ollama_daemon_lifecycle",
	"core.lifecycle.engine.core.managed_ollama_daemon_receipt", "ai.engine.ollama.local_model_policy",
}

local function scoped(callback)
	return function()
		helpers.with_stub_scope(STUBBED_MODULES, function()
			with_environment(DEFAULT_ENV, callback)
		end)
	end
end

return {
	CANDIDATES = CANDIDATES,
	DEFAULT_ENV = DEFAULT_ENV,
	HOME = HOME,
	MANAGED_BIN = MANAGED_BIN,
	MANAGED_DIR = MANAGED_DIR,
	MLX_VENV = MLX_VENV,
	NATIVE_BIN = NATIVE_BIN,
	NATIVE_DIR = NATIVE_DIR,
	PATH_DIR = PATH_DIR,
	STUBBED_MODULES = STUBBED_MODULES,
	WINDOW_STUB = WINDOW_STUB,
	fake_fs = fake_fs,
	load_api = load_api,
	load_mlx_checker = load_mlx_checker,
	load_ollama_checker = load_ollama_checker,
	new_state = new_state,
	scoped = scoped,
	set_upvalue = set_upvalue,
	start_verification = start_verification,
	task_api = task_api,
	with_environment = with_environment,
}

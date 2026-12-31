--- tests/unit/diagnostics/engine/test_cold_bootstrap_proof.lua

--- The cold MLX acceptance drives the real checker on a private home: a warm
--- home, a stock runtime or a foreign executable must be recorded as an error.
local helpers = require("tests.helpers")

local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/macos/launch/macos_cold_bootstrap.lua")
local STUBS = { "ai.adapters.python_interpreter", "ai.adapters.native_bootstrap_pty",
	"core.process.adapters.task_lifecycle", "ai.engine.local_servers.mlx_deps_checker", "updater.ui.download_window" }

local CONFIG = {
	driver = "/private/driver", shared = "/private/shared", home = "/private/home",
	venv = "/private/home/venv", uv_root = "/private/home/uv", result = "/private/result.json",
	helper = "/private/Ergopti", denied_runtime_paths = { "/private/stock-python" },
}

local function native(world)
	return {
		processInfo = { arch = world.arch or "arm64" },
		fs = {
			attributes = function(path) return world.existing[path] and {} or nil end,
			symlinkAttributes = function(path) return world.existing[path] and {} or nil end,
		},
		json = {
			read = function() return CONFIG end,
			write = function(value, path, pretty, replace)
				assert(path == CONFIG.result and pretty == true and replace == true)
				if world.write_refused then return false end
				world.published[#world.published + 1] = value
				return true
			end,
			decode = function(text) return world.documents[text] end,
		},
		task = { new = function(executable, done, stream, arguments)
			world.native_task = { executable = executable, done = done, stream = stream, arguments = arguments,
				pid = function() return 4321 end }
			return world.native_task
		end },
	}
end

local function handle_double(world)
	return {
		input = "request", executable = world.handle_executable or CONFIG.helper,
		arguments = { world.handle_flag or "--managed-pty-worker", "more" },
		settle = function(code)
			world.settled_with = code
			world.existing["/private/receipt"] = world.receipt_stays
			return world.retired ~= false
		end,
	}
end

local function modules(world)
	package.loaded["ai.adapters.python_interpreter"] = {
		resolve = function() return world.selected, { kind = world.kind or "python_missing" } end,
		native_candidates = function() return world.candidates or {} end,
	}
	package.loaded["ai.adapters.native_bootstrap_pty"] = {
		prepare = function() return world.handle, world.ready ~= false end,
	}
	package.loaded["core.process.adapters.task_lifecycle"] = {
		start = function(_, label) world.label = label; return world.started ~= false end,
	}
	package.loaded["ai.engine.local_servers.mlx_deps_checker"] = {
		install_for_selection = function(done)
			world.finish = done
			return world.accepted ~= false
		end,
		get_state = function() return "installed" end,
		runtime_installed = function() return true end,
	}
end

local function run(overrides, callback)
	helpers.with_stub_scope(STUBS, function()
		local world = { existing = {}, published = {}, documents = {
			request = { source_path = CONFIG.driver .. "/ai/engine/ensure-mlx-deps.sh", source_sha256 = "abc",
				nonce = "n-1", receipt_path = "/private/receipt" },
			receipt_bytes = { status = "done" },
		} }
		world.handle = handle_double(world)
		for key, value in pairs(overrides) do world[key] = value end
		local previous_hs, open, previous_path = rawget(_G, "hs"), io.open, package.path
		local previous_owner = rawget(_G, "ergopti_cold_bootstrap_owner")
		_G.hs = native(world)
		modules(world)
		io.open = function(path, mode)
			if path:sub(1, 9) == "/private/" then
				assert(mode == "rb", "the runtime refuses any other mode for these reads")
			end
			if path == "/private/stock-python" then
				if not world.stock_readable then return nil end
				return { close = function() world.stock_closed = true; return true end }
			end
			if path == "/private/receipt" then
				return { read = function(_, limit) world.limit = limit; return "receipt_bytes" end,
					close = function() world.receipt_closed = true; return true end }
			end
			return open(path, mode)
		end
		local env = setmetatable({ os = { getenv = function(name)
			if name == "HOME" then return world.home or CONFIG.home end
			if name == "ERGOPTI_COLD_BOOTSTRAP_CONFIG" then return "/private/config.json" end
		end } }, { __index = _G })
		local ok, failure = xpcall(function()
			assert(loadfile(FIXTURE, "t", env))()
			world.path = package.path
			callback(world)
		end, debug.traceback)
		io.open, package.path, _G.hs = open, previous_path, previous_hs
		_G.ergopti_cold_bootstrap_owner = previous_owner
		assert(ok, failure)
	end)
end

local function error_of(world)
	return world.published[#world.published] and world.published[#world.published].error or ""
end

local function refused(overrides, fragment)
	run(overrides, function(world)
		helpers.assert_eq(#world.published, 1, fragment)
		helpers.assert_true(error_of(world):find(fragment, 1, true) ~= nil, error_of(world))
		helpers.assert_eq(world.published[1].success, nil)
	end)
end

--- Plays the checker: prepare the native source, start the task, settle it.
local function drive(world, arguments, executable)
	local Pty = package.loaded["ai.adapters.native_bootstrap_pty"]
	local Lifecycle = package.loaded["core.process.adapters.task_lifecycle"]
	local handle, ready = Pty.prepare("request")
	local task = hs.task.new(executable or CONFIG.helper, "done", "stream", arguments or { "--managed-pty-worker" })
	local started = Lifecycle.start(task, "mlx")
	return handle, ready, task, started
end

helpers.describe("cold MLX acceptance admission", function()
	helpers.it("installs from a cold home and publishes what it observed", function()
		run({}, function(world)
			helpers.assert_eq(#world.published, 0)
			local packaged = CONFIG.driver .. "/?.lua;" .. CONFIG.driver .. "/?/init.lua;"
				.. CONFIG.shared .. "/?.lua;" .. CONFIG.shared .. "/?/init.lua;"
			helpers.assert_eq(world.path:sub(1, #packaged), packaged)
			local handle, ready, task, started = drive(world)
			helpers.assert_true(ready and started)
			helpers.assert_eq(handle, world.handle)
			helpers.assert_eq(task, world.native_task)
			helpers.assert_eq(world.label, "mlx")
			helpers.assert_eq(handle.settle(0), true)
			world.finish(true)
			local result = world.published[1]
			helpers.assert_eq(result.version, 1)
			helpers.assert_eq(result.runtime, "native Hammerspoon")
			helpers.assert_eq(result.tasks, 1)
			helpers.assert_eq(result.native_python_candidates_count, 0)
			helpers.assert_eq(result.absent_python_selected, true)
			helpers.assert_eq(result.python_state, "python_missing")
			helpers.assert_eq(result.python_resolver, "unmodified production resolver")
			helpers.assert_eq(result.denied_runtime_paths, CONFIG.denied_runtime_paths)
			helpers.assert_eq(result.native_cli, world.handle.arguments)
			helpers.assert_eq({ result.source_sha256, result.nonce, result.receipt_path }, { "abc", "n-1", "/private/receipt" })
			helpers.assert_eq(result.physical_receipt, { status = "done" })
			helpers.assert_eq(result.worker_status, 0)
			helpers.assert_eq(result.worker_pid, 4321)
			helpers.assert_eq(result.receipt_retired, true)
			helpers.assert_eq(result.receipt_removed, true)
			helpers.assert_eq(result.success, true)
			helpers.assert_eq(result.state, "installed")
			helpers.assert_eq(result.runtime_installed, true)
			helpers.assert_eq(result.error, nil)
			helpers.assert_eq(result.ui_failure, nil)
			helpers.assert_eq({ world.limit, world.receipt_closed, world.settled_with }, { 4097, true, 0 })
			helpers.assert_true(_G.ergopti_cold_bootstrap_owner.task == world.native_task)
		end)
	end)

	helpers.it("records a worker that failed, kept its receipt or did not retire", function()
		run({ retired = false, receipt_stays = true, started = false }, function(world)
			local handle = drive(world)
			helpers.assert_eq(handle.settle(3), false)
			world.finish("yes")
			local result = world.published[1]
			helpers.assert_eq(result.success, false)
			helpers.assert_eq(result.receipt_retired, false)
			helpers.assert_eq(result.receipt_removed, false)
			helpers.assert_eq(result.worker_status, 3)
			helpers.assert_eq(result.worker_pid, nil)
		end)
	end)

	helpers.it("refuses a home that is not cold", function()
		refused({ arch = "x86_64" }, "requires native arm64")
		refused({ home = "/Users/someone" }, "assertion failed")
		refused({ existing = { [CONFIG.venv] = true } }, "Cold venv already exists")
		refused({ existing = { [CONFIG.uv_root] = true } }, "Cold uv cache already exists")
		refused({ stock_readable = true }, "allowed a stock runtime read")
		refused({ selected = "/usr/bin/python3" }, "Production resolver is not cold")
		refused({ kind = "python_ready" }, "Production resolver is not cold")
		refused({ candidates = { "/usr/bin/python3" } }, "found a stock native Python")
		refused({ accepted = false }, "Cold selection refused")
	end)

	helpers.it("closes the stock runtime it could read before refusing", function()
		run({ stock_readable = true }, function(world)
			helpers.assert_eq(world.stock_closed, true)
		end)
	end)

	helpers.it("records a late publication refusal", function()
		run({ write_refused = true }, function(world)
			drive(world)
			helpers.assert_eq(pcall(world.finish, true), false)
		end)
	end)
end)

helpers.describe("cold MLX acceptance native ownership", function()
	local function rejects(overrides, action, fragment)
		run(overrides, function(world)
			local ok, detail = pcall(action, world)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find(fragment, 1, true) ~= nil, tostring(detail))
			helpers.assert_eq(world.published, {})
		end)
	end

	helpers.it("refuses a source admission that is not the packaged checker", function()
		rejects({ ready = false }, drive, "source admission refused")
		rejects({ handle = false }, function(world)
			world.handle = nil
			drive(world)
		end, "source admission refused")
		rejects({}, function(world)
			world.documents.request.source_path = "/private/other.sh"
			drive(world)
		end, "assertion failed")
		rejects({ handle_executable = "/usr/bin/python3" }, function(world)
			world.handle = handle_double(world)
			drive(world)
		end, "assertion failed")
		rejects({ handle_flag = "--other" }, function(world)
			world.handle = handle_double(world)
			drive(world)
		end, "assertion failed")
	end)

	helpers.it("refuses a task that is not the native PTY worker", function()
		rejects({}, function(world) drive(world, nil, "/usr/bin/python3") end, "unexpected native executable")
		rejects({}, function(world) drive(world, { "script.py" }) end, "selected a Python PTY")
	end)

	helpers.it("reports the window the checker showed", function()
		run({}, function(world)
			local Window = package.loaded["updater.ui.download_window"]
			helpers.assert_eq(Window.is_active(), false)
			helpers.assert_eq(Window.session_id(), 0)
			helpers.assert_eq(Window.show(), true)
			helpers.assert_eq({ Window.is_active(), Window.session_id() }, { true, 1 })
			helpers.assert_eq(Window.hide(), true)
			helpers.assert_eq(Window.is_active(), false)
			Window.append_log(); Window.set_detail(); Window.set_step(); Window.set_progress()
			Window.set_error()
			drive(world)
			world.finish(true)
			helpers.assert_eq(world.published[1].ui_failure, true)
		end)
	end)
end)

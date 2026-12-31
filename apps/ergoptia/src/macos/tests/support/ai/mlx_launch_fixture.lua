--- tests/support/ai/mlx_launch_fixture.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Launch Fixture
--- DESCRIPTION:
--- Runs the real MLX dependency checker, its pause controller, its output
--- framer and its diagnosis over recorded ports: progress window, native task,
--- native timers, wrapper file, network prelude and native PTY. Every effect
--- that reaches a port is appended to one ordered journal, so a scenario can
--- say what happened, in which order, and what no longer happened after a
--- pause. A hook per effect lets a scenario pause or change ownership exactly
--- inside that native call, which is where reentrancy really comes from.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local CHECKER = "ai.engine.local_servers.mlx_deps_checker"
local SUPPORT = require("core.fs._generated.app_dirs").macos.support_relative

M.HOME = "/Users/fixture"
M.VENV = M.HOME .. "/" .. SUPPORT .. "/mlx-venv"
-- The space and the apostrophe prove that every path is quoted for the shell.
M.ROOT = "/Volumes/It's mine/driver"
M.SCRIPT = M.ROOT .. "/ai/engine/ensure-mlx-deps.sh"
M.WRAPPER = "/tmp/fixture wrapper.py"
-- The first line of a script that has real work to do.
M.MARKER = "VENV_SYNC_RAN\n"
M.IMPORT_CAUSE = { kind = "import_failed", line = "No module named mlx_lm", exit_code = 1, repairable = true }
M.PRELUDE = "export ROUTE=direct; "
M.HOMEBREW_PYTHON = "/opt/homebrew/bin/python3"
M.LAUNCHER = "/Applications/Fixture.app/Contents/MacOS/launcher"

local OWNED = {
	"core.logger.engine.logger", "core.i18n.engine.i18n", "core.fs.engine.paths",
	"core.timing.engine.timings", "core.events.timer_scheduler", "core.process.adapters.task_lifecycle",
	"core.fs.adapters.file_system",
	"updater.ui.download_window", "ai.adapters.python_interpreter", "ai.adapters.native_bootstrap_pty",
	"ai.engine.bootstrap.dependency_bootstrap_pause_owner", "ai.engine.bootstrap.pty_process_group",
	"ai.engine.api.common", "ai.engine.api.network_env", "ai.engine.api.opaque_network_admission",
	"ai.engine.api.backend_detector", "ai.engine.local_servers.mlx_bootstrap_diagnosis", CHECKER,
}





-- ====================================
-- ====================================
-- ======= 1/ Recorded Ports ==========
-- ====================================
-- ====================================

--- Records one effect, then runs the scenario's hook for it.
--- @param world table
--- @param name string Effect name.
--- @param detail any Argument shown after the name, nil for none.
local function effect(world, name, detail)
	world.journal[#world.journal + 1] = detail == nil and name or (name .. ":" .. tostring(detail))
	local hook = world.on[name]
	if hook then hook(detail) end
end

--- Progress window double: one shared surface with a session per show().
--- @param world table
--- @return table window
local function window_port(world)
	local window = {
		is_active = function()
			if world.on.is_active then world.on.is_active() end
			return world.window.active
		end,
		session_id = function()
			if world.on.session_id then world.on.session_id() end
			return world.window.session
		end,
		show = function(opts)
			world.window.active = true
			world.window.session = world.window.session + 1
			world.shown[#world.shown + 1] = opts
			effect(world, "show", opts.subtitle)
		end,
		hide = function()
			world.window.active = false
			effect(world, "hide")
		end,
	}
	for _, name in ipairs({ "set_step", "set_detail", "set_progress", "set_error", "append_log" }) do
		window[name] = function(value) effect(world, name, value) end
	end
	return window
end

--- hs.task double: the scenario streams and finishes each recorded task.
--- @param world table
--- @return table task_api
local function task_port(world)
	return {
		new = function(executable, completion, stream, args)
			if world.refuse_task then return nil end
			local task = { executable = executable, args = args, terminations = 0 }
			function task:start()
				effect(world, "task.start")
				if world.start_result == "refused" then return false end
				return self
			end
			function task:terminate()
				self.terminations = self.terminations + 1
				effect(world, "task.terminate")
				if world.refuse_terminate then return false end
				return self
			end
			function task.emit(stdout, stderr) return stream(task, stdout, stderr) end
			function task.finish(code, stdout, stderr) return completion(code, stdout, stderr) end
			world.tasks[#world.tasks + 1] = task
			if world.on["task.new"] then world.on["task.new"](task) end
			return task
		end,
	}
end

--- hs.timer double: a timer fires only when the scenario says so.
--- @param world table
--- @return table timer_api
local function timer_port(world)
	return {
		new = function(delay, callback)
			local timer = { delay = delay, live = false }
			function timer:start()
				self.live = true
				if world.on["timer.start"] then world.on["timer.start"](self) end
				if world.refuse_timer then return false end
				return self
			end
			function timer:stop()
				if world.refuse_timer_stop then return false end
				self.live = false
				return self
			end
			function timer:running() return self.live end
			function timer:fire() if self.live then callback() end end
			world.timers[#world.timers + 1] = timer
			return timer
		end,
	}
end

--- Interpreter edges of an Apple silicon Mac holding the given native Pythons.
--- @param world table
--- @return table deps
local function interpreter_edges(world)
	local universal = "\202\254\186\190" .. "\0\0\0\2"
		.. "\1\0\0\7" .. string.rep("\0", 16) .. "\1\0\0\12" .. string.rep("\0", 16)
	return {
		read_head = function(path) return world.pythons[path] and universal or nil end,
		realpath = function(path) return path end,
		getenv = function() return nil end,
		select_link_target = function() return nil end,
		process_arch = function() return world.process_arch end,
	}
end

--- One native PTY operation: its receipt settles when the scenario allows it.
--- @param world table
--- @return table handle
local function native_handle(world)
	local handle = { executable = M.LAUNCHER, arguments = { "--managed-pty-worker", "budget" }, settled_with = {} }
	function handle.rollback()
		effect(world, "native.rollback")
		return world.native.rollback
	end
	function handle.bind_input(task)
		handle.bound = task
		return world.native.bind
	end
	function handle.mark_start_attempted()
		effect(world, "native.mark")
		return world.native.mark
	end
	function handle.settle(status)
		handle.settled_with[#handle.settled_with + 1] = status
		return world.native.settle
	end
	return handle
end





-- ====================================
-- ====================================
-- ======= 2/ World ===================
-- ====================================
-- ====================================

--- Publishes the runtime a finished installer leaves on disk.
--- @param world table
function M.install_files(world)
	world.files[M.VENV .. "/bin/python"] = "file"
	world.files[M.VENV .. "/.last_sync_hash"] = "file"
	world.pythons[M.VENV .. "/bin/python"] = true
end

--- Provides the timing registry, the logger and the shared data files.
--- @param world table
local function provide_shared_ports(world)
	-- The real registry, read once: parsing it again per world is most of the cost.
	helpers.provide_timings()
	local logger, lines = LogFixture.new()
	logger.today_log_path = function() return "/logs/today.log" end
	world.logs = lines
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.fs.adapters.file_system"] = {
		-- The refusal contract is read from the real shared data.
		read = function(path)
			local file = assert(io.open(path, "rb"))
			local text = file:read("*a")
			file:close()
			return text
		end,
	}
end

--- Provides the ports a launch asks, each recorded in the journal.
--- @param world table
local function provide_launch_ports(world)
	package.loaded["updater.ui.download_window"] = window_port(world)
	package.loaded["ai.engine.bootstrap.pty_process_group"] = {
		create = function(label)
			effect(world, "wrapper.create", label)
			if world.wrapper == nil then return nil, "disk refused" end
			return world.wrapper
		end,
		remove = function(path) effect(world, "wrapper.remove", path); return true end,
	}
	package.loaded["ai.engine.api.network_env"] = {
		bootstrap_prelude = function(tag, python)
			world.preludes[#world.preludes + 1] = { tag = tag, python = python }
			if world.on.prelude then world.on.prelude() end
			if type(world.prelude) ~= "string" or world.prelude == "" then return world.prelude, "route refused" end
			return world.prelude
		end,
	}
	package.loaded["ai.adapters.native_bootstrap_pty"] = {
		prepare = function(source, environment, timeout_ms)
			world.native_calls[#world.native_calls + 1] = {
				source = source, environment = environment, timeout_ms = timeout_ms,
			}
			local handle = world.native.handle and native_handle(world) or nil
			world.native_handles[#world.native_handles + 1] = handle
			if world.on["native.prepare"] then world.on["native.prepare"]() end
			return handle, world.native.ready
		end,
	}
end

--- Loads the checker over the ports and registers its pause owner.
--- @param world table
--- @param opts table See new_world().
local function load_checker(world, opts)
	local function mode_of(path) return world.links[path] or world.files[path] end
	local function attributes(path, name)
		local mode = mode_of(path)
		if name == "mode" then return mode end
		return mode and { mode = mode } or nil
	end
	world.checker = helpers.load_with_stubs(CHECKER, {
		fs = { attributes = attributes, symlinkAttributes = attributes },
		task = task_port(world),
		timer = timer_port(world),
		execute = function(command)
			if command:find("sw_vers", 1, true) then return "15.1\n", true end
			return "arm64\n", true
		end,
	})
	package.loaded["ai.adapters.python_interpreter"]._set_deps(interpreter_edges(world))
	package.loaded["core.fs.engine.paths"].find_from_configdir = function()
		if world.on["script.find"] then world.on["script.find"]() end
		return opts.script or M.SCRIPT
	end
	-- The diagnosis asks i18n per call: show each key with its arguments.
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key) return key end,
		format = function(key, ...)
			local args = table.pack(...)
			for index = 1, args.n do args[index] = tostring(args[index]) end
			return key .. "(" .. table.concat(args, ", ") .. ")"
		end,
	}

	assert(world.checker.configure_pause_owner({
		is_paused = function()
			if world.on.admission then world.on.admission() end
			return world.paused
		end,
		is_pause_transition_pending = function() return world.transition end,
		get_pause_epoch = function() return world.epoch end,
		register_pause_owner = function(_, owner) world.owner = owner; return true end,
	}))
end

--- Adds the user's actions: select, pause, publish the pause, resume.
--- @param world table
local function add_controls(world)
	--- Selects MLX and records the completion results.
	function world.select(select_opts)
		return world.checker.install_for_selection(function(ok)
			effect(world, "callback", ok)
			world.results[#world.results + 1] = ok
		end, select_opts)
	end
	--- Starts a user pause: admission closes, then the owner is asked to settle.
	function world.pause()
		world.epoch = world.epoch + 1
		world.transition = true
		return world.owner.pause()
	end
	--- Publishes the pause that pause() started.
	function world.publish_pause()
		world.paused, world.transition = true, false
	end
	--- Resumes and runs the staged replay.
	function world.resume()
		world.epoch = world.epoch + 1
		world.transition = true
		local accepted = world.owner.resume()
		world.paused, world.transition = false, false
		world.timers[#world.timers]:fire()
		return accepted
	end
end

--- Adds the readers of the journal and of the log.
--- @param world table
local function add_readers(world)
	--- Forgets the journal so a scenario reads only what follows.
	function world.clear() world.journal = {} end
	--- Lines logged at one level.
	function world.logged(level)
		local lines = {}
		for _, line in ipairs(world.logs) do
			if line.level == level then lines[#lines + 1] = line.text end
		end
		return lines
	end
	--- Whether one exact line was logged at one level under the checker's tag.
	function world.traced(level, text)
		for _, line in ipairs(world.logs) do
			if line.level == level and line.tag == "mlx_deps" and line.text == text then return true end
		end
		return false
	end
	--- Counts journal entries by effect name.
	function world.count(name)
		local total = 0
		for _, entry in ipairs(world.journal) do
			if entry == name or entry:sub(1, #name + 1) == name .. ":" then total = total + 1 end
		end
		return total
	end
end

--- Loads the checker over a new recorded world.
--- @param opts table|nil { installed = boolean, pythons = { [path] = true }, script = string }
--- @return table world
local function new_world(opts)
	opts = opts or {}
	local world = {
		journal = {}, shown = {}, tasks = {}, timers = {}, results = {},
		preludes = {}, native_calls = {}, native_handles = {}, on = {},
		window = { active = false, session = 0 },
		pythons = opts.pythons or { [helpers.HEALTHY_PYTHON] = true, [M.HOMEBREW_PYTHON] = true },
		process_arch = "arm64",
		prelude = M.PRELUDE,
		wrapper = M.WRAPPER,
		native = { ready = true, handle = true, rollback = true, bind = true, mark = true, settle = true },
		files = {}, links = {},
		epoch = 0, transition = false, paused = false,
	}
	if opts.installed then M.install_files(world) end
	provide_shared_ports(world)
	provide_launch_ports(world)
	load_checker(world, opts)
	add_controls(world)
	add_readers(world)
	return world
end




-- ====================================
-- ====================================
-- ======= 3/ Common Steps ============
-- ====================================
-- ====================================

--- Runs one install that fails.
--- @param world table
function M.fail_install(world)
	helpers.assert_true(world.select())
	world.tasks[#world.tasks].finish(1, "", "broken\n")
end

--- Leaves the window of a failed attempt on screen, still the checker's own.
--- @param world table
function M.fail_with_window(world)
	M.fail_install(world)
	helpers.assert_true(world.window.active)
	world.clear()
	world.results = {}
end

--- Starts an installer whose first line proves a real synchronisation.
--- @param world table
--- @return table task
function M.start_real_sync(world)
	helpers.assert_true(world.select())
	world.tasks[1].emit(M.MARKER)
	helpers.assert_eq(world.window.session, 1, "the real synchronisation shows the window")
	world.clear()
	return world.tasks[1]
end

--- Retries in the window a failed attempt left on screen.
--- @param world table
--- @return table task
function M.retry_after_failure(world)
	M.fail_with_window(world)
	helpers.assert_true(world.select())
	world.clear()
	return world.tasks[2]
end

--- Lets a refused timer stop succeed and settles its retained handle.
--- @param world table
function M.settle_timers(world)
	world.refuse_timer_stop = false
	helpers.assert_true(require("core.events.timer_scheduler").retryCleanup())
end

--- An os.remove answer: the file is gone.
function M.removed() return true end

--- Runs a callback with os.remove answered by the scenario.
--- @param remove function
--- @param callback function
--- @return table paths Every path asked for.
function M.with_remove(remove, callback)
	local original, paths = os.remove, {}
	os.remove = function(path) paths[#paths + 1] = path; return remove(path) end
	local ok, err = xpcall(callback, debug.traceback)
	os.remove = original
	if not ok then error(err, 0) end
	return paths
end





-- ====================================
-- ====================================
-- ======= 4/ Scenario Runner =========
-- ====================================
-- ====================================

--- Runs one scenario with a new world, the launcher's environment and every
--- module and global it touches restored afterwards.
--- @param opts table|nil See new_world().
--- @param scenario function Receives the world.
--- @return function test
function M.scenario(opts, scenario)
	return function()
		helpers.with_stub_scope(OWNED, function()
			local original = os.getenv
			os.getenv = function(name)
				if name == "HOME" then return M.HOME end
				if name == "ERGOPTI_CONFIG_DIR" then return "/Applications/Fixture.app/Contents/Resources/apps" end
				return original(name)
			end
			local ok, err = xpcall(function() scenario(new_world(opts)) end, debug.traceback)
			os.getenv = original
			if not ok then error(err, 0) end
		end)
	end
end

return M

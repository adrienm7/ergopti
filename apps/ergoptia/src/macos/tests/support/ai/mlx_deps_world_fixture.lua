--- tests/support/ai/mlx_deps_world_fixture.lua

--- ==============================================================================
--- MODULE: MLX Dependency Checker World
--- DESCRIPTION:
--- Runs the real MLX dependency checker, pause owner, timer slots, timer
--- scheduler, task lifecycle and diagnosis over recorded native doubles: a file
--- table, native tasks and timers the test fires by hand, the shared progress
--- window and the ScriptControl facade.
---
--- FEATURES & RATIONALE:
--- 1. One event list: window accesses, native timers and native tasks append to
---    world.events in the order they happen, so a test can state what a pause
---    that lands between two of them leaves undone.
--- 2. Admission reads are numbered: world.pause_after(n) publishes a pause right
---    after the n-th read, the narrowest race a reentrant callback can produce.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local M = {}

M.HOME = "/Users/fixture"
M.VENV = M.HOME .. "/" .. require("core.fs._generated.app_dirs").macos.support_relative .. "/mlx-venv"
M.PYTHON = M.VENV .. "/bin/python"
M.FINGERPRINT = M.VENV .. "/.last_sync_hash"
local PTY_WRAPPER = "/tmp/fixture-pty-wrapper.py"
local PRELUDE = "admit_network; "
local CONFIG_DIR = "/Applications/Launcher.app/Contents/Resources/apps"

local PAUSE_OWNER_TAG = "llm.dependency_bootstrap_pause_owner"
local CHECKER = "ai.engine.local_servers.mlx_deps_checker"

local OWNED = {
	"core.logger.engine.logger", "core.i18n.engine.i18n", "core.fs.engine.paths",
	"core.process.adapters.task_lifecycle", "core.events.timer_scheduler", "core.text.engine.utils_core",
	"updater.ui.download_window", "ai.engine.bootstrap.pty_process_group",
	"ai.engine.bootstrap.dependency_bootstrap_pause_owner", "ai.engine.api.common",
	"ai.engine.api.backend_detector", "ai.engine.local_servers.mlx_bootstrap_diagnosis", CHECKER,
	"ai.adapters.python_interpreter", "ai.engine.api.network_env", "ai.engine.api.opaque_network_admission",
	"ai.adapters.native_bootstrap_pty", "core.fs.adapters.file_system",
}

-- Every method the checker reaches on the real updater.ui.download_window.
local WINDOW_WRITES = { "show", "hide", "set_step", "set_detail", "set_progress", "append_log", "set_error" }





-- ======================================
-- ======================================
-- ======= 1/ Recorded Boundaries =======
-- ======================================
-- ======================================

--- Builds the logger double. The real wrapper names each callback in the record
--- of its error, so the label a port passes is part of what is observed.
--- @param world table
--- @return table logger
local function recording_logger(world)
	local logger, lines = LogFixture.new()
	world.logs = lines
	logger.callback = function(_, label, fn, ...)
		world.callback_labels[#world.callback_labels + 1] = label
		return xpcall(fn, debug.traceback, ...)
	end
	return logger
end

--- Builds the shared progress window double.
--- @param world table
--- @return table window
local function recording_window(world)
	local window = {}
	local function reached(name, value)
		world.events[#world.events + 1] = name
		local hook = world.window.on[name]
		if hook then hook(value) end
		if world.window.raises[name] then error("window refused " .. name) end
	end
	function window.is_active()
		local active = world.window.active
		reached("is_active")
		return active
	end
	function window.session_id()
		local session = world.window.session
		reached("session_id")
		return session
	end
	for _, name in ipairs(WINDOW_WRITES) do
		window[name] = function(value)
			world.window.writes[#world.window.writes + 1] = { name, value }
			reached(name, value)
			if name == "show" then
				world.window.active = true
				world.window.session = world.window.session + 1
			elseif name == "hide" then
				world.window.active = false
			end
			return true
		end
	end
	return window
end

--- Builds hs.timer: each timer is fired by the test.
--- @param world table
--- @return table timer_api
local function timer_api(world)
	return {
		new = function(delay, callback)
			local timer = { delay = delay, live = false }
			function timer:start()
				world.events[#world.events + 1] = "timer:start"
				self.live = true
				if world.on_timer_start then world.on_timer_start(self) end
				return world.timer_start ~= false and self
			end
			function timer:stop()
				if world.timer_stop == false then return false end
				self.live = false
				return self
			end
			function timer:running() return self.live end
			function timer.fire()
				assert(timer.live, "only a running timer can fire")
				callback()
			end
			world.timers[#world.timers + 1] = timer
			return timer
		end,
		secondsSinceEpoch = function() return 1000 end,
		absoluteTime = function() return 1000 end,
	}
end

--- Builds hs.task: the test streams and finishes each task.
--- @param world table
--- @return table task_api
local function task_api(world)
	return {
		new = function(executable, completion, stream, args)
			local task = { executable = executable, args = args, terminations = 0 }
			function task:start()
				world.events[#world.events + 1] = "task:start"
				if world.on_task_start then world.on_task_start(self) end
				return world.task_start ~= false and self
			end
			function task:terminate()
				self.terminations = self.terminations + 1
				if world.on_terminate then world.on_terminate(self) end
				return world.task_terminate ~= false and self
			end
			function task.emit(stdout, stderr) return stream(task, stdout, stderr) end
			function task.finish(code, stdout, stderr) return completion(code, stdout or "", stderr or "") end
			function task.command() return args[#args] end
			world.tasks[#world.tasks + 1] = task
			return task
		end,
	}
end

--- Builds the ScriptControl facade the checker registers with.
--- @param world table
--- @return table control
local function script_control(world)
	return {
		is_paused = function() return world.paused end,
		is_pause_transition_pending = function() return world.transition end,
		get_pause_epoch = function()
			local epoch = world.epoch
			world.reads = world.reads + 1
			if world.reads == world.pause_at then world.pause() end
			return epoch
		end,
		register_pause_owner = function(name, owner)
			world.owner_name, world.owner = name, owner
			return true
		end,
	}
end





-- ===============================
-- ===============================
-- ======= 2/ World Object =======
-- ===============================
-- ===============================

--- Adds what a test reads back from the world.
--- @param world table
--- @return table world
local function add_readers(world)
	--- Names what still happened after the last pause, in order.
	--- @return string events
	function world.since_pause()
		return table.concat(world.events, " ", world.before_pause + 1)
	end

	--- Names the texts one module logged at one level.
	--- @param level string
	--- @param tag string|nil Log tag, the checker's by default.
	--- @return table texts
	function world.logged(level, tag)
		local texts = {}
		for _, entry in ipairs(world.logs) do
			if entry.level == level and entry.tag == (tag or "mlx_deps") then texts[#texts + 1] = entry.text end
		end
		return texts
	end

	--- Returns the last created native task.
	function world.task() return world.tasks[#world.tasks] end

	--- Returns the running timers of one delay, in creation order.
	--- @param delay number
	--- @return table timers
	function world.running(delay)
		local found = {}
		for _, timer in ipairs(world.timers) do
			if timer.live and timer.delay == delay then found[#found + 1] = timer end
		end
		return found
	end

	return world
end

--- Creates the world and its scenario verbs.
--- @return table world
local function new_world()
	local world = {
		files = {}, links = {}, env = { HOME = M.HOME, ERGOPTI_CONFIG_DIR = CONFIG_DIR },
		events = {}, logs = {}, tasks = {}, timers = {}, callback_labels = {},
		window = { active = false, session = 0, writes = {}, on = {}, raises = {} },
		paused = false, transition = false, epoch = 0, reads = 0,
	}

	--- Marks the venv as a complete runtime.
	function world.install_runtime()
		world.files[M.PYTHON] = "file"
		world.files[M.FINGERPRINT] = "file"
	end

	--- Publishes PAUSED the way ScriptControl does: a new epoch, then the owner.
	--- @return boolean settled The owner's own verdict.
	function world.pause()
		world.pause_at = nil
		world.before_pause = #world.events
		world.epoch = world.epoch + 1
		world.paused = true
		world.pause_settled = world.owner.pause()
		return world.pause_settled
	end

	--- Publishes RESUMED and lets the stage timer run its replay.
	--- @param cut_after integer|nil Lands another pause after that read of the replay.
	--- @return boolean staged
	function world.resume(cut_after)
		world.epoch = world.epoch + 1
		world.paused = false
		local before = #world.timers
		local staged = world.owner.resume()
		if cut_after then world.pause_after(cut_after) end
		if #world.timers > before then world.timers[before + 1].fire() end
		return staged
	end

	--- Lands a pause right after the n-th admission read from now.
	--- @param count integer
	function world.pause_after(count)
		world.reads, world.pause_at = 0, count
	end

	--- Forgets what happened so far, so a test asserts one step only.
	function world.clear()
		world.events, world.window.writes = {}, {}
		for index = #world.logs, 1, -1 do world.logs[index] = nil end
	end

	return add_readers(world)
end

--- Installs the doubles the checker captures when it loads.
--- @param world table
local function install_modules(world)
	local window = recording_window(world)
	if world.no_session_support then window.session_id = nil end
	package.loaded["core.logger.engine.logger"] = recording_logger(world)
	package.loaded["updater.ui.download_window"] = window
	package.loaded["ai.engine.bootstrap.pty_process_group"] = {
		create = function() return PTY_WRAPPER, nil end,
		remove = function() return true end,
	}
	-- The real admission reads its policy files through the native stat.
	package.loaded["ai.engine.api.network_env"] = { bootstrap_prelude = function() return PRELUDE, nil end }
end

--- Builds hs.fs over the declared file table.
--- @param world table
--- @return table fs
local function file_table(world)
	local function mode_of(path, attribute)
		assert(attribute == "mode", "the checker probes modes only")
		if world.unreadable == path then error("probe refused") end
		if world.files[path] ~= nil then return world.files[path] or nil end
		-- The driver tree exists; every venv and the user's own tree is what a
		-- test declares.
		if path:find("/Users/", 1, true) == 1 or path:find("/.venv", 1, true) then return nil end
		return "file"
	end
	return {
		attributes = mode_of,
		symlinkAttributes = function(path, attribute)
			local mode = mode_of(path, attribute)
			return world.links[path] and "link" or mode
		end,
	}
end

--- Loads the real checker over the installed doubles and registers its owner.
--- @param world table
--- @return table checker
local function load_checker(world)
	local checker = helpers.load_with_stubs(CHECKER, {
		fs = file_table(world), timer = timer_api(world), task = task_api(world),
	})
	-- The placeholder of a real locale is replaced by its value; a key has
	-- none, so the double appends the values it was given.
	package.loaded["core.i18n.engine.i18n"].format = function(key, ...)
		return key .. "(" .. table.concat({ ... }, "; ") .. ")"
	end
	helpers.assert_true(checker.configure_pause_owner(script_control(world)))
	world.clear()
	return checker
end

--- Runs one scenario with every double installed, then restores the caches.
--- @param prepare function|nil Edits the world before the checker loads.
--- @param scenario function Receives world and checker.
--- @return function test
function M.scoped(prepare, scenario)
	if scenario == nil then prepare, scenario = nil, prepare end
	return function()
		helpers.with_stub_scope(OWNED, function()
			local world = new_world()
			if prepare then prepare(world) end
			install_modules(world)
			local getenv, getinfo = os.getenv, debug.getinfo
			os.getenv = function(name)
				if world.env[name] ~= nil then return world.env[name] or nil end
				return getenv(name)
			end
			local ok, err = xpcall(function() scenario(world, load_checker(world)) end, debug.traceback)
			os.getenv, debug.getinfo = getenv, getinfo
			if not ok then error(err, 0) end
		end)
	end
end

--- Records the verdicts one waiter receives.
--- @return function on_complete
--- @return table verdicts
function M.waiter()
	local verdicts = {}
	return function(ok) verdicts[#verdicts + 1] = ok end, verdicts
end

--- Starts the selection's bootstrap and returns its running task.
--- @param world table
--- @param checker table
--- @param on_complete function|nil
--- @param opts table|nil
--- @return table task
function M.start(world, checker, on_complete, opts)
	helpers.assert_true(checker.install_for_selection(on_complete, opts), "the selection must start its bootstrap")
	world.clear()
	return world.task()
end

--- Leaves the Mac without any Python 3, so the launch uses the native transport.
--- @param handle table What the transport prepares.
--- @param prepared boolean
function M.native_transport(handle, prepared)
	package.loaded["ai.adapters.python_interpreter"]._set_deps({
		read_head = function() return nil end, getenv = function() return nil end,
		select_link_target = function() return nil end, process_arch = function() return "arm64" end,
	})
	package.loaded["ai.adapters.native_bootstrap_pty"] = { prepare = function() return handle, prepared end }
end

--- Resumes, lands a second pause right after the n-th admission read of the
--- replay, and asserts that the intent was left to that newer pause.
--- @param world table
--- @param read integer
function M.cut_resume(world, read)
	world.clear()
	world.resume(read)
	helpers.assert_true(world.paused, "the second pause must have landed")
	helpers.assert_eq(world.logged("debug", PAUSE_OWNER_TAG),
		{ "MLX dependency bootstrap replay left to the newer pause." })
	helpers.assert_eq(world.logged("error", PAUSE_OWNER_TAG), {}, "a newer pause is no failure")
end

--- Ends a real sync successfully, the runtime now being on disk.
--- @param world table
--- @param task table
function M.finish_sync(world, task)
	world.install_runtime()
	task.finish(0, "VENV_SYNC_RAN\n", "")
end

--- Asserts that no intent is left behind: another selection can start.
--- @param world table
--- @param checker table
function M.assert_free(world, checker)
	world.files = {}
	local before = #world.tasks
	helpers.assert_true(checker.install_for_selection(), "a finished intent must not block the next selection")
	helpers.assert_eq(#world.tasks, before + 1)
end

return M

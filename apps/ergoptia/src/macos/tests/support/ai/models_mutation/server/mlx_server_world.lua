--- tests/support/ai/models_mutation/server/mlx_server_world.lua

--- ==============================================================================
--- MODULE: MLX Server Lifecycle World
--- DESCRIPTION:
--- Loads the real MLX server mixin over recording boundaries: native tasks,
--- owned timers, the listener shell, the endpoint owner and the logger. Each
--- boundary keeps the return contract of the module it stands for, and each
--- answer is a field a test can change while a scenario runs.
---
--- FEATURES & RATIONALE:
--- 1. One ordered trace: every collaborator call lands in world.trace, so a test
---    can assert what happened, in which order, and that nothing else did.
--- 2. Contained callbacks: a raised callback is logged by its label, exactly as
---    the real logger boundary does, so a lost or misnamed boundary is visible.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"core.ui.engine.notifications",
	"core.logger.engine.logger",
	"core.i18n.engine.i18n",
	"settings.engine.paths",
	"ai.engine.api.common",
	"core.process.adapters.task_lifecycle",
	"core.process.adapters.shell_runner",
	"core.events.timer_scheduler",
	"core.fs.adapters.json_codec",
	"core.network.adapters.system_curl",
	"ai.engine.api.mlx",
	"ai.ui.menu.models.manager_mlx_server",
}

-- The tag every line of this lifecycle carries; any other tag shows in the line.
local LOG_TAG = "menu_llm.mlx"

M.LOG_FILE = "/fixture/logs/today.log"
local MODEL_FILE = "/fixture/active model.txt"
local PORT = 3460





-- ===================================
-- ===================================
-- ======= 1/ Boundary Doubles =======
-- ===================================
-- ===================================

--- Answers one configurable boundary: a function is called, a value returned.
--- @param answer any Function or literal result.
--- @param ... any Arguments of the boundary call.
--- @return any
local function answer_with(answer, ...)
	if type(answer) == "function" then return answer(...) end
	return answer
end

--- Builds the logger double: records formatted lines and contains callbacks.
--- @param world table
--- @return table logger
local function build_logger(world)
	local logger = { today_log_path = function() return world.log_file end }
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			local text = string.format(format, ...)
			world.logs[#world.logs + 1] = level .. (tag == LOG_TAG and " " or " <" .. tostring(tag) .. "> ") .. text
			if world.on_log then world.on_log(level, text) end
		end
	end
	logger.callback = function(tag, label, callback, ...)
		if type(callback) ~= "function" then return false, "not callable" end
		local results = table.pack(xpcall(callback, debug.traceback, ...))
		if not results[1] then
			world.logs[#world.logs + 1] = "error Callback '" .. tostring(label) .. "' raised"
				.. ((tag == LOG_TAG or tag == "ai") and "" or " under " .. tostring(tag))
			world.raised[#world.raised + 1] = tostring(results[2])
		end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

--- Builds one native task double.
--- @param world table
--- @param label string
--- @param executable string
--- @param on_done function
--- @param on_chunk function|nil
--- @param args table
--- @return table task
local function build_task(world, label, executable, on_done, on_chunk, args)
	local kind = label == "MLX server launch" and "server" or "probe"
	local list = kind == "server" and world.servers or world.probes
	local task = {
		label = label, kind = kind, executable = executable, args = args,
		running = false, terminate_calls = 0,
	}
	--- Delivers the native completion.
	function task.complete(code, stdout)
		task.running = false
		return on_done(code, stdout, "")
	end
	--- Delivers one native stream chunk.
	function task.stream(stdout, stderr) return on_chunk(task, stdout, stderr) end
	--- Reports the native running state.
	function task.isRunning(self)
		assert(self == task, "isRunning needs its own handle")
		if world.running_answer ~= nil then return answer_with(world.running_answer, task) end
		return task.running
	end
	--- Requests native termination.
	function task.terminate(self)
		assert(self == task, "terminate needs its own handle")
		task.terminate_calls = task.terminate_calls + 1
		world.note("terminate " .. kind)
		return answer_with(world["terminate_" .. kind], task)
	end
	list[#list + 1] = task
	return task
end

--- Installs the native task and shell doubles.
--- @param world table
local function install_process_doubles(world)
	package.loaded["core.process.adapters.task_lifecycle"] = {
		native = function(label, executable, on_done, on_chunk_or_args, args)
			local streaming = type(on_chunk_or_args) == "function"
			world.note("task " .. label)
			local kind = label == "MLX server launch" and "server" or "probe"
			if answer_with(world["create_" .. kind]) == false then return nil end
			return build_task(world, label, executable, on_done,
				streaming and on_chunk_or_args or nil, streaming and args or on_chunk_or_args)
		end,
		start = function(task, label)
			world.note("start " .. tostring(label))
			task.running = true
			if answer_with(world["start_" .. task.kind], task) == true then return true end
			if world.refused_keeps_running ~= true then task.running = false end
			return false
		end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(executable, args, on_done)
			world.spawns[#world.spawns + 1] = { executable = executable, args = args, on_done = on_done }
			world.note("spawn")
			answer_with(world.spawn_hook)
			return { start = function() return answer_with(world.spawn_start) end }
		end,
	}
	package.loaded["core.network.adapters.system_curl"] = {
		PATH = "/usr/bin/curl",
		check = function(purpose)
			world.note("curl check " .. purpose)
			return answer_with(world.curl_allowed)
		end,
	}
end

--- Installs the owned timer double.
--- @param world table
local function install_timer_double(world)
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			local handle = { delay = delay, observers = {}, timer = {} }
			--- Releases the native timer and tells its observers.
			function handle.settle()
				handle.timer = nil
				local observers = handle.observers
				handle.observers = {}
				for _, observer in ipairs(observers) do observer() end
			end
			--- Delivers the timer as the native runloop does.
			function handle.fire()
				if handle.timer ~= nil then handle.settle() end
				return callback()
			end
			world.note("timer " .. delay)
			world.timers[#world.timers + 1] = handle
			local mode = answer_with(world.timer_mode, handle)
			if mode == "raise" then error("timer construction") end
			if mode == "refused" then handle.timer = nil end
			return handle, mode == nil
		end,
		cancel = function(handle)
			world.note("cancel timer")
			local allowed = answer_with(world.cancel_timer, handle)
			if allowed ~= true then return allowed end
			handle.settle()
			return true
		end,
		onSettled = function(handle, observer)
			world.note("observe timer")
			local allowed = answer_with(world.observe_timer, handle)
			if allowed ~= true then return allowed end
			handle.observers[#handle.observers + 1] = observer
			return true
		end,
	}
end

--- Installs every boundary double of one world.
--- @param world table
local function install_doubles(world)
	local logger = build_logger(world)
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(...)
			world.notifications[#world.notifications + 1] = table.pack(...)
			return answer_with(world.notify_answer)
		end,
	}
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key) return key == "mlx.model_incompatible" and "[%s] incompatible" or key end,
	}
	package.loaded["settings.engine.paths"] = {
		get = function(key) return key == "MlxActiveModelPath" and world.model_file or nil end,
	}
	package.loaded["ai.engine.api.common"] = {
		protected_call = function(callback, label, ...)
			if type(callback) ~= "function" then return end
			return logger.callback("ai", label, callback, ...)
		end,
	}
	package.loaded["core.fs.adapters.json_codec"] = {
		decode = function(body)
			if world.on_decode then return world.on_decode(body) end
			local ok, value = pcall(require("core.text.engine.json").decode, body)
			if not ok then return nil, tostring(value) end
			return value, nil
		end,
	}
	package.loaded["ai.engine.api.mlx"] = world.api
	install_process_doubles(world)
	install_timer_double(world)
end

--- Builds the endpoint-owner double with a full-size port surface.
--- @param world table
--- @return table api
local function build_api(world)
	return {
		get_port = function() return answer_with(world.port) end,
		reset_endpoints = function(options)
			world.note(type(options) == "table" and options.awaiting_pgid == true
				and "reset awaiting pgid" or "reset")
			return answer_with(world.reset_answer)
		end,
		set_model_hf_path = function(repo) world.note("hf path " .. tostring(repo)) end,
		set_active_server_pgid = function(pgid) world.pgids[#world.pgids + 1] = tostring(pgid) end,
		mark_load_failed = function(model, notify)
			world.load_failures[#world.load_failures + 1] = { model, notify }
			return answer_with(world.load_failed_answer)
		end,
	}
end





-- ===============================
-- ===============================
-- ======= 2/ Public World =======
-- ===============================
-- ===============================

--- Creates the default record of one world.
--- @return table world
local function new_world()
	local world = {
		logs = {}, raised = {}, trace = {}, servers = {}, probes = {}, timers = {},
		notifications = {}, commands = {}, queries = {}, spawns = {}, pgids = {},
		load_failures = {}, gc_root = {}, deps = { active_tasks = {} },
		port = PORT, log_file = M.LOG_FILE, model_file = MODEL_FILE,
		reset_answer = true, spawn_start = true, curl_allowed = true,
		start_server = true, start_probe = true, terminate_server = true, terminate_probe = true,
		cancel_timer = true, observe_timer = true, probe_body = "",
		execute_answer = function() return true, "exit", 0 end,
	}
	--- Appends one event to the ordered trace.
	function world.note(event) world.trace[#world.trace + 1] = event end
	--- Returns callbacks that record their terminal under a caller name.
	function world.caller(name)
		return function(...)
			world.note(name .. " ready" .. (select("#", ...) > 0 and " +args" or ""))
		end, function(reason)
			world.note(name .. " cancelled " .. tostring(reason))
		end
	end
	--- Drops the trace and the logs recorded so far.
	function world.forget() world.trace, world.logs, world.raised = {}, {}, {} end
	return world
end

--- Runs a scenario against a freshly loaded server mixin.
--- @param scenario function Receives the world.
--- @param prepare function|nil Adjusts the world before the mixin is installed.
function M.run(scenario, prepare)
	local saved_execute = os.execute
	local outcome = table.pack(xpcall(function()
		helpers.with_stub_scope(OWNED, function()
			local world = new_world()
			world.api = build_api(world)
			world.obj = {
				get_mlx_repo = function(model)
					world.note("repo " .. tostring(model))
					if world.repo ~= nil then return answer_with(world.repo, model) end
					return "Org/" .. tostring(model)
				end,
			}
			if prepare then prepare(world) end
			install_doubles(world)
			os.execute = function(command)
				world.commands[#world.commands + 1] = command
				world.note("listener proof")
				return world.execute_answer(command)
			end
			_G.hs = {
				execute = function(command)
					world.queries[#world.queries + 1] = command
					return answer_with(world.probe_body, command)
				end,
			}
			world.install = function()
				require("ai.ui.menu.models.manager_mlx_server").install({
					obj = world.obj, deps = world.deps, active_tasks_gc_root = world.gc_root,
					project_venv_python_escaped = world.python or "/fixture/python",
				})
			end
			if world.install_manually ~= true then world.install() end
			scenario(world)
		end)
	end, debug.traceback))
	os.execute = saved_execute
	-- Explicit for the suite-wide shell_runner stub-restore ratchet
	package.loaded["core.process.adapters.shell_runner"] = nil
	if not outcome[1] then error(outcome[2], 0) end
end

--- Declares one case whose body drives a fresh world.
--- @param name string
--- @param scenario function
--- @param prepare function|nil
function M.it(name, scenario, prepare)
	helpers.it(name, function() M.run(scenario, prepare) end)
end





-- ===============================
-- ===============================
-- ======= 3/ Observations =======
-- ===============================
-- ===============================

--- Asserts an exact ordered list of strings.
--- @param actual table
--- @param expected table
--- @param message string|nil
function M.expect_list(actual, expected, message)
	helpers.assert_eq(table.concat(actual, "\n"), table.concat(expected, "\n"), message)
end

--- Asserts the exact ordered trace since the last forget().
--- @param world table
--- @param expected table
--- @param message string|nil
function M.expect_trace(world, expected, message)
	M.expect_list(world.trace, expected, message)
end

--- Asserts that one exact log line was written a given number of times.
--- @param world table
--- @param line string "level text"
--- @param count number|nil Defaults to one.
function M.expect_log(world, line, count)
	local seen = 0
	for _, entry in ipairs(world.logs) do
		if entry == line then seen = seen + 1 end
	end
	helpers.assert_eq(seen, count or 1,
		"log line: " .. line .. "\n--- written:\n" .. table.concat(world.logs, "\n"))
end

--- Asserts that no error line was written since the last forget().
--- @param world table
function M.expect_no_error(world)
	for _, entry in ipairs(world.logs) do
		helpers.assert_true(entry:sub(1, 6) ~= "error ", "unexpected error: " .. entry)
	end
end

--- Counts the entries of a table with any keys.
--- @param map table|nil
--- @return number
function M.count(map)
	local total = 0
	for _ in pairs(map or {}) do total = total + 1 end
	return total
end

--- Builds a /v1/models answer that serves the given ids.
--- @param ... string
--- @return string
function M.models(...)
	local items = {}
	for _, id in ipairs({ ... }) do items[#items + 1] = '{"id":"' .. id .. '"}' end
	return '{"data":[' .. table.concat(items, ",") .. "]}"
end

--- Launches a cold server for a model and returns its task.
--- @param world table
--- @param model string
--- @param opts table|nil
--- @return table task
--- @return any accepted
function M.launch(world, model, opts)
	local ready, cancelled = world.caller(model)
	local accepted = world.obj.start_server(model, ready, cancelled, opts)
	return world.servers[#world.servers], accepted
end

--- Launches a server, makes it ready through its stream, then drops the trace.
--- @param world table
--- @param model string
--- @param opts table|nil
--- @return table task
function M.launch_ready(world, model, opts)
	local task = M.launch(world, model, opts)
	task.stream("Uvicorn running on http://127.0.0.1", "")
	world.probes[#world.probes].complete(1, "")
	world.forget()
	return task
end

--- Builds the lifecycle registry a requirement caller owns.
--- @param world table
--- @param name string
--- @return table lifecycle
function M.requirement(world, name)
	local lifecycle = { requests = {}, adopt_answer = true }
	--- Adopts one request with its pause join.
	function lifecycle.adopt(request, join, label)
		world.note(name .. " adopt " .. tostring(label))
		assert(join == request.pause_join, "the registry joins through the request")
		lifecycle.requests[#lifecycle.requests + 1] = request
		return lifecycle.adopt_answer
	end
	--- Records one settlement.
	function lifecycle.settle(request)
		world.note(name .. " settle" .. (request == lifecycle.requests[1] and "" or " other"))
	end
	return lifecycle
end

return M

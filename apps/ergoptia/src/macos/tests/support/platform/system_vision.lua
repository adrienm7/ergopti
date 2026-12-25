--- tests/support/platform/system_vision.lua

--- ==============================================================================
--- MODULE: Screen Vision World
--- DESCRIPTION:
--- The screen vision service over a launcher worker the test answers for: the
--- child process, its deadline and the capture folder are doubles that keep
--- what the service asked of them.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local World = require("tests.support.platform.focus_world")

M.MODULE = "platform.system.vision.screen_vision"
M.CACHE = "/cache/vision"
M.WORKER = "/Applications/Example.app/worker"

local FOLD = "text_fold.json"

--- The child process of one request.
local function spawner(state)
	return function(executable, arguments, on_exit, on_chunk, environment, private)
		state.spawned[#state.spawned + 1] = { executable = executable, arguments = arguments, on_chunk = on_chunk,
			environment = environment, private = private, exit = on_exit }
		if state.no_task then return nil end
		return {
			set_input = function(text)
				state.requests[#state.requests + 1] = Json.decode(text)
				return state.input_answer
			end,
			start = function() state.starts = state.starts + 1; return state.start_answer end,
			terminate = function() state.terminated = state.terminated + 1 end,
		}
	end
end

--- The doubles of every module that reaches the system.
local function collaborators(state)
	return {
		["core.process.adapters.shell_runner"] = { spawn = spawner(state) },
		["core.events.timer_scheduler"] = {
			after = function(delay, fn) state.deadline = { delay = delay, fire = fn }; return state.deadline, true end,
			cancel = function(handle) state.cancelled[#state.cancelled + 1] = handle; return true end,
		},
		["keyboard.adapters.karabiner.lease_helper"] = { resolve = function() return state.resolve() end },
		["core.fs.adapters.file_system"] = {
			read = function(path) return path:sub(-#FOLD) == FOLD and state.fold or nil end,
			delete = function(path)
				state.deleted[#state.deleted + 1] = path
				return path ~= state.undeletable
			end,
		},
		["core.fs.engine.dir"] = { entries = function(dir) state.listed = dir; return state.entries end },
		["settings.engine.paths"] = { ensure_dir = function(path) state.ensured = path; return state.ensure_answer end },
	}
end

--- Runs body over a service that is not started yet.
--- @param changes table|nil Differences from a Mac where everything works.
--- @param body function (service, state, reported)
function M.with_service(changes, body)
	local state = { spawned = {}, requests = {}, cancelled = {}, deleted = {}, entries = {}, starts = 0, terminated = 0,
		input_answer = true, start_answer = true, ensure_answer = true, fold = '{"fold":{}}',
		resolve = function() return M.WORKER, nil, { IDENTITY = "7" } end }
	for name, value in pairs(changes or {}) do state[name] = value end
	--- Ends the last child with an answer table, or with raw output.
	function state.answer(answer, exit_code)
		local output = type(answer) == "table" and Json.encode(answer) or answer
		state.spawned[#state.spawned].exit(exit_code or 0, output, "")
	end
	World.with_adapter(M.MODULE, { modules = collaborators(state) }, function(service, reported)
		body(service, state, reported)
	end)
end

--- Runs body over a started service whose start has been forgotten.
--- @param changes table|nil As with_service.
--- @param body function (service, state, reported)
function M.with_started(changes, body)
	M.with_service(changes, function(service, state, reported)
		service.init({ cache_dir = M.CACHE })
		state.deleted = {}
		reported()
		body(service, state, reported)
	end)
end

--- A callback that keeps every answer it was given.
--- @return function callback
--- @return table answers Each { first, second }.
function M.collector()
	local answers = {}
	return function(first, second) answers[#answers + 1] = { first, second } end, answers
end

return M

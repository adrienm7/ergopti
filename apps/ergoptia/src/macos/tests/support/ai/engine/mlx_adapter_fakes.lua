--- tests/support/ai/engine/mlx_adapter_fakes.lua

--- ==============================================================================
--- MODULE: Scripted adapters for the MLX controller and discovery
--- DESCRIPTION:
--- Builds the timer, HTTP, process, file and log adapters of mlx_adapter_world.
--- Each keeps the arity and the returns of its real port, and takes its faults
--- from one-shot queues, so a test names the exact call that fails.
--- ==============================================================================

local helpers = require("tests.helpers")

local ACTIVE_MODEL_PATH = "/fixture/config/mlx_active_model.txt"





-- ===============================
-- ===============================
-- ======= 1/ Fault Script =======
-- ===============================
-- ===============================

--- Takes the next scripted outcome of one adapter call.
--- @param queue table|string|nil One-shot queue, or one lasting outcome.
--- @param default string Outcome used once the queue is empty.
--- @return string outcome
local function next_outcome(queue, default)
	if type(queue) == "string" then return queue end
	if type(queue) == "table" and #queue > 0 then return table.remove(queue, 1) end
	return default
end

--- Answers one scripted refusal, or the success value.
--- @param outcome string ok, false, nil or throw.
--- @param label string Text of the raised error.
--- @param success any Value of a successful call.
--- @return any
local function answer(outcome, label, success)
	if outcome == "throw" then error("SCRIPTED_" .. label) end
	if outcome == "false" then return false end
	if outcome == "nil" then return nil end
	return success
end





-- ===========================
-- ===========================
-- ======= 2/ Adapters =======
-- ===========================
-- ===========================

--- Records every line as { level, text } and formats like the real logger.
--- @param world table
--- @return table logger
local function make_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(channel, message, ...)
			local text = select("#", ...) > 0 and string.format(message, ...) or tostring(message)
			world.lines[#world.lines + 1] = { level = level, channel = channel, text = text }
		end
	end
	return logger
end

--- Scripts the TimerScheduler port.
--- Outcomes of after(): ok, throw, refuse (settled handle, false), debt (live
--- handle, false), debt_throw (live handle published to nobody), bare (a
--- non-table committed answer) and nil (no handle at all).
--- @param world table
--- @return table scheduler
local function make_scheduler(world)
	local scheduler = {}

	function scheduler.awake_time() return world.now end

	function scheduler.after(delay, fn)
		world.after_calls = world.after_calls + 1
		local outcome = next_outcome(world.after_outcomes, "ok")
		if outcome == "throw" then error("SCRIPTED_AFTER") end
		if outcome == "bare" then return "timer", true end
		if outcome == "nil" then return nil, false end
		local handle = { timer = {}, fired = false, committed = true }
		local entry = { delay = delay, fn = fn, handle = handle, observers = {} }
		world.timers[#world.timers + 1] = entry
		if outcome == "refuse" then
			handle.timer, handle.committed, handle.fired = nil, false, true
			return handle, false
		end
		if outcome == "debt" then
			handle.committed = false
			return handle, false
		end
		return handle, true
	end

	function scheduler.cancel(handle)
		world.cancel_calls = world.cancel_calls + 1
		if type(handle) ~= "table" or not handle.timer then return true end
		handle.committed = false
		local outcome = next_outcome(world.cancel_outcomes, "ok")
		local result = answer(outcome, "CANCEL", true)
		if result == true then world.settle_timer(handle) end
		return result
	end

	function scheduler.onSettled(handle, observer)
		world.observe_calls = world.observe_calls + 1
		local outcome = next_outcome(world.observe_outcomes, "ok")
		if outcome ~= "ok" then return answer(outcome, "OBSERVE") end
		if handle.timer == nil then
			observer()
			return true
		end
		local entry = world.entry_of(handle)
		entry.observers[#entry.observers + 1] = observer
		return true
	end

	return scheduler
end

--- Scripts one HttpClient instance.
--- Outcomes of post(): ok, throw, false, sync (answers before returning) and
--- sync_false (answers, then refuses).
--- @param world table
--- @return table client
local function make_client(world)
	local client = { requests = {}, cancel_calls = 0, active = false, debt = false, observers = {} }

	local function dispatch(method, url, headers, body, callback)
		local request = { method = method, url = url, headers = headers, body = body }
		request.answer = function(status, response_body)
			client.active = false
			callback({ status = status, body = response_body or "" })
		end
		client.requests[#client.requests + 1] = request
		world.requests[#world.requests + 1] = request
		local outcome = next_outcome(client.post_outcomes, "ok")
		if outcome == "sync" or outcome == "sync_false" then
			request.answer(client.sync_status or 200, client.sync_body or '{"choices":[]}')
			return outcome == "sync"
		end
		local result = answer(outcome, "POST", true)
		client.active = result == true
		return result
	end

	function client.post(url, headers, body, callback)
		return dispatch("POST", url, headers, body, callback)
	end
	function client.get(url, headers, callback)
		return dispatch("GET", url, headers, nil, callback)
	end
	function client.cancel()
		client.cancel_calls = client.cancel_calls + 1
		local result = answer(next_outcome(client.cancel_outcomes, "ok"), "HTTP_CANCEL", true)
		-- Logical revocation always commits; a refusal leaves native debt behind.
		client.active = false
		client.debt = result ~= true
		if result == true then client.settle() end
		return result
	end
	function client.isActive()
		if client.active_outcome == "throw" then error("SCRIPTED_ACTIVE") end
		return client.active
	end
	function client.onSettled(observer)
		local outcome = next_outcome(client.observe_outcomes, "ok")
		if outcome ~= "ok" then return answer(outcome, "HTTP_OBSERVE") end
		if client.active or client.debt then
			client.observers[#client.observers + 1] = observer
		else
			observer({ settled = true })
		end
		return true
	end
	--- Reports the terminal native transition to every registered observer.
	function client.settle()
		client.active, client.debt = false, false
		local observers = client.observers
		client.observers = {}
		for _, observer in ipairs(observers) do observer({ settled = true }) end
	end
	return client
end

--- Scripts the ShellRunner port.
--- Outcomes of spawn(): ok, throw, nil, no_start and no_terminate.
--- @param world table
--- @return table runner
local function make_runner(world)
	local runner = {}
	function runner.spawn(executable, args, on_done, on_chunk)
		local outcome = next_outcome(world.spawn_outcomes, "ok")
		if outcome == "throw" then error("SCRIPTED_SPAWN") end
		if outcome == "nil" then return nil end
		local task = {
			executable = executable, args = args, on_chunk = on_chunk,
			start_calls = 0, terminate_calls = 0,
		}
		task.start = function()
			task.start_calls = task.start_calls + 1
			return answer(next_outcome(world.start_outcomes, "ok"), "START", true)
		end
		task.terminate = function()
			task.terminate_calls = task.terminate_calls + 1
			local mode = next_outcome(world.terminate_outcomes, "pending")
			local result = answer(mode, "TERMINATE", true)
			if result ~= true then return result end
			return true, mode
		end
		task.complete = function(exit_code, stdout) on_done(exit_code, stdout, "") end
		if outcome == "no_start" then task.start = nil end
		if outcome == "no_terminate" then task.terminate = nil end
		world.tasks[#world.tasks + 1] = task
		return task
	end
	return runner
end

--- Scripts the active-model file and leaves every other path to the real adapter.
--- @param world table
--- @param real table Real FileSystem adapter.
--- @return table file_system
local function make_file_system(world, real)
	return setmetatable({
		classify_no_follow = function(path)
			local file = world.model_file
			file.classifications = file.classifications + 1
			assert(path == ACTIVE_MODEL_PATH, "unexpected active-model path")
			if type(file.identity) ~= "table" then return file.identity, file.status end
			local copy = {}
			for key, value in pairs(file.identity) do copy[key] = value end
			return copy, file.status
		end,
		read_with_status = function(path)
			local file = world.model_file
			assert(path == ACTIVE_MODEL_PATH, "unexpected active-model path")
			file.reads = file.reads + 1
			return file.content, file.read_status
		end,
	}, { __index = real })
end


return {
	ACTIVE_MODEL_PATH = ACTIVE_MODEL_PATH,
	next_outcome = next_outcome,
	make_logger = make_logger,
	make_scheduler = make_scheduler,
	make_client = make_client,
	make_runner = make_runner,
	make_file_system = make_file_system,
}

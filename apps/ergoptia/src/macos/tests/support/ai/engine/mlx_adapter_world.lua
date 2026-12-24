--- tests/support/ai/engine/mlx_adapter_world.lua

--- ==============================================================================
--- MODULE: Shared fixture — MLX controller and discovery over scripted adapters
--- DESCRIPTION:
--- Loads the real ai.engine.api.mlx and ai.engine.api.mlx_discovery on top of
--- adapters whose every outcome is scripted: timers, HTTP clients, processes,
--- the active-model file, the pause publication and the port override.
---
--- FEATURES & RATIONALE:
--- 1. Port contracts, not natives: each fake keeps the arity and the returns of
---    its real adapter (`after()` answers a handle plus an explicit commitment,
---    `terminate()` answers true plus settled or pending).
--- 2. Faults are one-shot queues, so a test names the exact call that fails.
--- 3. The logger formats strictly: a wrong argument in a log line raises.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Loaded once per test file: they only serve the shared JSON the modules read,
-- and parsing them again for every scenario would dominate its duration.
local RealPaths = require("core.fs.engine.paths")
local RealFileSystem = require("core.fs.adapters.file_system")
local RealJson = require("core.fs.adapters.json_codec")

local M = {}

local OWNED = {
	"core.logger.engine.logger", "core.ui.engine.notifications", "core.i18n.engine.i18n",
	"settings.engine.paths", "core.fs.engine.paths", "core.fs.adapters.storage",
	"core.fs.adapters.file_system", "core.fs.adapters.json_codec",
	"core.network.adapters.http_client", "core.process.adapters.shell_runner",
	"core.events.timer_scheduler", "core.timing.engine.timings",
	"ai.engine.settings.profiles", "ai.engine.api.common",
	"ai.engine.local_servers.mlx_stream_retirement",
	"ai.engine.api.mlx_inference", "ai.engine.api.mlx_fetch",
	"ai.engine.api.mlx_discovery", "ai.engine.api.mlx",
	"shortcuts.engine.script_control",
}

M.BASE_URL = "http://127.0.0.1:3460"
M.ACTIVE_MODEL_PATH = "/fixture/config/mlx_active_model.txt"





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
			assert(path == M.ACTIVE_MODEL_PATH, "unexpected active-model path")
			if type(file.identity) ~= "table" then return file.identity, file.status end
			local copy = {}
			for key, value in pairs(file.identity) do copy[key] = value end
			return copy, file.status
		end,
		read_with_status = function(path)
			local file = world.model_file
			assert(path == M.ACTIVE_MODEL_PATH, "unexpected active-model path")
			file.reads = file.reads + 1
			return file.content, file.read_status
		end,
	}, { __index = real })
end





-- =======================================
-- =======================================
-- ======= 3/ World And Its Clock ========
-- =======================================
-- =======================================

--- Builds the mutable world the adapters read.
--- @return table world
local function new_world()
	local world = {
		now = 1000, lines = {}, notices = {}, timers = {}, tasks = {}, requests = {}, clients = {},
		after_calls = 0, cancel_calls = 0, observe_calls = 0, i18n_keys = {},
		stored = {}, encode_outcomes = {},
		paused = false, epoch = 7,
		inference = { calls = {} }, fetch = { calls = {} }, profile_calls = {},
		model_file = {
			content = nil, read_status = "ok", identity = nil, status = "absent",
			reads = 0, classifications = 0,
		},
	}

	function world.entry_of(handle)
		for _, entry in ipairs(world.timers) do
			if entry.handle == handle then return entry end
		end
		error("unknown timer handle")
	end

	--- Releases one native timer and tells its observers, as the adapter does.
	function world.settle_timer(handle)
		local entry = world.entry_of(handle)
		handle.timer, handle.committed, handle.fired = nil, false, true
		local observers = entry.observers
		entry.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end

	--- Lists the timers whose native capability is still live.
	--- @param delay number|nil Keeps only this exact delay.
	function world.live(delay)
		local list = {}
		for _, entry in ipairs(world.timers) do
			if entry.handle.timer ~= nil and (delay == nil or entry.delay == delay) then
				list[#list + 1] = entry
			end
		end
		return list
	end

	--- Fires one live timer after its own delay elapsed.
	--- @param delay number|nil Keeps only this exact delay.
	function world.fire(delay)
		local entry = world.live(delay)[1]
		assert(entry, "no live timer of " .. tostring(delay) .. " s")
		world.now = world.now + entry.delay
		world.settle_timer(entry.handle)
		entry.fn()
		return entry
	end

	--- Counts log lines of the MLX channel, of one level, holding one literal fragment.
	function world.logged(level, needle)
		local count = 0
		for _, line in ipairs(world.lines) do
			if line.channel == "llm.api_mlx" and line.level == level and line.text:find(needle, 1, true) then count = count + 1 end
		end
		return count
	end

	--- Gives the active-model file one regular identity and its content.
	function world.publish_model(content)
		local file = world.model_file
		file.stamp = (file.stamp or 0) + 1
		file.content, file.status, file.read_status = content, "ok", "ok"
		file.identity = {
			mode = "file", dev = 1, ino = 2, size = #content, modification = file.stamp, change = file.stamp,
		}
	end

	return world
end





-- ==========================
-- ==========================
-- ======= 4/ Loading =======
-- ==========================
-- ==========================

--- Runs one scenario against freshly loaded real modules.
--- @param options table|nil { registry, registry_path, stored, discovery, only_discovery, on_world }.
--- `registry` is the text of mlx_server.json (false: no resolvable path),
--- `discovery` replaces the discovery module, `only_discovery` skips the controller,
--- `on_world` receives the world before any module loads.
--- @param scenario function Receives (world, api, discovery).
function M.run(options, scenario)
	options = options or {}
	helpers.with_fresh_modules(OWNED, function()
		local world = new_world()
		if options.on_world then options.on_world(world) end
		package.loaded["core.logger.engine.logger"] = make_logger(world)
		helpers.provide_timings()

		local registry_path = nil
		if type(options.registry) == "string" then
			registry_path = os.tmpname()
			local file = assert(io.open(registry_path, "w"))
			file:write(options.registry)
			file:close()
		elseif options.registry_path then
			registry_path = options.registry_path
		end
		package.loaded["core.fs.engine.paths"] = setmetatable({
			shared = function(relative)
				if relative ~= "ai/data/mlx_server.json" then return RealPaths.shared(relative) end
				return registry_path
			end,
		}, { __index = RealPaths })
		package.loaded["settings.engine.paths"] = {
			get = function(key)
				assert(key == "MlxActiveModelPath", "unexpected path key " .. tostring(key))
				if options.model_path ~= nil then return options.model_path end
				return M.ACTIVE_MODEL_PATH
			end,
		}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(title, body, kind)
				world.notices[#world.notices + 1] = { title = title, body = body, kind = kind }
				if world.notify_throws then error("SCRIPTED_NOTIFY") end
			end,
		}
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key)
				if key == "mlx.model_incompatible" then return "incompatible <%s>" end
				return "tr:" .. key
			end,
		}
		world.stored = options.stored or {}
		package.loaded["core.fs.adapters.storage"] = {
			get = function(key) return world.stored[key] end,
			set = function(key, value) world.stored[key] = value end,
		}
		package.loaded["core.fs.adapters.file_system"] =
			make_file_system(world, RealFileSystem)
		package.loaded["core.fs.adapters.json_codec"] = setmetatable({
			encode = function(value)
				world.last_encoded = value
				if next_outcome(world.encode_outcomes, "ok") ~= "ok" then return nil, "SCRIPTED_ENCODE" end
				return RealJson.encode(value)
			end,
		}, { __index = RealJson })
		package.loaded["core.events.timer_scheduler"] = make_scheduler(world)
		package.loaded["core.process.adapters.shell_runner"] = make_runner(world)
		package.loaded["core.network.adapters.http_client"] = {
			new = function()
				local client = make_client(world)
				world.clients[#world.clients + 1] = client
				return client
			end,
		}
		package.loaded["ai.engine.settings.profiles"] = {
			resolve_system_prompt = function(profile, count)
				world.profile_calls[#world.profile_calls + 1] = { profile = profile, count = count }
				return profile.prompt
			end,
		}
		package.loaded["shortcuts.engine.script_control"] = {
			is_paused = function() return world.paused end,
			get_pause_epoch = function() return world.epoch end,
		}

		local function recorder(sink, name)
			return function(...)
				sink.calls[#sink.calls + 1] = { name = name, args = table.pack(...) }
				return name .. "-result", "second"
			end
		end
		package.loaded["ai.engine.api.mlx_inference"] = {
			DEDUPLICATION_ENABLED = "dedup-policy",
			init = function(ctx) world.inference.ctx = ctx end,
			post_and_parse = recorder(world.inference, "post_and_parse"),
			post_and_parse_streaming = recorder(world.inference, "post_and_parse_streaming"),
			set_inference_client = recorder(world.inference, "set_inference_client"),
		}
		package.loaded["ai.engine.api.mlx_fetch"] = {
			init = function(ctx) world.fetch.ctx = ctx end,
			fetch_batch = recorder(world.fetch, "fetch_batch"),
			fetch_parallel = recorder(world.fetch, "fetch_parallel"),
			fetch_sequential = recorder(world.fetch, "fetch_sequential"),
		}

		local ok, detail = xpcall(function()
			if options.discovery then package.loaded["ai.engine.api.mlx_discovery"] = options.discovery end
			local discovery = require("ai.engine.api.mlx_discovery")
			world.probe = world.clients[1]
			if options.only_discovery then
				discovery.init({ base_url = M.BASE_URL })
				world.lines = {}
				scenario(world, nil, discovery)
				return
			end
			local first_own_client = #world.clients + 1
			local api = require("ai.engine.api.mlx")
			world.warmup_client = world.clients[first_own_client]
			world.check_client = world.clients[first_own_client + 1]
			world.lines = {}
			scenario(world, api, discovery)
		end, debug.traceback)
		if type(options.registry) == "string" then os.remove(registry_path) end
		if not ok then error(detail, 0) end
	end)
end

--- Runs one scenario on the discovery module alone.
--- @param scenario function Receives (world, discovery).
--- @param options table|nil Extra options of M.run().
function M.discovery(scenario, options)
	options = options or {}
	options.only_discovery = true
	M.run(options, function(world, _, discovery) scenario(world, discovery) end)
end





-- ==================================
-- ==================================
-- ======= 5/ Discovery Steps =======
-- ==================================
-- ==================================

--- Drives one started discovery cycle until its first POST probe is in flight.
--- @param world table
function M.reach_probes(world)
	world.fire(0)
	world.tasks[#world.tasks].complete(0, '{"data":[]}')
end

--- Completes one whole discovery cycle on the `/v1` routes.
--- @param world table
--- @param discovery table
function M.complete_discovery(world, discovery)
	assert(discovery.discover() == true, "discovery must be admitted")
	M.reach_probes(world)
	world.probe.requests[#world.probe.requests].answer(200)
	world.probe.requests[#world.probe.requests].answer(200)
	assert(discovery.is_discovered(), "the fixture discovery must succeed")
end

--- Builds a discovery double whose routes are already known.
--- Every lifecycle answer can be replaced by the test.
--- @return table discovery
function M.known_discovery()
	local double = { calls = {}, discovered = true, active_model = nil, server_model = nil, hf_path = nil }
	local function count(name) double.calls[name] = (double.calls[name] or 0) + 1 end
	function double.init(ctx) double.base_url = ctx.base_url end
	function double.set_base_url(url) double.base_url = url end
	function double.is_discovered() return double.discovered end
	function double.mark_undiscovered() count("mark_undiscovered"); double.discovered = false end
	function double.get_completions_endpoint() return double.base_url .. "/v1/completions" end
	function double.get_chat_endpoint() return double.base_url .. "/v1/chat/completions" end
	function double.get_server_model_id() return double.server_model end
	function double.get_model_hf_path() return double.hf_path end
	function double.set_model_hf_path(path) double.hf_path = path end
	function double.read_active_model_arg() return double.active_model end
	function double.set_expected_model_id(name) double.expected = name end
	function double.discover(on_done)
		count("discover")
		double.on_done = on_done
		return true
	end
	function double.is_active() return false end
	function double.stop() count("stop"); return true end
	function double.resume() count("resume"); return true end
	function double.reset() count("reset"); return true end
	--- Answers at once like a settled discovery, or keeps the observer while
	--- the test sets `debt`.
	function double.onSettled(observer)
		count("onSettled")
		if double.debt then double.observer = observer else observer() end
		return true
	end
	return double
end

return M

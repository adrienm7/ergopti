--- tests/support/ai/engine/mlx_inference_world.lua

--- ==============================================================================
--- MODULE: Shared fixture — MLX request engine and dispatcher over scripted ports
--- DESCRIPTION:
--- Loads the real ai.engine.api.mlx_inference or ai.engine.api.mlx_fetch, with
--- the real parser, payload cleanup and stream retirement, on top of ports whose
--- every outcome is scripted: clock and timers, HTTP client, curl, metrics.
---
--- FEATURES & RATIONALE:
--- 1. Port contracts, not natives: each fake keeps the arity and the returns of
---    its real adapter (`after()` answers a handle plus an explicit commitment,
---    `terminate()` answers true plus settled or pending).
--- 2. Payload files are real files, so a leaked or early-removed one is seen.
--- 3. The logger formats strictly: a wrong argument in a log line raises.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"core.logger.engine.logger", "core.fs.adapters.storage", "core.fs.adapters.file_system",
	"core.fs.adapters.json_codec", "core.network.adapters.http_client",
	"core.process.adapters.shell_runner", "core.events.timer_scheduler",
	"core.timing.engine.timings", "metrics.engine", "ai.engine",
	"ai.engine.api.common", "ai.engine.api.parser", "ai.engine.api.parser_core",
	"ai.engine.api.stream_payload_cleanup", "ai.engine.settings.profiles",
	"ai.engine.prediction.progressive_reveal",
	"ai.engine.local_servers.mlx_stream_retirement",
	"ai.engine.api.mlx_inference", "ai.engine.api.mlx_fetch",
}

M.COMPLETIONS_URL = "http://fixture/v1/completions"
M.CHAT_URL = "http://fixture/v1/chat/completions"
M.CHANNEL = "llm.api_mlx"

-- Deadlines of the shared timing registry, in seconds
M.NON_STREAM_DEADLINE = 8
M.IDLE_DEADLINE = 90
M.CLEANUP_DEADLINE = 100





-- ===============================
-- ===============================
-- ======= 1/ Port Doubles =======
-- ===============================
-- ===============================

--- Takes the next scripted outcome of one port call.
--- @param queue table One-shot outcomes.
--- @return string outcome
local function next_outcome(queue) return table.remove(queue, 1) or "ok" end

--- Answers one scripted refusal, or the success value.
--- @param outcome string ok, false, nil or throw.
--- @param label string Text of the raised error.
--- @return any
local function answer(outcome, label)
	if outcome == "throw" then error("SCRIPTED_" .. label) end
	if outcome == "false" then return false end
	if outcome == "nil" then return nil end
	return true
end

--- Records every line and formats it like the real logger.
--- @param world table
--- @return table logger
local function make_logger(world)
	local logger = helpers.make_logger_stub()
	local function recorder(level)
		return function(channel, message, ...)
			local text = select("#", ...) > 0 and string.format(message, ...) or tostring(message)
			world.lines[#world.lines + 1] = { level = level, channel = channel, text = text }
		end
	end
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do logger[level] = recorder(level) end
	logger.callback = function(channel, name, fn, ...)
		local outcome = table.pack(xpcall(fn, debug.traceback, ...))
		if not outcome[1] then logger.error(channel, "%s raised: %s", name, outcome[2]) end
		return table.unpack(outcome, 1, outcome.n)
	end
	return logger
end

--- Scripts the TimerScheduler port. after() outcomes: ok, throw, refuse (settled
--- handle, false) and debt (live handle, false).
--- @param world table
--- @return table scheduler
local function make_scheduler(world)
	return {
		now = function() return world.now end,
		after = function(delay, fn)
			local outcome = next_outcome(world.after_outcomes)
			if outcome == "throw" then error("SCRIPTED_AFTER") end
			local handle = { timer = outcome ~= "refuse" and {} or nil }
			world.timers[#world.timers + 1] = { delay = delay, fn = fn, handle = handle }
			return handle, outcome == "ok"
		end,
		cancel = function(handle)
			world.cancels[#world.cancels + 1] = handle
			local result = answer(next_outcome(world.cancel_outcomes), "CANCEL")
			if result == true then handle.timer = nil end
			return result
		end,
	}
end

--- Scripts one HttpClient that keeps every POST until the test answers it.
--- @param world table
--- @param owner string Name recorded on each request.
--- @return table client
function M.http_client(world, owner)
	return {
		post = function(url, headers, body, callback)
			world.posts[#world.posts + 1] = {
				owner = owner, url = url, headers = headers, body = body,
				payload = require("core.text.engine.json").decode(body),
				answer = function(status, response) callback({ status = status, body = response }) end,
			}
			return true
		end,
		cancel = function() return true end,
	}
end

--- Scripts the ShellRunner port. spawn() outcomes: ok, throw, nil, no_start and
--- scalar. terminate() outcomes: ok (accepted, exit pending), settle, false, throw.
--- @param world table
--- @return table runner
local function make_runner(world)
	local runner = {}
	function runner.spawn(executable, args, on_done, on_chunk)
		local outcome = next_outcome(world.spawn_outcomes)
		if outcome == "throw" then error("SCRIPTED_SPAWN") end
		if outcome == "nil" then return nil end
		if outcome == "scalar" then return "curl" end
		local settled, observers = false, {}
		local task = { executable = executable, args = args, terminations = 0, chunk = function(text)
			return on_chunk({}, text, "")
		end }
		local function settle()
			settled = true
			local pending = observers
			observers = {}
			for _, observer in ipairs(pending) do observer() end
		end
		for index, argument in ipairs(args) do
			if argument == "--data-binary" then
				task.path = args[index + 1]:sub(2)
				task.payload = require("core.text.engine.json").decode(M.read_file(task.path))
			end
		end
		function task.start()
			if world.on_start then world.on_start(task) end
			return answer(next_outcome(world.start_outcomes), "START")
		end
		function task.terminate()
			task.terminations = task.terminations + 1
			local mode = next_outcome(world.terminate_outcomes)
			if mode == "settle" then settle(); return true, "settled" end
			local accepted = answer(mode, "TERMINATE")
			return accepted, accepted and "pending" or "refused"
		end
		function task.isSettled() return settled end
		function task.onSettled(observer)
			world.observations = world.observations + 1
			local result = answer(next_outcome(world.observe_outcomes), "OBSERVE")
			if result ~= true then return result end
			if settled then observer() else observers[#observers + 1] = observer end
			return true
		end
		--- Settles without a business completion, as after a refused start.
		task.settle = settle
		--- Delivers the native exit: the business completion, then the observers.
		function task.exit(code, remaining, stderr)
			settled = true
			on_done(code, remaining, stderr)
			settle()
		end
		if outcome == "no_start" then task.start = nil end
		world.tasks[#world.tasks + 1] = task
		return task
	end
	return runner
end

--- Reads one whole file.
--- @param path string
--- @return string|nil content
function M.read_file(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local content = file:read("*a")
	file:close()
	return content
end

--- Builds the private temporary files over real ones.
--- @param world table
--- @param real table Real FileSystem adapter.
--- @return table file_system
local function make_file_system(world, real)
	local lfs = require("lfs")
	return setmetatable({
		create_secure_temp_file = function()
			if world.allocation then return table.unpack(world.allocation, 1, 3) end
			local path = os.tmpname()
			world.paths[#world.paths + 1] = path
			local identity = assert(lfs.symlinkattributes(path))
			return path, nil, { dev = identity.dev, ino = identity.ino }
		end,
		classify_no_follow = function(path)
			local attributes = lfs.symlinkattributes(path)
			if attributes then return attributes, "ok" end
			return nil, "absent"
		end,
		remove_if_unchanged = function(path, expected, _, admission)
			if M.read_file(path) ~= expected.content or not admission() then return false end
			world.removals = world.removals + 1
			if world.refuse_removal then return false end
			return os.remove(path) == true
		end,
	}, { __index = real })
end





-- ========================
-- ========================
-- ======= 2/ World =======
-- ========================
-- ========================

--- Adds the readers of the armed timers.
--- @param world table
local function attach_timers(world)
	--- Lists the timers of one delay, fired and cancelled ones included.
	function world.timers_of(delay)
		local list = {}
		for _, timer in ipairs(world.timers) do
			if timer.delay == delay then list[#list + 1] = timer end
		end
		return list
	end

	--- Returns the newest timer of one delay.
	function world.timer(delay)
		local list = world.timers_of(delay)
		return assert(list[#list], "no timer of " .. tostring(delay) .. " s")
	end

	--- Delivers one timer. The scheduler releases it first unless stop is refused.
	function world.fire(timer, stop_refused)
		if not stop_refused then timer.handle.timer = nil end
		timer.fn()
	end
end

--- Adds the readers of the recorded log lines.
--- @param world table
local function attach_log_readers(world)
	--- Counts the lines of one level holding one literal fragment.
	function world.logged(level, needle)
		local count = 0
		for _, line in ipairs(world.lines) do
			if line.level == level and line.channel == M.CHANNEL and line.text:find(needle, 1, true) then
				count = count + 1
			end
		end
		return count
	end

	--- Counts the callbacks of one name whose raise was contained and logged.
	function world.raised(name)
		local count = 0
		for _, line in ipairs(world.lines) do
			if line.level == "error" and line.text:find(name .. " raised: ", 1, true) == 1 then count = count + 1 end
		end
		return count
	end

	--- Whether one line was logged with exactly this text.
	function world.logged_exactly(level, text)
		for _, line in ipairs(world.lines) do
			if line.level == level and line.channel == M.CHANNEL and line.text == text then return true end
		end
		return false
	end
end

--- Adds the recording callbacks of the caller.
--- @param world table
local function attach_callbacks(world)
	function world.on_success(...) world.successes[#world.successes + 1] = table.pack(...) end
	function world.on_fail() world.failures = world.failures + 1 end
	function world.on_partial(...) world.partials[#world.partials + 1] = (...) end
	function world.on_raw(...) world.raws[#world.raws + 1] = table.pack(...) end

	--- Lists what each success offered to type.
	function world.typed()
		local list = {}
		for _, success in ipairs(world.successes) do
			for _, prediction in ipairs(success[1]) do list[#list + 1] = prediction.to_type end
		end
		return list
	end
end

--- Builds the scripted state the ports read and the contexts they are given.
--- @return table world
local function new_state()
	local world = {
		now = 100, lines = {}, timers = {}, cancels = {}, posts = {}, tasks = {}, paths = {},
		metrics = {}, encoded = {}, removals = 0, observations = 0, cancel_calls = 0,
		after_outcomes = {}, cancel_outcomes = {}, spawn_outcomes = {}, start_outcomes = {},
		terminate_outcomes = {}, observe_outcomes = {}, encode_outcomes = {},
		successes = {}, failures = 0, partials = {}, raws = {},
	}
	world.ctx = {
		stream = { generation = 0, has_chunks = false },
		cancel_streaming = function() world.cancel_calls = world.cancel_calls + 1; return true end,
		completions_endpoint = function() return M.COMPLETIONS_URL end,
		chat_endpoint = function() return M.CHAT_URL end,
		read_active_model_arg = function() return world.active_model end,
		server_model_id = function() return world.server_model end,
		model_hf_path = function() return world.hf_path end,
	}
	return world
end

--- Builds the mutable world the ports read.
--- @return table world
local function new_world()
	local world = new_state()
	attach_timers(world)
	attach_log_readers(world)
	attach_callbacks(world)
	return world
end





-- ==========================
-- ==========================
-- ======= 3/ Loading =======
-- ==========================
-- ==========================

--- Runs one scenario against a freshly loaded real module.
--- @param module_name string
--- @param scenario function Receives (world, module).
--- @param prepare function|nil Changes the world before the module loads.
--- @param retry_policy table|nil { multiplier, temperature step, extra tokens }.
local function run(module_name, scenario, prepare, retry_policy)
	local previous_lfs = rawget(_G, "lfs")
	local world = new_world()
	local ok, detail = xpcall(function()
		helpers.with_stub_scope(OWNED, function()
			if prepare then prepare(world) end
			package.loaded["core.logger.engine.logger"] = make_logger(world)
			package.loaded["core.events.timer_scheduler"] = make_scheduler(world)
			package.loaded["core.process.adapters.shell_runner"] = make_runner(world)
			package.loaded["core.network.adapters.http_client"] = {
				new = function() return M.http_client(world, "own") end,
			}
			package.loaded["metrics.engine"] = world.metrics_engine or {
				log_llm = function(...) world.metrics[#world.metrics + 1] = table.pack(...) end,
			}
			if world.metrics_engine == false then package.loaded["metrics.engine"] = nil end
			-- The parser shim reads its word limits here: 0 means no limit
			package.loaded["ai.engine"] = { DEFAULT_STATE = { llm_min_words = 0, llm_max_words = 0 } }
			package.loaded["ai.engine.settings.profiles"] = {
				resolve_system_prompt = function(profile, count)
					return "prompt of " .. profile.id .. " for " .. tostring(count)
				end,
			}
			-- Load the wrapped adapters under the fresh native stub
			helpers.load_with_stubs("core.fs.adapters.file_system")
			package.loaded["core.fs.adapters.file_system"] =
				make_file_system(world, package.loaded["core.fs.adapters.file_system"])
			local real_json = require("core.fs.adapters.json_codec")
			package.loaded["core.fs.adapters.json_codec"] = setmetatable({
				encode = function(value)
					if next_outcome(world.encode_outcomes) ~= "ok" then return nil, "SCRIPTED_ENCODE" end
					world.encoded[#world.encoded + 1] = value
					return real_json.encode(value)
				end,
			}, { __index = real_json })
			if retry_policy then
				require("ai.engine.api.common").get_retry_policy = function()
					return table.unpack(retry_policy, 1, 3)
				end
			end
			local module = require(module_name)
			world.lines = {}
			scenario(world, module)
		end)
	end, debug.traceback)
	rawset(_G, "lfs", previous_lfs)
	for _, path in ipairs(world.paths) do os.remove(path) end
	if not ok then error(detail, 0) end
end

--- Completes one request with the defaults; a field left nil keeps its default.
--- @param world table
--- @param request table|nil Overrides; false removes a callback.
--- @return table arguments
local function arguments(world, request)
	local args = {
		model = "short-name", system = "", full = "typed context", tail = "", temperature = 0.2, tokens = 8,
		count = 1, batch = false, stats = {},
		on_success = world.on_success, on_fail = world.on_fail, on_partial = world.on_partial,
	}
	for key, value in pairs(request or {}) do args[key] = value end
	return args
end

--- Runs one scenario on the request engine, already initialised unless asked not to.
--- @param scenario function Receives (world, engine).
--- @param options table|nil { uninitialised, prepare }.
function M.inference(scenario, options)
	options = options or {}
	run("ai.engine.api.mlx_inference", function(world, engine)
		if not options.uninitialised then
			engine.init(world.ctx)
			world.lines = {}
		end

		--- Sends one non-streaming request; `request` overrides the defaults.
		function world.post(request)
			local a = arguments(world, request)
			engine.post_and_parse(a.model, a.system, a.full, a.tail, a.temperature, a.tokens, a.count, a.batch,
				a.on_success, a.on_fail, a.stats, a.line_mode, a.on_raw, a.chat)
			return world.posts[#world.posts]
		end

		--- Starts one stream; `request` overrides the defaults.
		function world.stream(request)
			local a = arguments(world, request)
			engine.post_and_parse_streaming(a.model, a.system, a.full, a.tail, a.temperature, a.tokens, a.count,
				a.batch, a.on_success, a.on_fail, a.stats, a.on_partial)
			return world.tasks[#world.tasks]
		end
		scenario(world, engine)
	end, options.prepare)
end

--- Runs one scenario on the dispatcher over recording request functions.
--- @param scenario function Receives (world, fetch).
--- @param options table|nil { uninitialised, dedup, retry_policy }.
function M.fetch(scenario, options)
	options = options or {}
	run("ai.engine.api.mlx_fetch", function(world, fetch)
		world.calls = {}
		local function recorder(transport)
			return function(model, system, full, tail, temperature, tokens, count, batch,
				on_success, on_fail, stats, on_partial)
				world.calls[#world.calls + 1] = {
					transport = transport, model = model, system = system, full = full, tail = tail,
					temperature = temperature, tokens = tokens, count = count, batch = batch,
					succeed = on_success, fail = on_fail, stats = stats, partial = on_partial,
				}
			end
		end
		world.plain, world.streamed = recorder("plain"), recorder("stream")
		if not options.uninitialised then
			fetch.init({ post_and_parse = world.plain, post_and_parse_streaming = world.streamed,
				dedup_enabled = options.dedup })
			world.lines = {}
		end
		scenario(world, fetch)
	end, nil, options.retry_policy)
end

--- Encodes one answer of the completions or of the chat endpoint.
--- @param choice table First choice.
--- @return string body
function M.body(choice)
	return require("core.text.engine.json").encode({ choices = { choice } })
end

--- Encodes one server-sent event carrying a delta.
--- @param delta table
--- @return string event
function M.event(delta)
	return "data: " .. M.body({ delta = delta }) .. "\n\n"
end

M.DONE = "data: [DONE]\n\n"

return M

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

local Fakes = require("tests.support.ai.engine.mlx_adapter_fakes")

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
M.ACTIVE_MODEL_PATH = Fakes.ACTIVE_MODEL_PATH





-- ======================================
-- ======================================
-- ======= 1/ World And Its Clock =======
-- ======================================
-- ======================================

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
	return world
end

--- Adds the clock and the native timer transitions.
--- @param world table
local function add_timers(world)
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
end

--- Adds the log counter and the active-model file writer.
--- @param world table
local function add_observers(world)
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
end





-- ==========================
-- ==========================
-- ======= 2/ Loading =======
-- ==========================
-- ==========================

--- Writes the shared registry a scenario asks for.
--- @param options table Options of M.run().
--- @return string|nil registry_path
local function publish_registry(options)
	if type(options.registry) ~= "string" then return options.registry_path end
	local registry_path = os.tmpname()
	local file = assert(io.open(registry_path, "w"))
	file:write(options.registry)
	file:close()
	return registry_path
end

--- Installs the path resolvers and the storage-backed adapters.
--- @param world table
--- @param options table Options of M.run().
--- @param registry_path string|nil
local function install_files(world, options, registry_path)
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
	package.loaded["core.fs.adapters.storage"] = {
		get = function(key) return world.stored[key] end,
		set = function(key, value) world.stored[key] = value end,
	}
	package.loaded["core.fs.adapters.file_system"] =
		Fakes.make_file_system(world, RealFileSystem)
	package.loaded["core.fs.adapters.json_codec"] = setmetatable({
		encode = function(value)
			world.last_encoded = value
			if Fakes.next_outcome(world.encode_outcomes, "ok") ~= "ok" then return nil, "SCRIPTED_ENCODE" end
			return RealJson.encode(value)
		end,
	}, { __index = RealJson })
	package.loaded["core.events.timer_scheduler"] = Fakes.make_scheduler(world)
	package.loaded["core.process.adapters.shell_runner"] = Fakes.make_runner(world)
	package.loaded["core.network.adapters.http_client"] = {
		new = function()
			local client = Fakes.make_client(world)
			world.clients[#world.clients + 1] = client
			return client
		end,
	}
end

--- Installs the user-facing and lifecycle surfaces.
--- @param world table
local function install_surfaces(world)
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
end

--- Records the calls of one collaborator function.
--- @param sink table Collaborator record holding `calls`.
--- @param name string Function name.
--- @return function
local function recorder(sink, name)
	return function(...)
		sink.calls[#sink.calls + 1] = { name = name, args = table.pack(...) }
		return name .. "-result", "second"
	end
end

--- Installs recording doubles of the request engine and its dispatcher.
--- @param world table
local function install_collaborators(world)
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
end

--- Loads the modules under test and runs the scenario on them.
--- @param world table
--- @param options table Options of M.run().
--- @param scenario function
local function load_and_run(world, options, scenario)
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
end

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
		add_timers(world)
		add_observers(world)
		if options.on_world then options.on_world(world) end
		world.stored = options.stored or {}
		package.loaded["core.logger.engine.logger"] = Fakes.make_logger(world)
		helpers.provide_timings()

		local registry_path = publish_registry(options)
		install_files(world, options, registry_path)
		install_surfaces(world)
		install_collaborators(world)
		local ok, detail = xpcall(load_and_run, debug.traceback, world, options, scenario)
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
-- ======= 3/ Discovery Steps =======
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

--- Drives one started cycle until every route answered 404.
--- @param world table
function M.exhaust_routes(world)
	M.reach_probes(world)
	for _ = 1, 4 do world.probe.requests[#world.probe.requests].answer(404) end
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

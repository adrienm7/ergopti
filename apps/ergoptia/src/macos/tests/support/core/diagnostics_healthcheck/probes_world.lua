--- tests/support/core/diagnostics_healthcheck/probes_world.lua

--- ==============================================================================
--- MODULE: Diagnostics Probes Fixture (macOS)
--- DESCRIPTION:
--- The real probes over a controlled clock, scheduler, HTTP client, native
--- tasks and collaborators, one world table per case.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULE = "diagnostics.ui.healthcheck.probes"

local SCOPE = {
	MODULE, "core.logger.engine.logger", "core.events.timer_scheduler", "core.network.adapters.http_client",
	"core.process.adapters.shell_runner", "core.fs.adapters.json_codec", "ai.engine", "ai.engine.api.mlx",
	"ai.engine.api.ollama", "core.network.engine.pac_check", "core.timing.engine.timings",
	"diagnostics.ui.healthcheck.appleevents", "diagnostics.ui.healthcheck.helpers", "diagnostics.ui.healthcheck.core",
	"diagnostics.engine.healthcheck.configuration",
}

-- The yield between two slices, distinct from every probe timeout
local YIELD = 0.5

-- Each probe's watchdog, in seconds, all distinct so a timer names its probe
local TIMEOUTS = {
	configuration = 1, local_state = 2, github_api = 3, proxy_pac = 4, ai_health = 5, system_details = 6,
	cpu_load = 7, bluetooth = 8, appleevent_transport = 9,
}

--- The schema the run starts from.
--- @return table
local function schema()
	local probes = {}
	for id, seconds in pairs(TIMEOUTS) do probes[id] = { timeout_ms = seconds * 1000 } end
	probes.github_api.url = "https://api.invalid/limit"
	probes.ai_health.paths = { ollama = "/api/version", mlx = "/v1/models" }
	probes.cpu_load.sample_ms = 250
	return { probes = probes, phase_a_budget_ms = 10 }
end

--- A fresh recording world.
--- @return table
local function new_world()
	local world = {
		now = 100, timers = {}, requests = {}, tasks = {}, errors = {}, dones = {}, published = {}, clients = {},
		llm = true, backend = "ollama", refuse = {}, client_cancels = 0, context_calls = {}, steps = {},
		sections = { local_state = true }, detailed = false,
	}
	return world
end

--- The logger, the clock, the sampler and the scheduler.
--- @param world table
local function install_native(world)
	package.loaded["core.logger.engine.logger"] = {
		trace = function() end, debug = function() end,
		done = function(_, message, ...) world.dones[#world.dones + 1] = string.format(message, ...) end,
		error = function(_, message, ...) world.errors[#world.errors + 1] = string.format(message, ...) end,
	}
	hs = {
		timer = { absoluteTime = function() return world.now * 1e6 end },
		processInfo = { processID = 77 },
		host = { cpuUsage = function(period, callback)
			world.sampler = { period = period, callback = callback, stopped = 0, done = false }
			if world.sampler_shape == "none" then return nil end
			local sampler = world.sampler
			local handle = { stop = function() sampler.stopped = sampler.stopped + 1 end }
			if world.sampler_shape ~= "no_finished" then handle.finished = function() return sampler.done end end
			return handle
		end },
	}
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			local timer = { delay = delay, callback = callback, cancels = 0 }
			world.timers[#world.timers + 1] = timer
			return timer, not world.refuse[delay]
		end,
		cancel = function(timer)
			timer.cancels = timer.cancels + 1
			return not (world.stop_refused and world.stop_refused[timer.delay])
		end,
		onSettled = function(timer, callback)
			timer.on_settled = callback
			return not world.observer_refused
		end,
	}
end

--- The HTTP client and the native tasks.
--- @param world table
local function install_io(world)
	package.loaded["core.network.adapters.http_client"] = { new = function(options)
		local client = {}
		function client.get(url, headers, callback)
			world.requests[#world.requests + 1] = { url = url, headers = headers, callback = callback,
				timeout_ms = options.timeout_ms }
			if world.get_throws then error(world.get_throws, 0) end
		end
		function client.cancel()
			world.client_cancels = world.client_cancels + 1
			if world.cancel_throws then error("controlled client cancel", 0) end
		end
		return client
	end }
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(executable, args, on_done)
		local task = { executable = executable, args = args, on_done = on_done, terminated = 0 }
		world.tasks[executable] = task
		return {
			start = function() return not world.unstartable end,
			terminate = function() task.terminated = task.terminated + 1 end,
		}
	end }
end

--- The decoders, backends and probe collaborators.
--- @param world table
local function install_services(world)
	package.loaded["core.fs.adapters.json_codec"] = { decode = Json.decode }
	package.loaded["ai.engine"] = {
		get_runtime_llm_enabled = function() return world.llm end,
		get_backend = function() return world.backend end,
	}
	package.loaded["ai.engine.api.mlx"] = { get_base_url = function() return "http://mlx" end }
	package.loaded["ai.engine.api.ollama"] = { get_base_url = function() return "http://ollama" end }
	package.loaded["core.network.engine.pac_check"] = {
		url_from_scutil = function(text) world.scutil = text return world.pac_url end,
		judge = function(status, content, failure)
			world.judged = { status, content, failure }
			return world.pac_state, "verdict"
		end,
		with_direct_fallback = function(text) return text .. " → direct" end,
	}
	package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
		assert(section == "ui" and key == "healthcheck_probe_yield_ms")
		return YIELD
	end }
	package.loaded["diagnostics.ui.healthcheck.appleevents"] = { body = function(config)
		world.appleevent_config = config
		return function(done, on_cancel)
			world.appleevent_done = done
			on_cancel(function() end)
			return world.actor
		end
	end }
	local collectors = require("diagnostics.ui.healthcheck.helpers")
	collectors.configuration_context = function(given_schema, overrides)
		world.context_calls[#world.context_calls + 1] = { given_schema, overrides }
		return "context"
	end
	package.loaded["diagnostics.engine.healthcheck.configuration"] = { probe = function(context)
		assert(context == "context")
		if world.configuration_throws then error("broken reader\nsecond line", 0) end
		return { state = "ok" }, { configuration = "rows" }
	end }
	package.loaded["diagnostics.ui.healthcheck.core"] = { local_state_steps = function(given)
		world.step_snapshot = given
		return world.steps, world.sections
	end }
end

--- Runs body over the real probes and recording ports.
--- @param body function(Probes, world)
local function with_probes(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = new_world()
		install_native(world)
		install_io(world)
		install_services(world)
		body(require(MODULE), world)
	end)
end

--- One case over a fresh module.
--- @param name string
--- @param body function(Probes, world)
local function case(name, body)
	helpers.it(name, function() with_probes(body) end)
end

--- Starts a run and records what it publishes.
--- @return table run
local function start(Probes, world, options)
	world.schema = schema()
	world.snapshot = {
		detailed = world.detailed,
		sections = { paths = { logs_dir = world.logs_dir }, peripherals = world.peripherals or {} },
	}
	return Probes.start(world.schema, world.snapshot, function(id, result, sections)
		world.published[id] = { result = result, sections = sections, count = (world.published[id] or { count = 0 }).count + 1 }
	end, options)
end

--- The timer armed with one delay, the latest first.
--- @return table|nil
local function timer_of(world, delay)
	for index = #world.timers, 1, -1 do
		if world.timers[index].delay == delay then return world.timers[index] end
	end
	return nil
end

--- The HTTP request of one URL prefix.
--- @return table|nil
local function request_of(world, prefix)
	for _, request in ipairs(world.requests) do
		if request.url:sub(1, #prefix) == prefix then return request end
	end
	return nil
end

--- Fires every yield timer armed so far (configuration, then local state).
local function run_yields(world)
	local pending = {}
	for _, timer in ipairs(world.timers) do
		if timer.delay == YIELD and not timer.fired then pending[#pending + 1] = timer end
	end
	for _, timer in ipairs(pending) do
		timer.fired = true
		timer.callback()
	end
end

return {
	YIELD = YIELD, case = case, start = start, timer_of = timer_of, request_of = request_of,
	run_yields = run_yields,
}

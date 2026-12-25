--- tests/support/ai/agt_runtime_host_fixture.lua

--- ==============================================================================
--- MODULE: Fake Runtime Host
--- DESCRIPTION:
--- A macOS host for runtimes/control and runtimes/mtplx: files, processes,
--- loopback answers and manual timers, reading the shipped shared data unless a
--- test replaces one file.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local M = {}

local MODULES = {
	"ai.engine.runtimes.control", "ai.engine.runtimes.mtplx", "ai.engine.runtimes.server_lifecycle",
	"ai.engine.local_servers.model_catalogue", "ai.engine.benchmark_core", "ai.adapters.runtime_host",
	"ai.engine.local_servers.mlx_deps_checker", "ai.engine.api.ollama", "ai.engine.api.network_env",
	"core.logger.engine.logger",
}

--- Adds what the host says about the machine.
local function machine(host)
	function host.arch() return host.arch_value end
	function host.os_major() return host.major end
	function host.pid() return 4242 end
	function host.getenv(name) return host.env[name] end
	function host.driver_root() return host.root end
	function host.mode(path) return host.files[path] end
end

--- Adds the shared data, from the tree unless a test holds its content.
local function shared_data(host)
	local paths = require("core.fs.engine.paths")
	function host.shared_path(relative)
		return host.contents[relative] ~= nil and relative or paths.shared(relative)
	end
	function host.read_file(path)
		local held = host.contents[path]
		if held ~= nil then return held or nil end
		local handle = assert(io.open(path, "rb"))
		local content = handle:read("*a")
		handle:close()
		return content
	end
end

--- Adds processes, loopback answers and timers a test fires itself.
local function activity(host)
	function host.spawn(spec, on_exit, on_line)
		if host.spawn_error then return nil, host.spawn_error end
		local child = { spec = spec, on_exit = on_exit, on_line = on_line, signals = {} }
		local function signal(name)
			child.signals[#child.signals + 1] = name
			return true
		end
		host.spawned[#host.spawned + 1] = child
		return { terminate = function() return signal("TERM") end, kill = function() return signal("KILL") end }
	end
	function host.after(seconds, fn)
		local timer = { seconds = seconds, fn = fn }
		host.timers[#host.timers + 1] = timer
		return function() timer.cancelled = true end
	end
	function host.probe(url, on_result)
		host.probed[#host.probed + 1] = url
		local answer = host.answers[url] or { 0 }
		on_result(answer[1], answer[2])
	end
	function host.post(url, body, on_result)
		host.posts[#host.posts + 1] = { url = url, body = body }
		on_result(host.post_status, "{}")
	end
end

--- @return table host A supported Apple silicon Mac with nothing installed.
function M.host()
	local host = {
		arch_value = "arm64", major = 15, env = { HOME = "/Users/me" }, root = "/drv", files = {},
		contents = {}, spawned = {}, probed = {}, answers = {}, timers = {}, posts = {}, post_status = 200,
	}
	machine(host)
	shared_data(host)
	activity(host)
	return host
end

--- Loads the real control and MTPLX owner with a recording logger.
--- @param scenario function Receives (world) { host, logs, Mtplx, Control }.
function M.with(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = { host = M.host() }
		local logger
		logger, world.logs = LogFixture.new()
		package.loaded["core.logger.engine.logger"] = logger
		world.Mtplx = require("ai.engine.runtimes.mtplx")
		world.Control = require("ai.engine.runtimes.control")
		world.Mtplx.set_host(world.host)
		scenario(world)
	end)
end

return M

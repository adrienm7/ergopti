--- tests/unit/ai/engine/runtime/serving/test_serversc_composition_service.lua

--- ==============================================================================
--- MODULE: Runtime Composition Service Ports
--- DESCRIPTION:
--- The ports that start the owned daemon and admit its first answer: the exact
--- environment it receives, the sign-in relay around it, and what an answer
--- must prove before the runtime counts as ready.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.composition_ports_world")

local eq = helpers.assert_eq
local PROXY = "ai.engine.ollama.managed_ollama_proxy"
local URL = "http://127.0.0.1:12345/api/version"

--- A complete managed network whose relay wraps the daemon's own command.
local function network()
	return { policy = { name = "policy" }, lookup = function() end, timeout_ms = 7, origins = { "origin" },
		probe = function() end, relay_address = function() end, probe_timeout_ms = 3,
		relay = {
			policy = { run_args = function(...) return { ... } end },
			executable = function() return "/opt/relay" end, timings = function() return { dial_ms = 11 } end,
		} }
end
--- Composes with the proxy stage replaced by a recording one.
--- @return table ports
--- @return table|nil bound What the stage was built with.
local function compose(world)
	local bound
	local ports = World.with_modules({ [PROXY] = {
		VARIABLE = "HTTPS_PROXY", VARIABLES = { "HTTPS_PROXY", "NO_PROXY" },
		new = function(proxy_deps)
			bound = proxy_deps
			return function(...) world.proxy_call = { ... }; return "proxy operation" end
		end,
	} }, function() return World.compose(world).ports end)
	return ports, bound
end
local function serve(world, options)
	local request = { authorized = world.authorized, owner = "service owner", host = "127.0.0.1:12345" }
	for key, value in pairs(options or {}) do request[key] = value end
	return compose(world).start_service("/managed/daemon", { "serve" }, request, world.done)
end

local function refused(world, operation, reason)
	eq(world.answers, { { ok = false, error = reason } })
	eq(operation.started, false)
	helpers.assert_nil(world.started)
end

helpers.describe("runtime composition: owned daemon", function()
	helpers.it("receives the user's environment, then its own rows", function()
		local world = World.new()
		world.environment = { "PATH=/usr/bin", "OLLAMA_HOST=0.0.0.0:1", "EMPTY=", "OLLAMA_NO_CLOUD=0", "ARGS=a=b" }
		eq(serve(world), world.service)
		eq(world.started, { program = "/managed/daemon", args = { "serve" }, done = world.done, options = {
			owner = "service owner", authorized = world.authorized, timeout_ms = false, capture_tail = true,
			env = { "PATH=/usr/bin", "EMPTY=", "ARGS=a=b", "OLLAMA_HOST=127.0.0.1:12345", "OLLAMA_NO_CLOUD=1" } } })
		eq(world.answers, {})
	end)
	helpers.it("starts nothing when the source is withdrawn at any check", function()
		-- At the request, while the environment is read, and once it is composed.
		local reasons = { "runtime_source_changed", "runtime_environment_unavailable", "runtime_source_changed" }
		for at, reason in ipairs(reasons) do
			local world = World.new()
			world.lost_at = at
			refused(world, serve(world), reason)
		end
	end)
	helpers.it("refuses an environment it cannot pass on exactly", function()
		local broken = { false, { "NOVALUE" }, { "=value" }, { "A=\0b" }, { "A=b", "B=b\0" }, { 7 },
			{ [0] = "A=b" }, { [-1] = "A=b" }, { [1.5] = "A=b" }, { A = "A=b" } }
		for index, environment in ipairs(broken) do
			local world = World.new()
			world.environment = environment
			local operation = serve(world)
			eq(world.answers, { { ok = false, error = "runtime_environment_unavailable" } }, "case " .. index)
			refused(world, operation, "runtime_environment_unavailable")
		end
	end)
	helpers.it("binds only a port nobody listens on", function()
		local world = World.new()
		world.listening = { ["99"] = true }
		refused(world, serve(world), "runtime_port_occupied")
		eq(world.listened, 12345)
		eq(world.logged("warn", "already listens on port 12345"), 1)
		for reason, expected in pairs({ table_unreadable = "table_unreadable", [false] = "runtime_listener_unreadable" }) do
			world = World.new()
			world.listening, world.listening_reason = nil, reason or nil
			refused(world, serve(world), expected)
		end
	end)
end)

helpers.describe("runtime composition: proxy stage", function()
	helpers.it("requires every binding of the managed network", function()
		local bindings = { { "policy" }, { "lookup" }, { "timeout_ms" }, { "origins" }, { "relay" },
			{ "relay", "executable" }, { "relay", "timings" } }
		for _, path in ipairs(bindings) do
			local world = World.new()
			world.network = network()
			local owner = #path == 2 and world.network[path[1]] or world.network
			owner[path[#path]] = "unusable"
			local ok, detail = pcall(compose, world)
			eq(ok, false, table.concat(path, "."))
			helpers.assert_contains(tostring(detail), "managed network port unavailable")
		end
		local world = World.new()
		world.network = "network"
		eq(pcall(compose, world), false)
	end)
	helpers.it("binds the stage to the network and hands its call over", function()
		local world = World.new()
		local bound = network()
		world.network = bound
		local ports, deps = compose(world)
		eq(type(deps.environment), "function")
		eq(deps.environment(), world.environment)
		deps.environment = nil
		eq(deps, { policy = bound.policy, lookup = bound.lookup, timeout_ms = 7, owner = "ollama-runtime-proxy",
			origins = bound.origins, relay = bound.relay, probe = bound.probe, relay_address = bound.relay_address,
			probe_timeout_ms = 3 })
		eq(ports.network(world.budget, world.authorized, world.done), "proxy operation")
		eq(world.proxy_call, { world.budget, world.authorized, world.done })
	end)
	helpers.it("runs the daemon under the relay a sign-in needs", function()
		local world = World.new()
		world.network = network()
		serve(world, { relay = { upstream = "http://proxy:1" } })
		eq(world.started.program, "/opt/relay")
		eq(world.started.args, { "http://proxy:1", { "HTTPS_PROXY" }, { dial_ms = 11 }, "/managed/daemon", { "serve" } })
	end)
	helpers.it("starts nothing without a usable relay", function()
		local cases = {
			{ relay = { upstream = "http://proxy:1" }, change = function(world) world.network = nil end },
			{ relay = { upstream = "http://proxy:1" }, change = function(world)
				world.network.relay.executable = function() return nil end
			end },
			{ relay = { upstream = "http://proxy:1" }, change = function(world)
				world.network.relay.policy.run_args = function() return nil end
			end },
			{ relay = "http://proxy:1", change = function() end },
		}
		for _, case in ipairs(cases) do
			local world = World.new()
			world.network = network()
			case.change(world)
			refused(world, serve(world, { relay = case.relay }), "runtime_proxy_relay_unavailable")
		end
	end)
end)

--- Asks the version, after starting the daemon unless told otherwise.
local function answered(world, answer, unstarted)
	local ports = compose(world)
	if not unstarted then
		ports.start_service("/managed/daemon", { "serve" },
			{ authorized = world.authorized, host = "127.0.0.1:12345" }, function() end)
	end
	ports.probe(URL, world.budget, world.authorized, world.done)
	world.request.done(answer)
	return world
end
local PINNED = { ok = true, status = 200, body = '{"version":"1.2.3"}' }

helpers.describe("runtime composition: readiness", function()
	helpers.it("asks the loopback over plain HTTP, following nothing", function()
		local world = World.new()
		eq(compose(world).probe(URL, world.budget, world.authorized, world.done).name, "http")
		eq(world.request.url, URL)
		eq(world.request.headers, {})
		eq(world.request.options, { timeout_ms = 25, owner = "ollama-runtime-version", follow_redirects = false,
			https_only = false, authorized = world.authorized })
	end)
	helpers.it("sends nothing out of budget or without its source", function()
		for reason, change in pairs({ runtime_timeout = { left = 0 }, runtime_source_changed = { lost_at = 1 } }) do
			local world = World.new()
			for key, value in pairs(change) do world[key] = value end
			compose(world).probe(URL, world.budget, world.authorized, world.done)
			eq(world.answers, { { ok = false, error = reason } })
			helpers.assert_nil(world.request)
		end
	end)
	helpers.it("proves the socket by the port asked and the daemon's own process", function()
		eq(answered(World.new(), PINNED).owned, { port = 12345, pid = 4242 })
		eq(answered(World.new(), PINNED, true).owned, { port = 12345 })
		local world = World.new()
		world.service_pid = nil
		eq(answered(world, PINNED).owned, { port = 12345 })
	end)
	helpers.it("names a foreign server without stopping the daemon", function()
		local world = World.new()
		world.owner, world.owner_reason = false, "listener_foreign"
		answered(world, PINNED)
		eq(world.answers, { { ok = false, error = "runtime_listener_foreign" } })
		eq(world.logged("warn", "port 12345 answered that is not the managed Ollama (listener_foreign)"), 1)
		helpers.assert_nil(world.cancelled)
	end)
end)

helpers.describe("runtime composition: the pinned version", function()
	helpers.it("stops a daemon of another version and names both", function()
		local world = answered(World.new(), { ok = true, status = 200, body = '{"version":"9.9.9"}' })
		eq(world.answers, { { ok = false, error = "runtime_version_mismatch" } })
		eq(world.cancelled, world.service)
		eq(world.logged("error", "answered version 9.9.9, not the pinned 1.2.3"), 1)
		helpers.assert_nil(world.stale_plan)
	end)
	helpers.it("stops a daemon whose pinned version is no longer known", function()
		for _, plan in ipairs({ { parent = World.RELEASE }, "plan" }) do
			local world = World.new()
			world.plan = plan
			answered(world, PINNED)
			eq(world.answers, { { ok = false, error = "runtime_version_mismatch" } })
			eq(world.logged("error", "not the pinned false"), 1)
		end
	end)
	helpers.it("retires earlier releases only when there are some", function()
		local world = answered(World.new(), PINNED)
		eq(world.answers, { PINNED })
		eq(world.stale_plan, world.plan)
		eq(world.removed, {})
		world = World.new()
		world.stale = { "/data/runtimes/earlier" }
		answered(world, PINNED)
		eq(#world.removed, 1)
		eq(world.removed[1].paths, world.stale)
	end)
	helpers.it("is ready even when earlier releases cannot be listed", function()
		local world = World.new()
		world.stale, world.stale_reason = nil, "scan_refused"
		answered(world, PINNED)
		eq(world.answers, { PINNED })
		eq(world.logged("warn", "could not be listed (scan_refused)"), 1)
	end)
end)

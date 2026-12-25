--- tests/unit/diagnostics/adapters/field_check_ports/test_field_check_ports_network.lua

--- ==============================================================================
--- MODULE: Field Check Ports Network Helpers (macOS)
--- DESCRIPTION:
--- The arguments, deadlines and refusals of the network helpers started by
--- diagnostics/adapters/field_check_ports.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_check_ports_fixture")

local with_ports = Fixture.with_ports
local lease = Fixture.lease





-- ==================================
-- ==================================
-- ======= 1/ Network Helpers =======
-- ==================================
-- ==================================

helpers.describe("field check ports: native network helper", function()
	local function python(path) return { resolve = function() return path end } end

	helpers.it("runs the managed check script with the arguments and deadline of each mode", function()
		with_ports({ ["ai.adapters.python_interpreter"] = python("/py") }, function(module, world)
			local ports = module.new()
			local answers = {}
			ports.network_chain(function(code, out) answers[#answers + 1] = { code, out } end)
			ports.host_heads(function() end)
			ports.blob_host("llama:1b", function() end)
			helpers.assert_eq(#world.spawns, 3)
			for _, call in ipairs(world.spawns) do
				helpers.assert_eq(call.executable, "/py")
				helpers.assert_eq(call.args[1], "-B")
				helpers.assert_true(call.args[2]:sub(-#"/ai/engine/bootstrap/managed_network_check.py")
					== "/ai/engine/bootstrap/managed_network_check.py", call.args[2])
				helpers.assert_nil(call.args[2]:find("diagnostics/adapters", 1, true))
				local script = io.open(call.args[2], "rb")
				helpers.assert_not_nil(script, "the script path names the shipped file: " .. call.args[2])
				script:close()
			end
			helpers.assert_eq(#world.spawns[1].args, 2)
			helpers.assert_eq({ world.spawns[2].args[3], #world.spawns[2].args }, { "--hosts", 3 })
			helpers.assert_eq({ world.spawns[3].args[3], world.spawns[3].args[4] }, { "--ollama-blob", "llama:1b" })
			helpers.assert_eq({ world.timers[1].seconds, world.timers[2].seconds, world.timers[3].seconds },
				{ 40, 100, 40 })
			world.spawns[1].done(0, "report", "")
			helpers.assert_eq(answers, { { 0, "report" } })
		end)
	end)

	helpers.it("answers nil without a child when there is no native Python", function()
		with_ports({ ["ai.adapters.python_interpreter"] = python(nil) }, function(module, world)
			local answers = {}
			module.new().network_chain(function(code, out) answers[#answers + 1] = { code = code, out = out } end)
			helpers.assert_eq(answers, { { out = "" } })
			helpers.assert_eq(#world.spawns, 0)
			helpers.assert_eq(world.warnings, { "Network helper unavailable: no native Python." })
		end)
	end)
end)

helpers.describe("field check ports: route plan", function()
	local function env(origins, budget)
		return { route_origins = function(kind) assert(kind == "ollama"); return origins end,
			route_lookup_budget_seconds = function() return budget end }
	end
	local function plan(network, launcher, drive)
		local answer, spawned
		with_ports({ ["ai.engine.api.network_env"] = network, ["keyboard.adapters.karabiner.lease_helper"] = lease(launcher) },
			function(module, world)
				module.new().route_plan(function(value) answer = value end)
				if drive then drive(world) end
				spawned = world
			end)
		return answer, spawned
	end

	helpers.it("runs the launcher with its identity and a deadline past the lookup budget", function()
		local _, world = plan(env({ "https://one" }, 20), "/launcher")
		helpers.assert_eq(world.spawns[1].executable, "/launcher")
		helpers.assert_eq(world.spawns[1].environment, { IDENTITY = "launcher" })
		helpers.assert_eq(world.timers[1].seconds, 25)
	end)

	helpers.it("names missing origins or budget before the launcher", function()
		helpers.assert_eq(plan(env(nil, 20), nil), { failure = "route-origins-unavailable" })
		helpers.assert_eq(plan(env({ "https://one" }, nil), "/launcher"), { failure = "route-origins-unavailable" })
	end)

	helpers.it("stops at a carriage return and refuses the route of a failed lookup", function()
		local answer = plan(env({ "https://one" }, 20), "/launcher", function(world)
			world.spawns[1].done(0, "ROUTE direct\r\nnoise", "")
		end)
		helpers.assert_eq(answer, { entries = { { origin = "https://one", route = "direct" } } })
		answer = plan(env({ "https://one" }, 20), "/launcher", function(world)
			world.spawns[1].done(1, "ROUTE direct\n", "STAGE other\n")
		end)
		helpers.assert_eq(answer, { failure = "lookup_failed" })
	end)
end)

helpers.describe("field check ports: relay probe", function()
	local function probe(network, policy_args, launcher)
		local answers, seen = {}, {}
		local policy = network and { authority = function(origin) seen.origin = origin; return "host:443" end,
			probe_args = function(upstream, authority, limits)
				seen.upstream, seen.authority, seen.limits = upstream, authority, limits
				return policy_args
			end,
			read_probe = function(code, output) return { code = code, output = output }, "why" end }
		with_ports({
			["ai.engine.api.network_env"] = { proxy_auth_relay = function() return policy end,
				route_origins = function() return network and network.origins end },
			["keyboard.adapters.karabiner.lease_helper"] = lease(launcher),
			["core.network.engine.proxy_auth_relay_core"] = { EXECUTABLE_NAME = "relay-bin", NOT_INSTALLED = "not_installed" },
			["core.timing.engine.timings"] = { ms = function(domain, key) return domain .. ":" .. key end,
				sec = function(domain, key) seen.sec = domain .. ":" .. key; return 31 end },
			["core.fs.adapters.file_system"] = { exists = function(path) seen.path = path; return true end },
		}, function(module, world)
			module.new().relay_probe("http://up:1", function(answer, reason)
				answers[#answers + 1] = { answer = answer, reason = reason }
			end)
			seen.world = world
			if world.spawns[1] then world.spawns[1].done(0, "verdict", "") end
		end)
		return answers, seen
	end

	helpers.it("probes the first origin with the shared timeouts and hands back the policy's answer", function()
		local answers, seen = probe({ origins = { "https://first", "https://second" } }, { "probe", "x" }, "/A/B/launcher")
		helpers.assert_eq(seen.path, "/A/B/relay-bin")
		helpers.assert_eq(seen.origin, "https://first")
		helpers.assert_eq(seen.upstream, "http://up:1")
		helpers.assert_eq(seen.authority, "host:443")
		helpers.assert_eq(seen.limits, { dial_ms = "adapters:proxy_relay_dial_timeout_ms",
			handshake_ms = "adapters:proxy_relay_handshake_timeout_ms" })
		helpers.assert_eq(seen.sec, "adapters:proxy_relay_probe_timeout_ms")
		helpers.assert_eq(seen.world.spawns[1].executable, "/A/B/relay-bin")
		helpers.assert_eq(seen.world.spawns[1].args, { "probe", "x" })
		helpers.assert_eq(seen.world.timers[1].seconds, 31)
		helpers.assert_eq(answers, { { answer = { code = 0, output = "verdict" }, reason = "why" } })
	end)

	helpers.it("is unavailable without a policy, origins or arguments", function()
		for _, case in ipairs({ { false, { "a" } }, { { origins = nil }, { "a" } }, { { origins = { "o" } }, nil } }) do
			local answers, seen = probe(case[1] or nil, case[2], "/A/B/launcher")
			helpers.assert_eq(answers, { { reason = "relay_unavailable" } })
			helpers.assert_eq(#seen.world.spawns, 0)
		end
	end)
end)

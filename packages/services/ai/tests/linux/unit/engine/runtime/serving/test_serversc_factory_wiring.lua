--- tests/unit/ai/engine/runtime/serving/test_serversc_factory_wiring.lua

--- ==============================================================================
--- MODULE: Native Runtime Factory Wiring
--- DESCRIPTION:
--- Builds the native runtime composition over named doubles of every owner: the
--- owner each port receives, the reason of each native refusal, the environment
--- rows a child starts with and what the install window is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_modules = require("tests.support.ai.engine.runtime.composition_ports_world").with_modules

local eq = helpers.assert_eq
local FACTORY = "ai.engine.local_servers.runtime_factory"

--- What each loader answers in a healthy session, and the order they are asked.
local LOADERS = {
	{ "resolver", "resolver" }, { "serve_environment", "serve rows" }, { "proxy_policy", "proxy policy" },
	{ "origins", "origin inventory" }, { "relay_policy", "relay policy" },
}

local function loader_modules(world)
	local function load(name)
		return function(argument)
			world.loaded[#world.loaded + 1] = name
			world.arguments[name] = argument
			if world.refused == name then return nil, name .. " refused" end
			return world.values[name]
		end
	end
	return {
		["ai.engine.ollama.install_resolver"] = { new = load("resolver") },
		["ai.engine.ollama.managed_ollama_environment"] = { load = load("serve_environment") },
		["core.network.engine.proxy_policy"] = { load = load("proxy_policy") },
		["core.network.engine.route_origins"] = { client = load("origins") },
		["core.network.engine.proxy_auth_relay"] = { load = load("relay_policy"), probe = "relay probe",
			executable = "relay executable", timings = function() return { probe_ms = 9 } end },
	}
end

local function owner_modules(world)
	local function built(name)
		return { new = function(...)
			world.built[name] = { ... }
			return name .. " owner"
		end }
	end
	return {
		luv = world.native,
		["core.timing.engine.timings"] = { ms = function(section, key) return section .. "." .. key end },
		["ai.engine.local_servers.runtime_source"] = built("source"),
		["ai.engine.policy.process_port"] = built("process"),
		["ai.engine.local_servers.owned_timer"] = built("timer"),
		["ai.engine.local_servers.runtime_composition"] = { new = function(deps)
			world.deps = deps
			return "controller"
		end },
		["settings.engine.paths"] = { config = function(name) return "/config/" .. name end },
		["ai.engine.ollama.installed_runtime"] = { capture = function(owner)
			world.captured = owner
			return "verdict"
		end },
		["ai.engine.ollama.install_files"] = { free_bytes = function(...)
			world.measured = { ... }
			return 77, "why"
		end },
		["ai.engine.ollama.install_error_messages"] = { for_installer = function(result)
			world.explained = { result = result }
			return "refusal key"
		end },
		["core.i18n.engine.i18n"] = { get = function(key) return "text of " .. key end },
		["core.network.adapters.system_proxy"] = { lookup_owned = "proxy lookup" },
		["core.network.adapters.tcp_probe"] = { probe = "tcp probe", relay_address = "relay address" },
		["updater.ui.download_window.install_progress"] = { open = function(...)
			world.opened = { ... }
			return world.window
		end },
	}
end

--- Owners the factory only hands over, told apart by their module.
local PASSED = {
	"ai.engine.preferences", "core.text.engine.toml_codec.writer", "menu.engine.manifest_reader",
	"core.lifecycle.engine.native_worker_owner", "core.process.adapters.owned_process",
	"core.timing.engine.native_timer", "updater.engine.archive_output", "ai.engine.ollama.install_admission",
	"ai.engine.ollama.install_phase", "core.network.adapters.http_client", "ai.engine.ollama.listener_owner",
	"ai.engine.ollama.runtime_seal", "ai.engine.ollama.runtime_retention",
}

--- Runs a body over a factory built in a controlled session.
--- @param change function|nil Adjusts the world before the construction.
--- @param body function Receives the world, the owner and the refusal reason.
local function session(change, body)
	local world = { loaded = {}, arguments = {}, built = {}, values = {}, passed = {}, environment = {} }
	for _, loader in ipairs(LOADERS) do world.values[loader[1]] = loader[2] end
	world.native = { os_environ = function() return world.environment end }
	world.engine = { backend_key = "backend key" }
	if change then change(world) end
	local doubles = loader_modules(world)
	for name, double in pairs(owner_modules(world)) do doubles[name] = double end
	for _, name in ipairs(PASSED) do
		world.passed[name] = { module = name }
		doubles[name] = world.passed[name]
	end
	with_modules(doubles, function()
		local owner, reason = helpers.fresh_module(FACTORY).new(world.engine, "profiles")
		body(world, owner, reason)
	end)
end

helpers.describe("runtime factory: native refusals", function()
	helpers.it("answers the reason of the first owner that is unavailable, building nothing", function()
		for index, loader in ipairs(LOADERS) do
			session(function(world) world.refused = loader[1] end, function(world, owner, reason)
				helpers.assert_nil(owner, loader[1])
				eq(reason, loader[1] .. " refused")
				eq(#world.loaded, index)
				eq(world.built, {})
				helpers.assert_nil(world.deps)
			end)
		end
	end)
end)

helpers.describe("runtime factory: wiring", function()
	helpers.it("gives the source its preference, profile and engine owners", function()
		session(nil, function(world, owner, reason)
			helpers.assert_nil(reason)
			eq(world.built.source, { {
				preferences = world.passed["ai.engine.preferences"], profiles = "profiles",
				writer = world.passed["core.text.engine.toml_codec.writer"],
				manifest = world.passed["menu.engine.manifest_reader"],
				engine = world.engine, backend_key = "backend key", path = "/config/config.toml" } })
			eq(owner.source, "source owner")
			eq(owner.controller, "controller")
			eq(world.arguments.origins, "ollama")
		end)
	end)
	helpers.it("builds one process bridge and one timer over the native loop", function()
		session(nil, function(world)
			eq(world.built.process, { world.passed["core.lifecycle.engine.native_worker_owner"],
				world.passed["core.process.adapters.owned_process"], world.native, "llm.poll_interval_ms" })
			eq(world.built.timer, { world.native, world.passed["core.timing.engine.native_timer"] })
			eq(world.deps.process, "process owner")
			eq(world.deps.owned_timer, "timer owner")
		end)
	end)
	helpers.it("hands every install and serve owner to the composition", function()
		session(nil, function(world)
			local deps, passed = world.deps, world.passed
			eq(deps.source, "source owner")
			eq(deps.resolver, "resolver")
			eq(deps.serve_environment, "serve rows")
			eq(deps.archive_factory, passed["updater.engine.archive_output"])
			eq(deps.admission, passed["ai.engine.ollama.install_admission"])
			eq(deps.install_phase, passed["ai.engine.ollama.install_phase"])
			eq(deps.http, passed["core.network.adapters.http_client"])
			eq(deps.listeners, passed["ai.engine.ollama.listener_owner"])
			eq(deps.seal, passed["ai.engine.ollama.runtime_seal"])
			eq(deps.retention, passed["ai.engine.ollama.runtime_retention"])
			eq(deps.timings, require("core.timing.engine.timings"))
			eq(deps.file_factory, require("ai.engine.ollama.install_files"))
			eq(deps.installed, require("ai.engine.ollama.installed_runtime"))
		end)
	end)
	helpers.it("binds the managed network and its sign-in relay", function()
		session(nil, function(world)
			local network = world.deps.network
			eq(network.relay.timings().probe_ms, 9)
			network.relay.timings = nil
			eq(network, { policy = "proxy policy", lookup = "proxy lookup", origins = "origin inventory",
				timeout_ms = "llm.managed_proxy_lookup_timeout_ms", probe = "tcp probe", relay_address = "relay address",
				probe_timeout_ms = "llm.managed_proxy_probe_timeout_ms",
				relay = { policy = "relay policy", probe = "relay probe", executable = "relay executable", timeout_ms = 9 } })
		end)
	end)
	helpers.it("measures free space with the native loop", function()
		session(nil, function(world)
			local free, reason = world.deps.free_space.free_bytes("/volume")
			eq({ free, reason }, { 77, "why" })
			eq(world.measured, { world.native, "/volume" })
		end)
	end)
	helpers.it("resolves the installed runtime only when asked", function()
		session(nil, function(world, owner)
			helpers.assert_nil(world.captured)
			eq(owner.resolve(), "verdict")
			eq(world.captured, "resolver")
		end)
	end)
end)

helpers.describe("runtime factory: child environment", function()
	local function rows(environment)
		local answer
		session(nil, function(world)
			world.environment = environment
			answer = world.deps.environment()
		end)
		return answer
	end
	helpers.it("lists the live environment as sorted rows", function()
		eq(rows({ PATH = "/usr/bin", A = "x=y", EMPTY = "" }), { "A=x=y", "EMPTY=", "PATH=/usr/bin" })
		eq(rows({}), {})
	end)
	helpers.it("answers nothing for an environment it cannot spell exactly", function()
		local broken = { "PATH=/usr/bin", { [1] = "PATH" }, { A = 1 }, { ["A=B"] = "c" }, { ["=A"] = "c" } }
		for index, environment in ipairs(broken) do
			helpers.assert_nil(rows(environment), "case " .. index)
		end
		helpers.assert_nil(rows(nil), "unreadable")
	end)
end)

helpers.describe("runtime factory: install window", function()
	--- Opens the window, reports one outcome and answers what it was told.
	local function told(result)
		local answer
		session(function(world)
			world.window = { transfer = "transfer", finished = function(...) answer = { count = select("#", ...), ... } end }
		end, function(world)
			local port = world.deps.install_window({ version = "1.2.3" })
			eq(world.opened, { "ollama_install", "Ollama 1.2.3", "ollama.install_subtitle" })
			eq(port.transfer, "transfer")
			port.finished(result)
			answer.explained = world.explained
		end)
		return answer
	end
	helpers.it("has no port when it cannot open", function()
		session(nil, function(world) helpers.assert_nil(world.deps.install_window({ version = "1.2.3" })) end)
	end)
	helpers.it("says a finished install is done", function()
		eq(told({ ok = true, failure_receipt = "receipt" }),
			{ count = 3, true, "text of download_window.done_success" })
	end)
	helpers.it("says why an install failed, with its transfer's receipt", function()
		local failure = { ok = false, error = "transfer", failure_receipt = "receipt" }
		eq(told(failure), { count = 3, false, "text of refusal key", "receipt", explained = { result = failure } })
		eq(told({ ok = false }), { count = 3, false, "text of refusal key", explained = { result = { ok = false } } })
	end)
	helpers.it("takes nothing but an explicit success for one", function()
		for _, result in ipairs({ "done", { ok = "yes" } }) do
			eq(told(result), { count = 3, false, "text of refusal key", explained = { result = result } })
		end
		eq(told(nil), { count = 3, false, "text of refusal key", explained = {} })
	end)
end)

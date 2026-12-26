--- tests/unit/ai/engine/local_servers/test_runtime_composition_mutation.lua

--- ==============================================================================
--- MODULE: Runtime Composition Receipts
--- DESCRIPTION:
--- The names the composition gives its owners and its logs, the refusal reasons
--- and the bounds that the port tests leave unread.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.composition_ports_world")

local eq = helpers.assert_eq
local URL = "http://127.0.0.1:12345/api/version"
local PINNED = { ok = true, status = 200, body = '{"version":"1.2.3"}' }

local function verify(world, fresh)
	World.compose(world).ports.verify(world.runtime, world.budget, world.authorized, fresh, world.done)
	return world
end
local function install(world)
	World.compose(world).ports.install({}, world.budget, world.authorized, world.done)
	return world
end
local function serve(world, rows)
	local ports = World.with_modules({ ["ai.engine.ollama.managed_ollama_proxy"] = {
		VARIABLES = { "HTTPS_PROXY" }, new = function() return function() end end,
	} }, function() return World.compose(world).ports end)
	ports.start_service("/managed/daemon", { "serve" }, { authorized = world.authorized,
		host = "127.0.0.1:12345", environment = rows }, world.done)
	return world
end

local function probe(world)
	World.compose(world).ports.probe(URL, world.budget, world.authorized, world.done)
	return world
end





-- ===================================
-- ===================================
-- ======= 1/ Names And Labels =======
-- ===================================
-- ===================================

helpers.describe("runtime composition: names it gives", function()
	helpers.it("owns the seal hash under its own name", function()
		eq(verify(World.new(), true).hash.options.owner, "ollama-runtime-seal")
	end)
	helpers.it("labels each removal with what is removed", function()
		local world = World.new()
		world.seal_text = nil
		eq(verify(world, false).removed[1].label, "the unsealed Ollama runtime")
		world = World.new()
		world.matching, world.mismatch = false, "seal_differs"
		verify(world, false).hash.done({ digests = {} })
		eq(world.removed[1].label, "the altered Ollama runtime")
		world = World.new()
		world.stale = { "/data/runtimes/earlier" }
		probe(world).request.done(PINNED)
		eq(world.removed[1].label, "the earlier Ollama runtimes")
	end)
	helpers.it("reports under its own module name", function()
		local world, tags = World.new(), {}
		world.log = setmetatable({}, { __index = function()
			return function(tag) tags[#tags + 1] = tag end
		end })
		verify(world, true)
		eq(tags, { "ai.engine.local_servers.runtime_composition" })
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Refusals And Bounds =======
-- ======================================
-- ======================================

helpers.describe("runtime composition: refusals", function()
	helpers.it("names a missing serve environment", function()
		for _, rows in ipairs({ {}, "OLLAMA_NO_CLOUD=1" }) do
			local deps = World.deps(World.new())
			deps.serve_environment = rows
			local ok, detail = pcall(World.compose, World.new(), deps)
			eq(ok, false)
			helpers.assert_contains(tostring(detail), "managed serve environment unavailable")
		end
	end)
	helpers.it("names a proxy row the stage may not add", function()
		local world = World.new()
		world.network = { policy = {}, lookup = function() end, timeout_ms = 1, origins = {},
			relay = { executable = function() end, timings = function() end } }
		serve(world, { "PATH=/tmp" })
		eq(world.answers, { { ok = false, error = "runtime_environment_unavailable" } })
		helpers.assert_nil(world.started)
	end)
	helpers.it("refuses an environment row led by a NUL byte", function()
		local world = World.new()
		world.environment = { "\0A=b" }
		serve(world)
		eq(world.answers, { { ok = false, error = "runtime_environment_unavailable" } })
		helpers.assert_nil(world.started)
	end)
	helpers.it("still asks and hashes with one millisecond left", function()
		local world = World.new()
		world.left = 1
		eq(probe(world).request.options.timeout_ms, 1)
		eq(verify(world, true).hash.options.timeout_ms, 1)
		eq(world.answers, {})
	end)
end)

helpers.describe("runtime composition: the install window", function()
	helpers.it("reports no window failure when none is configured", function()
		local world = install(World.new())
		eq(world.logged("error", "install window"), 0)
	end)
	helpers.it("installs without a window that is not a port", function()
		local world = World.new()
		world.install_window = function() return 7 end
		install(world)
		helpers.assert_nil(world.phase.options.on_progress)
		world.phase.done({ ok = true })
		eq(world.answers, { { ok = true } })
		eq(world.logged("error", "install window"), 0)
	end)
end)

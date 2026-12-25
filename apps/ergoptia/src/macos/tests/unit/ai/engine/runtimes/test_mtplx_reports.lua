--- tests/unit/ai/engine/runtimes/test_mtplx_reports.lua

--- ==============================================================================
--- MODULE: MTPLX Reports (macOS)
--- DESCRIPTION:
--- What the MTPLX owner tells the log and its waiters: each operation is
--- announced and named, a refused one is a failure for every waiter, and only
--- the line that says so counts as a missing uv or a failed pull.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_runtime_host_fixture")

local REPO = "org/pack"

--- Installs the runtime and the pack.
local function installed(world)
	world.host.files["/drv/.venv-mtplx/bin/mtplx"] = "file"
	world.host.files["/drv/.venv-mtplx/.last_sync_hash"] = "file"
	world.host.files[world.Mtplx.model_dir() .. "/org--pack/" .. world.Mtplx.config().installed_marker] = "file"
end

--- Returns a waiter and the outcomes it records.
local function waiter()
	local outcomes = {}
	return function(ok, cause) outcomes[#outcomes + 1] = { ok, cause } end, outcomes
end

--- Asserts one announcement under the owner's tag.
local function announced(world, level, text)
	local line = LogFixture.find(world.logs, level, text)
	helpers.assert_eq(line and line.tag, "ai.engine.runtimes.mtplx", text)
end

helpers.describe("MTPLX announcements", function()
	helpers.it("name the install, the pull and the server they start", function()
		Fixture.with(function(world)
			world.Mtplx.install()
			installed(world)
			world.Mtplx.pull(REPO)
			world.Mtplx.start(REPO)
			local labels = {}
			for index, child in ipairs(world.host.spawned) do labels[index] = child.spec.label end
			helpers.assert_eq(labels, { "MTPLX runtime install", "MTPLX pull org/pack", "MTPLX server org/pack" })
			announced(world, "start", "Installing the MTPLX runtime")
			announced(world, "start", "Pulling the MTPLX pack org/pack")
			announced(world, "start", "Starting an MTPLX server for org/pack")
		end)
	end)

	helpers.it("say which server is being stopped", function()
		Fixture.with(function(world)
			installed(world)
			local port = world.Mtplx.config().port_range.first
			world.Mtplx.start(REPO, function(_, _, session) world.session = session end)
			world.host.answers["http://127.0.0.1:" .. port .. "/v1/models"] =
				{ 200, '{"data":[{"id":"m1","owned_by":"mtplx"}]}' }
			world.host.timers[#world.host.timers].fn()
			world.Mtplx.stop(world.session)
			announced(world, "info", "Stopping the MTPLX server for org/pack (port " .. port .. ")")
		end)
	end)

	helpers.it("name the owner and the file of a broken configuration", function()
		Fixture.with(function(world)
			world.host.contents["ai/data/mtplx_runtime.json"] = "4"
			local _, err = pcall(world.Mtplx.config)
			helpers.assert_contains(tostring(err), "mtplx: ai/data/mtplx_runtime.json is missing or malformed")
		end)
	end)

	helpers.it("give the server no parent when the driver cannot name its process", function()
		Fixture.with(function(world)
			world.host.pid = function() return nil end
			local spec = world.Mtplx.server_spec(REPO, 3470, function() end)
			helpers.assert_eq(spec.environment[world.Mtplx.config().parent_pid_env], "")
		end)
	end)
end)

helpers.describe("MTPLX refusals", function()
	helpers.it("are failures for whoever waits", function()
		Fixture.with(function(world)
			installed(world)
			world.host.spawn_error = "denied"
			local on_install, installs = waiter()
			local on_pull, pulls = waiter()
			world.Mtplx.install(on_install)
			world.Mtplx.pull(REPO, nil, on_pull)
			world.host.driver_root = function() return nil end
			world.Mtplx.install(on_install)
			helpers.assert_eq(installs, { { false, "failed" }, { false, "failed" } })
			helpers.assert_eq(pulls, { { false, "denied" } })
		end)
	end)

	helpers.it("blame uv or the pack only when a line says so", function()
		Fixture.with(function(world)
			local on_install, installs = waiter()
			world.Mtplx.install(on_install)
			world.host.spawned[1].on_line("resolving packages")
			world.host.spawned[1].on_exit(1)
			helpers.assert_eq(installs, { { false, "failed" } })
			installed(world)
			world.host.files = { ["/drv/.venv-mtplx/bin/mtplx"] = "file",
				["/drv/.venv-mtplx/.last_sync_hash"] = "file" }
			local on_pull, pulls = waiter()
			world.Mtplx.pull(REPO, nil, on_pull)
			world.host.spawned[2].on_line('{"event":"start","message":"connecting"}')
			world.host.spawned[2].on_exit(9)
			helpers.assert_eq(#pulls, 1)
			helpers.assert_eq(pulls[1][1], false)
			helpers.assert_contains(pulls[1][2], "9")
		end)
	end)

	helpers.it("count no pack without a name as installed", function()
		Fixture.with(function(world)
			helpers.assert_eq(world.Mtplx.model_installed(nil), false)
		end)
	end)
end)

helpers.describe("MTPLX figures", function()
	helpers.it("reach 100 % for a one-byte file and never pass it", function()
		Fixture.with(function(world)
			local parse = world.Mtplx.parse_progress
			helpers.assert_eq((parse('{"event":"progress","size_bytes":1,"total_bytes":1}')), 100)
			helpers.assert_eq((parse('{"event":"progress","size_bytes":3,"total_bytes":2}')), 100)
			helpers.assert_eq((parse('{"event":"progress","size_bytes":995,"total_bytes":1000}')), 99)
		end)
	end)

	helpers.it("ask nothing of a port one of its own servers holds", function()
		Fixture.with(function(world)
			installed(world)
			world.Mtplx.start(REPO)
			local before = #world.host.probed
			world.Mtplx.start(REPO)
			local port = world.Mtplx.config().port_range.first
			helpers.assert_true(#world.host.probed > before)
			for index = before + 1, #world.host.probed do
				helpers.assert_contains(world.host.probed[index], ":" .. (port + 1) .. "/")
			end
		end)
	end)

	helpers.it("list a full range of servers in port order", function()
		for _ = 1, 5 do
			Fixture.with(function(world)
				installed(world)
				local range, expected, ports = world.Mtplx.config().port_range, {}, {}
				for port = range.first, range.last do
					expected[#expected + 1] = port
					world.Mtplx.start(REPO)
				end
				for index, server in ipairs(world.Mtplx.servers()) do ports[index] = server.port end
				helpers.assert_eq(ports, expected)
			end)
		end
	end)
end)

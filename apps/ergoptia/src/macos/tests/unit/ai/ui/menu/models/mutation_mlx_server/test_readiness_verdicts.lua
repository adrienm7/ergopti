--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_readiness_verdicts.lua

--- ==============================================================================
--- MODULE: MLX Server Readiness Verdicts
--- DESCRIPTION:
--- Drives the readiness probe of a launched server: its argv, its retry budget, its
--- verdicts, and the callers whose interest keeps the startup alive.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

--- Launches Model-A and drops the launch trace.
--- @param world table
--- @param opts table|nil
--- @return table server
--- @return table probe
--- @return table owner
local function launch(world, opts)
	local server = F.launch(world, "Model-A", opts)
	world.forget()
	return server, world.probes[1], world.obj._server_lifecycle_owner
end

--- Returns an is_current that a test can end.
--- @return table opts
--- @return function expire
local function expirable()
	local current = true
	return { is_current = function() return current end }, function() current = false end
end





-- =================================
-- =================================
-- ======= 1/ Probe Verdicts =======
-- =================================
-- =================================

helpers.describe("MLX readiness probe verdicts", function()
	F.it("asks the captured port with one bounded, unpooled request", function(world)
		local _, probe = launch(world)
		helpers.assert_eq(probe.executable, "/usr/bin/curl")
		F.expect_list(probe.args, { "--silent", "--max-time", "5", "--no-keepalive",
			"-H", "Connection: close", "http://127.0.0.1:3460/v1/models" })
	end)

	F.it("publishes readiness on the first answer that serves the model", function(world)
		local server, probe, owner = launch(world)
		world.obj.start_server("Model-A", world.caller("joined"))
		world.forget()
		helpers.assert_eq(probe.complete(0, F.models("Org/Model-A")), true)
		F.expect_trace(world, { "Model-A ready", "joined ready" })
		F.expect_list(world.logs, {})
		helpers.assert_eq(world.obj._server_ready, true)
		helpers.assert_nil(world.gc_root[probe])
		helpers.assert_nil(owner.readiness_task_owner)
		helpers.assert_eq(owner.readiness_revoked, true)
		helpers.assert_eq(#world.timers, 0)
		helpers.assert_eq(world.gc_root.mlx_server, server)
		helpers.assert_eq(probe.complete(0, F.models("Org/Model-A")), false)
		F.expect_trace(world, { "Model-A ready", "joined ready" })
	end)

	for _, case in ipairs({
		{ "a failed request that still printed the model", 7, F.models("Model-A") },
		{ "another model", 0, F.models("Model-B") }, { "no output", 0, nil },
	}) do
		F.it("retries after half a second on " .. case[1], function(world)
			local _, probe, owner = launch(world)
			helpers.assert_eq(probe.complete(case[2], case[3]), true)
			F.expect_trace(world, { "timer 0.5" })
			F.expect_no_error(world)
			helpers.assert_nil(world.gc_root[probe])
			helpers.assert_eq(owner.readiness_timer, world.timers[1])
			helpers.assert_eq(world.timers[1].fire(), true)
			helpers.assert_nil(owner.readiness_timer)
			F.expect_trace(world, { "timer 0.5", "task MLX readiness probe", "start MLX readiness probe" })
			helpers.assert_eq(world.gc_root[world.probes[2]], true)
			world.probes[2].complete(0, F.models("Model-A"))
			helpers.assert_eq(world.trace[#world.trace], "Model-A ready")
		end)
	end

	for _, creatable in ipairs({ true, false }) do
		F.it("gives up after 120 attempts, with probe tasks created: " .. tostring(creatable), function(world)
			world.create_probe = creatable
			launch(world)
			local attempts = 0
			while attempts < 200 do
				if creatable and not world.probes[attempts + 1] then break end
				if creatable then world.probes[attempts + 1].complete(1, "") end
				if world.timers[attempts + 1] == nil then break end
				attempts = attempts + 1
				world.forget()
				world.timers[attempts].fire()
			end
			helpers.assert_eq(attempts, 120)
			helpers.assert_eq(#world.probes, creatable and 120 or 0)
			F.expect_trace(world, { "Model-A cancelled server_start_failed", "terminate server" })
			F.expect_log(world, "error MLX server for model 'Model-A' did not become ready within 60s"
				.. " — retiring the failed owner.")
			helpers.assert_eq(world.obj._server_lifecycle_owner.startup_closed, true)
			helpers.assert_eq(world.obj._server_ready, false)
		end)
	end
end)

helpers.describe("MLX readiness probe verdicts (2)", function()
	F.it("accepts an answer delivered while the probe is starting, once", function(world)
		world.start_probe = function(task)
			helpers.assert_eq(task.complete(0, F.models("Model-A")), true)
			helpers.assert_eq(task.complete(1, ""), true)
			world.note("still starting")
			return true
		end
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(world.trace[#world.trace - 1], "still starting")
		helpers.assert_eq(world.trace[#world.trace], "Model-A ready")
		helpers.assert_nil(world.gc_root[world.probes[1]])
		helpers.assert_eq(#world.timers, 0)
	end)

	F.it("closes the startup when the verdict raises", function(world)
		local _, probe, owner = launch(world)
		world.on_decode = function() error("decoder", 0) end
		helpers.assert_eq(probe.complete(0, "{}"), false)
		F.expect_trace(world, { "Model-A cancelled server_start_failed", "terminate server" })
		helpers.assert_eq(#world.logs, 2)
		helpers.assert_true(world.logs[1]:find(
			"error Async callback 'MLX readiness probe completion' raised: decoder", 1, true) == 1, world.logs[1])
		helpers.assert_nil(owner.readiness_task_owner)
	end)

	F.it("closes a server whose last caller expired during the verdict", function(world)
		local opts, expire = expirable()
		local _, probe = launch(world, opts)
		world.on_decode = function() expire() return { data = { { id = "Model-A" } } } end
		probe.complete(0, "{}")
		F.expect_trace(world, { "Model-A cancelled stale", "terminate server" })
		helpers.assert_eq(world.obj._server_ready, false)
		helpers.assert_eq(world.obj._server_lifecycle_owner.startup_closed, true)
	end)

	F.it("withholds readiness when another server took the owner slot", function(world)
		local _, probe = launch(world)
		world.obj.start_server("Model-A", world.caller("joined"))
		world.forget()
		world.obj._server_ready = "other"
		world.on_decode = function() world.obj._server_owner = {} return { data = { { id = "Model-A" } } } end
		probe.complete(0, "{}")
		F.expect_trace(world, { "Model-A cancelled server_start_failed" })
		helpers.assert_eq(world.obj._server_ready, "other")
		helpers.assert_eq(#world.obj._server_waiters, 1)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Live Demand =======
-- ==============================
-- ==============================

helpers.describe("MLX readiness demand", function()
	F.it("retires the server when its only caller expired", function(world)
		local opts, expire = expirable()
		local _, probe = launch(world, opts)
		expire()
		helpers.assert_eq(probe.complete(1, ""), true)
		F.expect_trace(world, { "Model-A cancelled stale", "terminate server" })
		helpers.assert_eq(#world.timers, 0)
	end)

	F.it("retires the server when its only caller expired between probes", function(world)
		local opts, expire = expirable()
		local _, probe = launch(world, opts)
		probe.complete(1, "")
		world.forget()
		expire()
		helpers.assert_eq(world.timers[1].fire(), true)
		F.expect_trace(world, { "Model-A cancelled stale", "terminate server" })
		helpers.assert_eq(#world.probes, 1)
	end)

	F.it("retires a server whose caller expired while it was started", function(world)
		local opts, expire = expirable()
		world.start_server = function() expire() return true end
		local _, accepted = F.launch(world, "Model-A", opts)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(world.trace[#world.trace - 1], "Model-A cancelled stale")
		helpers.assert_eq(world.trace[#world.trace], "terminate server")
		helpers.assert_eq(#world.probes, 0)
	end)

	F.it("retires a server whose caller expired while its probe was created", function(world)
		local opts, expire = expirable()
		world.create_probe = function() expire() return true end
		F.launch(world, "Model-A", opts)
		helpers.assert_eq(world.trace[#world.trace], "terminate server")
		helpers.assert_eq(world.trace[#world.trace - 1], "Model-A cancelled stale")
		helpers.assert_nil(world.gc_root[world.probes[1]])
	end)

	F.it("creates no process for a caller that expired while its task was built", function(world)
		local opts, expire = expirable()
		world.create_server = function() expire() return true end
		local _, accepted = F.launch(world, "Model-A", opts)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(world.trace[#world.trace], "Model-A cancelled stale")
		helpers.assert_eq(world.trace[#world.trace - 1], "task MLX server launch")
		helpers.assert_nil(world.obj._server_lifecycle_owner)
		helpers.assert_nil(world.obj._server_identity)
		helpers.assert_nil(world.obj._server_target)
		helpers.assert_nil(world.obj._server_port)
		helpers.assert_nil(world.deps.active_tasks.mlx_server)
	end)

	F.it("keeps probing for a joined caller after the first one expired", function(world)
		local opts, expire = expirable()
		local _, probe = launch(world, opts)
		local other, expire_other = expirable()
		local ready, cancelled = world.caller("joined")
		world.obj.start_server("Model-A", ready, cancelled, other)
		world.forget()
		expire()
		probe.complete(1, "")
		F.expect_trace(world, { "Model-A cancelled stale", "timer 0.5" })
		world.timers[1].fire()
		world.forget()
		expire_other()
		world.probes[2].complete(1, "")
		F.expect_trace(world, { "joined cancelled nil", "terminate server" })
		helpers.assert_eq(#world.obj._server_waiters, 0)
	end)
end)

helpers.describe("MLX readiness demand (2)", function()
	F.it("counts a waiter without a freshness check as live, and a raising one as gone", function(world)
		for _, case in ipairs({
			{ function() end, live = true, raised = 0 }, { {}, live = true, raised = 0 },
			{ { is_current = function() error("fresh") end }, live = false, raised = 1 },
			{ { is_current = function() return 1 end }, live = false, raised = 0 },
		}) do
			local opts, expire = expirable()
			local server = F.launch(world, "Model-A", opts)
			world.forget()
			world.obj._server_waiters = { case[1] }
			expire()
			world.probes[#world.probes].complete(1, "")
			F.expect_trace(world, { "Model-A cancelled stale", case.live and "timer 0.5" or "terminate server" })
			F.expect_log(world, "error Callback 'MLX server waiter freshness check' raised", case.raised)
			world.obj._server_waiters = {}
			server.complete(15)
		end
	end)

	F.it("resolves plain and table waiters, and contains the ones that raise", function(world)
		local server = launch(world)
		world.obj._server_waiters = {
			function() world.note("plain ready") end,
			{ on_success = function() error("waiter") end },
			{ on_success = function() world.note("table ready") end },
		}
		server.stream("Application startup complete", "")
		F.expect_trace(world, { "terminate probe", "Model-A ready", "plain ready", "table ready" })
		F.expect_log(world, "error Callback 'MLX server waiter on_success' raised")
	end)

	F.it("contains the waiters that raise when the startup closes", function(world)
		local server = launch(world)
		world.obj._server_waiters = {
			function() world.note("a plain waiter only hears about readiness") end,
			{ on_cancel = function() error("waiter") end },
			{ on_cancel = function(...) world.note("waiter cancelled " .. select("#", ...)) end },
		}
		server.complete(15)
		helpers.assert_eq(world.trace[2], "waiter cancelled 0")
		F.expect_log(world, "error Callback 'MLX server waiter on_cancel' raised")
	end)
end)

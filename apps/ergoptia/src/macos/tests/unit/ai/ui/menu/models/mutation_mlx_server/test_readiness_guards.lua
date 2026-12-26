--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_readiness_guards.lua

--- ==============================================================================
--- MODULE: MLX Server Readiness Guards
--- DESCRIPTION:
--- Changes the shared server state in the middle of a readiness step: a caller
--- that expires between two checks, a waiter list that is gone, a slot another
--- server took. Asserts that each step stops where it stands.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

--- Launches Model-A for a caller a test can expire, and drops the launch trace.
--- @param world table
--- @return table server
--- @return table probe
--- @return function expire
local function launch_expirable(world)
	local current = true
	local server = F.launch(world, "Model-A", { is_current = function() return current end })
	world.forget()
	return server, world.probes[1], function() current = false end
end

--- Adds a caller that never expires and never answers.
--- @param world table
local function keep_demand(world)
	world.obj._server_waiters = { {} }
end





-- ================================
-- ================================
-- ======= 1/ Expired Steps =======
-- ================================
-- ================================

helpers.describe("MLX readiness steps of an expired caller", function()
	F.it("never reads an answer nobody waits for", function(world)
		local _, probe, expire = launch_expirable(world)
		local decoded = 0
		world.on_decode = function() decoded = decoded + 1 return {} end
		expire()
		probe.complete(0, "{}")
		helpers.assert_eq(decoded, 0)
	end)

	F.it("arms no retry for a caller that expired during the verdict", function(world)
		local _, probe, expire = launch_expirable(world)
		world.on_decode = function() expire() return {} end
		probe.complete(0, "{}")
		F.expect_trace(world, { "Model-A cancelled stale", "terminate server" })
		helpers.assert_eq(#world.timers, 0)
	end)

	F.it("creates no probe for a caller that expired as the retry began", function(world)
		local calls = nil
		F.launch(world, "Model-A", { is_current = function()
			if calls == nil then return true end
			calls = calls + 1
			return calls == 1
		end })
		world.probes[1].complete(1, "")
		world.forget()
		calls = 0
		world.timers[1].fire()
		F.expect_trace(world, { "Model-A cancelled stale", "terminate server" })
	end)

	F.it("closes the startup even when its server refuses to stop", function(world)
		local _, probe, expire = launch_expirable(world)
		world.terminate_server = false
		world.on_decode = function() expire() return { data = { { id = "Model-A" } } } end
		probe.complete(0, "{}")
		F.expect_trace(world, { "Model-A cancelled stale", "terminate server" })
		helpers.assert_eq(world.obj._server_lifecycle_owner.startup_closed, true)
	end)

	F.it("starts no probe from a retry that outlived its startup", function(world)
		local server, probe = launch_expirable(world)
		probe.complete(1, "")
		world.terminate_server = false
		world.api.set_active_server_pgid = function() error("close") end
		server.stream("[MLX] Server started with PID 1 PGID 2", "")
		keep_demand(world)
		world.forget()
		helpers.assert_eq(world.timers[1].fire(), true)
		F.expect_trace(world, {})
		F.expect_list(world.logs, {})
	end)

	F.it("ignores a banner of the chunk that stopped the server", function(world)
		local server = launch_expirable(world)
		world.api.set_active_server_pgid = function()
			world.obj.stop_server_if_needed(nil, { on_cancel = function() world.note("stop withdrawn") end })
		end
		server.stream("[MLX] Server started with PID 1 PGID 2\nUvicorn running on", "")
		F.expect_trace(world, { "terminate server", "Model-A cancelled server_start_failed" })
		helpers.assert_eq(world.obj._server_ready, false)
	end)

	F.it("keeps a caller queued after the startup closed", function(world)
		local server = launch_expirable(world)
		world.obj.stop_server_if_needed()
		world.obj._server_waiters = { { on_cancel = function() world.note("late caller cancelled") end } }
		world.forget()
		server.complete(15)
		F.expect_trace(world, { "listener proof", "reset" })
	end)
end)

helpers.describe("MLX readiness steps of an expired caller (2)", function()
	F.it("reads no answer of a probe that outlived its startup", function(world)
		local server, probe = launch_expirable(world)
		world.terminate_server = false
		world.api.set_active_server_pgid = function() error("close") end
		server.stream("[MLX] Server started with PID 1 PGID 2", "")
		keep_demand(world)
		world.forget()
		helpers.assert_eq(probe.complete(0, F.models("Model-A")), true)
		F.expect_trace(world, {})
		helpers.assert_eq(world.obj._server_ready, false)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Replaced State =======
-- =================================
-- =================================

helpers.describe("MLX readiness over replaced shared state", function()
	F.it("works through a waiter list that is gone", function(world)
		local server, probe = launch_expirable(world)
		world.obj._server_waiters = nil
		server.stream("Uvicorn running on", "")
		F.expect_trace(world, { "terminate probe", "Model-A ready" })
		F.expect_no_error(world)
		world.obj.stop_server_if_needed()
		server.complete(15)
		probe.complete(1, "")

		server = F.launch(world, "Model-A")
		world.obj._server_waiters = nil
		world.forget()
		server.complete(15)
		F.expect_trace(world, { "Model-A cancelled server_start_failed", "listener proof", "reset" })
		F.expect_no_error(world)
		world.probes[2].complete(1, "")

		local current = true
		F.launch(world, "Model-A", { is_current = function() return current end })
		world.obj._server_waiters = nil
		world.forget()
		current = false
		world.probes[3].complete(1, "")
		F.expect_no_error(world)
	end)

	F.it("releases the callers when the owner slot was cleared", function(world)
		local server = launch_expirable(world)
		world.obj.start_server("Model-A", world.caller("joined"))
		world.forget()
		world.obj._server_owner = nil
		world.obj._server_ready = true
		helpers.assert_eq(server.stream("line", ""), false)
		F.expect_trace(world, { "Model-A cancelled server_start_failed", "joined cancelled nil" })
		helpers.assert_eq(world.obj._server_ready, false)
	end)

	F.it("publishes readiness when the lifecycle slot was cleared", function(world)
		local server = launch_expirable(world)
		world.obj._server_lifecycle_owner = nil
		helpers.assert_eq(server.stream("Uvicorn running on", ""), true)
		F.expect_trace(world, { "Model-A ready" })
		F.expect_no_error(world)
	end)

	F.it("keeps an identity published while the task could not be created", function(world)
		local newer = { backend = "mlx", model = "New", port = 1 }
		world.create_server = function() world.obj._server_identity = newer return false end
		F.launch(world, "Model-A")
		helpers.assert_eq(world.obj._server_identity, newer)
		helpers.assert_eq(world.obj._server_target, "Model-A")
	end)

	F.it("leaves a probe slot, a timer slot and an observer it does not own", function(world)
		local server, probe = launch_expirable(world)
		local owner = world.obj._server_lifecycle_owner
		local other = { settled = true }
		owner.readiness_task_owner = other
		probe.complete(1, "")
		helpers.assert_eq(owner.readiness_task_owner, other)
		helpers.assert_eq(owner.readiness_timer, world.timers[1])
		local newer = {}
		world.cancel_timer = false
		world.forget()
		server.stream("Uvicorn running on", "")
		F.expect_no_error(world)
		owner.readiness_timer, owner.readiness_timer_observed = newer, newer
		world.timers[1].settle()
		helpers.assert_eq(owner.readiness_timer, newer)
		helpers.assert_eq(owner.readiness_timer_observed, newer)
	end)
end)

helpers.describe("MLX readiness over replaced shared state (2)", function()
	F.it("leaves a timer slot refilled during its own cancellation", function(world)
		local server, probe = launch_expirable(world)
		local owner = world.obj._server_lifecycle_owner
		probe.complete(1, "")
		local newer = {}
		world.cancel_timer = function() owner.readiness_timer = newer return true end
		server.stream("Uvicorn running on", "")
		helpers.assert_eq(owner.readiness_timer, newer)
	end)
end)

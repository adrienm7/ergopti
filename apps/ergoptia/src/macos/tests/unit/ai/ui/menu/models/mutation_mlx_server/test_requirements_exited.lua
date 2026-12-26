--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_requirements_exited.lua

--- ==============================================================================
--- MODULE: MLX Requirement Release Edges
--- DESCRIPTION:
--- Pauses and releases requirement requests around a server that is closing or
--- already gone. Asserts that a request is reported settled exactly when no
--- process, probe or timer of its server is left.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

--- Starts Model-A for a requirement caller a test can expire.
--- @param world table
--- @return table request
--- @return function expire
--- @return table owner
local function start_request(world)
	local current = true
	local lifecycle = F.requirement(world, "req")
	local ready, cancelled = world.caller("req")
	world.obj.start_server("Model-A", ready, cancelled,
		{ _requirement_lifecycle = lifecycle, is_current = function() return current end })
	world.forget()
	return lifecycle.requests[1], function() current = false end, world.obj._server_lifecycle_owner
end

--- Ends the server process of a request while its readiness work is pending.
--- @param world table
local function exit_server(world)
	world.obj.stop_server_if_needed()
	world.servers[1].complete(15)
	world.forget()
end





-- =================================
-- =================================
-- ======= 1/ After The Exit =======
-- =================================
-- =================================

helpers.describe("MLX requirement pause after the server exited", function()
	F.it("waits for a probe that only accepted or refused its signal", function(world)
		local request, expire = start_request(world)
		exit_server(world)
		expire()
		world.terminate_probe = false
		helpers.assert_eq(request.pause_join(), false)
		helpers.assert_eq(request.settled, false)
		world.terminate_probe = true
		helpers.assert_eq(request.pause_join(), false)
		helpers.assert_eq(request.settled, false)
		F.expect_trace(world, { "terminate probe", "terminate probe" })
		world.probes[1].complete(15, "")
		helpers.assert_eq(request.settled, true)
	end)

	F.it("settles with a probe that ended inside its signal", function(world)
		local request, expire = start_request(world)
		exit_server(world)
		expire()
		world.terminate_probe = function(task) task.complete(15, "") return true end
		helpers.assert_eq(request.pause_join(), true)
		F.expect_trace(world, { "terminate probe", "req settle" })
	end)

	F.it("waits for a retry timer that refuses to stop, observing it once", function(world)
		local request, expire = start_request(world)
		world.probes[1].complete(1, "")
		exit_server(world)
		expire()
		world.cancel_timer = false
		helpers.assert_eq(request.pause_join(), false)
		helpers.assert_eq(request.pause_join(), false)
		F.expect_trace(world, { "cancel timer", "observe timer", "cancel timer" })
		world.timers[1].settle()
		F.expect_trace(world, { "cancel timer", "observe timer", "cancel timer", "req settle" })
		helpers.assert_eq(request.pause_join(), true)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Before The Exit =======
-- ==================================
-- ==================================

helpers.describe("MLX requirement release before the server exited", function()
	F.it("keeps the request of a startup its last probe closed", function(world)
		local request, expire = start_request(world)
		expire()
		world.probes[1].complete(1, "")
		F.expect_trace(world, { "req cancelled stale", "terminate server" })
		helpers.assert_eq(request.settled, false)
		world.servers[1].complete(15)
		helpers.assert_eq(request.settled, true)
	end)

	F.it("keeps the request of a startup its last retry closed", function(world)
		local request, expire = start_request(world)
		world.probes[1].complete(1, "")
		expire()
		world.forget()
		world.timers[1].fire()
		F.expect_trace(world, { "req cancelled stale", "terminate server" })
		helpers.assert_eq(request.settled, false)
	end)

	F.it("does nothing more when a revoked probe ends on a server that refused to stop", function(world)
		local request, expire = start_request(world)
		expire()
		world.terminate_server = false
		helpers.assert_eq(request.pause_join(), false)
		world.forget()
		helpers.assert_eq(world.probes[1].complete(0, F.models("Model-A")), true)
		F.expect_trace(world, {})
	end)

	F.it("counts each kind of demand on its own", function(world)
		for _, source in ipairs({ "primary", "waiter", "request", "none" }) do
			local request = start_request(world)
			local owner = world.obj._server_lifecycle_owner
			owner.primary_is_current = source == "primary" and function() return true end or nil
			request.is_current = source == "request" and function() return true end or nil
			world.obj._server_waiters = source == "waiter" and { { is_current = function() return true end } } or nil
			world.probes[#world.probes].complete(1, "")
			world.forget()
			helpers.assert_eq(request.pause_join(), source ~= "none", source)
			helpers.assert_eq(world.trace[1], source ~= "none" and "req settle" or "cancel timer", source)
			world.obj.stop_server_if_needed()
			world.servers[#world.servers].complete(15)
		end
	end)

	F.it("treats a request without a demand check as unwanted", function(world)
		local request = start_request(world)
		request.has_live_demand = nil
		helpers.assert_eq(request.pause_join(), false)
		F.expect_trace(world, { "terminate probe", "terminate server", "req cancelled server_start_failed" })
	end)

	F.it("settles a request whose owner lost its request list", function(world)
		local request, _, owner = start_request(world)
		owner.requirement_requests = nil
		helpers.assert_eq(request.pause_join(), true)
		F.expect_trace(world, { "req settle" })
	end)

	F.it("moves a request away from a predecessor that lost its request list", function(world)
		local old = F.launch_ready(world, "Model-B")
		local predecessor = world.obj._server_lifecycle_owner
		local request = start_request(world)
		predecessor.requirement_requests = nil
		old.complete(15)
		F.expect_no_error(world)
		helpers.assert_eq(request.owner, world.obj._server_lifecycle_owner)
		helpers.assert_true(request.owner ~= predecessor)
	end)

	F.it("tracks no request for a registry that cannot adopt", function(world)
		F.launch(world, "Model-A", { _requirement_lifecycle = {} })
		helpers.assert_eq(F.count(world.obj._server_lifecycle_owner.requirement_requests), 0)
	end)
end)

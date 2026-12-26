--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_requirements_pause.lua

--- ==============================================================================
--- MODULE: MLX Server Requirement Pause
--- DESCRIPTION:
--- Pauses requirement requests. Asserts what a pause may cancel, which servers it
--- must leave running, and when it reports settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

--- Starts Model-A for a requirement caller and drops the launch trace.
--- @param world table
--- @param name string
--- @param is_current function|nil
--- @return table request The adopted request.
--- @return table lifecycle
--- @return any accepted
local function start_for(world, name, is_current)
	local lifecycle = F.requirement(world, name)
	local ready, cancelled = world.caller(name)
	local accepted = world.obj.start_server("Model-A", ready, cancelled,
		{ _requirement_lifecycle = lifecycle, is_current = is_current })
	return lifecycle.requests[1], lifecycle, accepted
end

--- Returns an is_current that a test can end.
--- @return function is_current
--- @return function expire
local function expirable()
	local current = true
	return function() return current end, function() current = false end
end





-- =============================
-- =============================
-- ======= 1/ Pause Join =======
-- =============================
-- =============================

helpers.describe("MLX requirement pause", function()
	F.it("stops the server and its probe once, and reports settled only after both ended", function(world)
		local is_current, expire = expirable()
		local request = start_for(world, "req", is_current)
		local owner = world.obj._server_lifecycle_owner
		expire()
		world.forget()
		helpers.assert_eq(request.pause_join(), false)
		F.expect_trace(world, { "terminate probe", "terminate server", "req cancelled server_start_failed" })
		helpers.assert_eq(owner.intent.kind, "requirements_pause")
		helpers.assert_eq(request.revoked, true)
		helpers.assert_eq(request.stop_pending, true)
		helpers.assert_eq(owner.readiness_revoked, true)
		local epoch = world.obj._server_transition_epoch
		helpers.assert_eq(request.pause_join(), false)
		helpers.assert_eq(#world.trace, 3)
		helpers.assert_eq(world.obj._server_transition_epoch, epoch, "a pending stop is not requested twice")
		world.forget()
		world.servers[1].complete(15)
		F.expect_trace(world, { "listener proof", "reset" })
		helpers.assert_eq(request.stop_pending, false)
		helpers.assert_eq(request.pause_join(), false)
		F.expect_trace(world, { "listener proof", "reset" })
		world.probes[1].complete(15, "")
		F.expect_trace(world, { "listener proof", "reset", "req settle" })
		helpers.assert_eq(request.pause_join(), true)
		F.expect_no_error(world)
	end)

	F.it("cancels a pending retry of a server that already exited", function(world)
		local is_current, expire = expirable()
		local request = start_for(world, "req", is_current)
		world.probes[1].complete(1, "")
		world.obj.stop_server_if_needed()
		world.servers[1].complete(15)
		expire()
		world.forget()
		helpers.assert_eq(request.pause_join(), true)
		F.expect_trace(world, { "cancel timer", "req settle" })
	end)

	F.it("reports settled when the server ends inside its own stop", function(world)
		local is_current, expire = expirable()
		local request = start_for(world, "req", is_current)
		world.probes[1].complete(1, "")
		expire()
		world.forget()
		world.terminate_server = function(task) task.complete(15) return true end
		helpers.assert_eq(request.pause_join(), true)
		F.expect_trace(world, { "cancel timer", "terminate server", "req cancelled server_start_failed",
			"listener proof", "reset", "req settle" })
	end)

	F.it("retries the stop after a refusal, a cleanup failure or a superseding stop", function(world)
		local is_current, expire = expirable()
		local request = start_for(world, "req", is_current)
		local owner = world.obj._server_lifecycle_owner
		expire()
		world.terminate_server = false
		helpers.assert_eq(request.pause_join(), false)
		helpers.assert_eq(request.stop_pending, false)
		world.terminate_server = true
		helpers.assert_eq(request.pause_join(), false)
		helpers.assert_eq(world.servers[1].terminate_calls, 2)
		helpers.assert_eq(request.stop_pending, true)
		world.obj.stop_server_if_needed(nil, { kind = "backend" })
		helpers.assert_eq(request.stop_pending, false)
		helpers.assert_eq(request.pause_join(), false)
		helpers.assert_eq(owner.intent.kind, "requirements_pause")
	end)
end)

helpers.describe("MLX requirement pause (2)", function()
	F.it("keeps a server that somebody else still wants", function(world)
		for _, survivor in ipairs({ "primary", "waiter", "request" }) do
			local is_current, expire = expirable()
			F.launch(world, "Model-A", { is_current = survivor ~= "primary" and is_current or nil })
			local task = world.servers[#world.servers]
			local request = start_for(world, "req", is_current)
			world.obj._server_waiters = {
				{ is_current = is_current }, function() end, {},
				{ is_current = function()
					if survivor == "waiter" then return true end
					error("gone")
				end },
			}
			world.obj._server_lifecycle_owner.requirement_requests[{
				is_current = function() return survivor == "request" end,
			}] = true
			world.obj._server_lifecycle_owner.requirement_requests[{}] = true
			expire()
			world.forget()
			helpers.assert_eq(request.pause_join(), true, survivor)
			F.expect_trace(world, { "req settle" }, survivor)
			helpers.assert_eq(task.terminate_calls, 0)
			world.obj._server_lifecycle_owner.requirement_requests = {}
			world.obj._server_waiters = {}
			world.probes[#world.probes].complete(1, "")
			world.obj.stop_server_if_needed()
			task.complete(15)
			world.probes[#world.probes].complete(1, "")
		end
	end)

	F.it("keeps the server of a replacement caller that is still current", function(world)
		F.launch_ready(world, "Model-B")
		local request = start_for(world, "req")
		world.forget()
		helpers.assert_eq(request.pause_join(), true)
		F.expect_trace(world, { "req settle" })
		helpers.assert_eq(world.servers[1].terminate_calls, 1)
	end)

	F.it("keeps the server of a cold caller that is still current", function(world)
		local request = start_for(world, "req")
		world.forget()
		helpers.assert_eq(request.pause_join(), true)
		F.expect_trace(world, { "req settle" })
	end)

	F.it("does not count a truthy answer or a broken waiter list as demand", function(world)
		for _, broken in ipairs({ false, true }) do
			local calls = 0
			local request = start_for(world, "req", function()
				calls = calls + 1
				return calls < 1000 and true or 1
			end)
			calls = 1000
			if broken then world.obj._server_waiters = 12 end
			world.forget()
			helpers.assert_eq(request.pause_join(), false)
			helpers.assert_eq(world.trace[1], "terminate probe")
			world.obj._server_waiters = nil
			world.obj._server_lifecycle_owner = nil
			world.deps.active_tasks.mlx_server = nil
		end
	end)

	F.it("releases a request that lost its owner", function(world)
		local is_current, expire = expirable()
		local request = start_for(world, "req", is_current)
		request.owner = nil
		expire()
		world.forget()
		helpers.assert_eq(request.pause_join(), true)
		F.expect_trace(world, { "req settle" })
		helpers.assert_eq(request.settled, true)
	end)
end)

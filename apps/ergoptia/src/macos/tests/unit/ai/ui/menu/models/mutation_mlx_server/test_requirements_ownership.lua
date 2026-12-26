--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_requirements_ownership.lua

--- ==============================================================================
--- MODULE: MLX Server Requirement Ownership
--- DESCRIPTION:
--- Drives the requests a requirement check hands to the server: who adopts them and
--- when they are released. A request stays registered while a native handle of its
--- server is alive.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

local ADOPTED = " adopt MLX requirement server/readiness"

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

--- Counts how often one event was traced.
--- @param world table
--- @param event string
--- @return number
local function times(world, event)
	local total = 0
	for _, entry in ipairs(world.trace) do
		if entry == event then total = total + 1 end
	end
	return total
end





-- ===========================
-- ===========================
-- ======= 1/ Adoption =======
-- ===========================
-- ===========================

helpers.describe("MLX requirement adoption", function()
	F.it("adopts the request before the process starts and releases it when ready", function(world)
		local request, _, accepted = start_for(world, "req")
		helpers.assert_eq(accepted, true)
		F.expect_list({ table.unpack(world.trace, 5) }, { "task MLX server launch", "req" .. ADOPTED,
			"start MLX server launch", "task MLX readiness probe", "start MLX readiness probe" })
		local owner = world.obj._server_lifecycle_owner
		helpers.assert_eq(request.owner, owner)
		helpers.assert_eq(owner.requirement_requests[request], true)
		helpers.assert_eq(request.registered, true)
		helpers.assert_eq(request.settled, false)
		world.forget()
		world.probes[1].complete(0, F.models("Model-A"))
		F.expect_trace(world, { "req settle", "req ready" })
		helpers.assert_eq(request.settled, true)
		helpers.assert_eq(request.registered, false)
		helpers.assert_nil(request.owner)
		helpers.assert_eq(F.count(owner.requirement_requests), 0)
		world.forget()
		helpers.assert_eq(request.pause_join(), true)
		F.expect_trace(world, {})
	end)

	F.it("starts nothing when the registry refuses the request", function(world)
		for _, answer in ipairs({ false, 1 }) do
			world.forget()
			local lifecycle = F.requirement(world, "req")
			lifecycle.adopt_answer = answer
			local ready, cancelled = world.caller("req")
			helpers.assert_eq(world.obj.start_server("Model-A", ready, cancelled,
				{ _requirement_lifecycle = lifecycle }), false)
			F.expect_list({ table.unpack(world.trace, 5) }, { "task MLX server launch", "req" .. ADOPTED,
				"listener proof", "reset", "req cancelled server_start_failed" })
			helpers.assert_nil(world.obj._server_lifecycle_owner)
			helpers.assert_nil(world.obj._server_owner)
			helpers.assert_nil(world.deps.active_tasks.mlx_server)
			helpers.assert_nil(world.gc_root.mlx_server)
			helpers.assert_nil(lifecycle.requests[1].owner)
			helpers.assert_eq(lifecycle.requests[1].registered, false)
			world.servers[#world.servers].complete(1)
			helpers.assert_eq(world.trace[#world.trace], "req cancelled server_start_failed")
			helpers.assert_eq(lifecycle.requests[1].settled, false)
		end
	end)

	F.it("launches without a registry that can adopt", function(world)
		for _, opts in ipairs({
			{ _requirement_lifecycle = "registry" }, { _requirement_lifecycle = {} },
			{ _requirement_server_request = {} }, { _requirement_server_request = { lifecycle = {} } },
			{ _requirement_server_request = { registered = true, lifecycle = {} } },
			{ _requirement_server_request = { registered = true } },
			{ _requirement_server_request = { lifecycle = { settle = function() world.note("never adopted") end } } },
		}) do
			world.forget()
			local task, accepted = F.launch(world, "Model-A", opts)
			helpers.assert_eq(accepted, true)
			world.probes[#world.probes].complete(0, F.models("Model-A"))
			F.expect_no_error(world)
			helpers.assert_eq(world.trace[#world.trace], "Model-A ready")
			helpers.assert_eq(times(world, "never adopted"), 0)
			helpers.assert_eq(opts._requirement_server_request == nil
				or opts._requirement_server_request.settled, true)
			world.obj.stop_server_if_needed()
			task.complete(15)
		end
	end)
end)

helpers.describe("MLX requirement adoption (2)", function()
	F.it("gives a joining caller its own request on the running startup", function(world)
		start_for(world, "first")
		world.forget()
		local second = start_for(world, "second")
		F.expect_trace(world, { "repo Model-A", "second" .. ADOPTED })
		helpers.assert_eq(second.owner, world.obj._server_lifecycle_owner)
		world.forget()
		world.probes[1].complete(0, F.models("Model-A"))
		helpers.assert_eq(times(world, "first settle"), 1)
		helpers.assert_eq(times(world, "second settle"), 1)
		F.expect_list({ table.unpack(world.trace, 3) }, { "first ready", "second ready" })
	end)

	F.it("releases a joining caller whose request is refused", function(world)
		F.launch(world, "Model-A")
		world.forget()
		local lifecycle = F.requirement(world, "second")
		lifecycle.adopt_answer = false
		local ready, cancelled = world.caller("second")
		helpers.assert_eq(world.obj.start_server("Model-A", ready, cancelled,
			{ _requirement_lifecycle = lifecycle }), false)
		F.expect_trace(world, { "repo Model-A", "second" .. ADOPTED,
			"second cancelled requirement_owner_adoption_refused" })
		helpers.assert_eq(F.count(world.obj._server_lifecycle_owner.requirement_requests), 0)
		world.probes[1].complete(0, F.models("Model-A"))
		helpers.assert_eq(world.trace[#world.trace], "Model-A ready")
	end)

	F.it("moves one request from the predecessor to its successor", function(world)
		local old = F.launch_ready(world, "Model-B")
		local predecessor = world.obj._server_lifecycle_owner
		predecessor.requirement_requests = nil
		local request, lifecycle, accepted = start_for(world, "req")
		helpers.assert_eq(accepted, true)
		F.expect_trace(world, { "repo Model-A", "req" .. ADOPTED, "terminate server" })
		helpers.assert_eq(request.owner, predecessor)
		helpers.assert_eq(predecessor.requirement_requests[request], true)
		world.forget()
		old.complete(15)
		helpers.assert_eq(times(world, "req settle"), 0)
		helpers.assert_eq(#lifecycle.requests, 1)
		helpers.assert_eq(request.owner, world.obj._server_lifecycle_owner)
		helpers.assert_eq(F.count(predecessor.requirement_requests), 0)
		world.probes[#world.probes].complete(0, F.models("Model-A"))
		helpers.assert_eq(times(world, "req settle"), 1)
	end)

	F.it("releases a replacing caller whose request is refused", function(world)
		F.launch_ready(world, "Model-B")
		local lifecycle = F.requirement(world, "req")
		lifecycle.adopt_answer = false
		local ready, cancelled = world.caller("req")
		helpers.assert_eq(world.obj.start_server("Model-A", ready, cancelled,
			{ _requirement_lifecycle = lifecycle }), false)
		F.expect_trace(world, { "repo Model-A", "req" .. ADOPTED,
			"req cancelled requirement_owner_adoption_refused" })
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Release =======
-- ==========================
-- ==========================

helpers.describe("MLX requirement release", function()
	F.it("waits for the probe of a server that already exited", function(world)
		local request = start_for(world, "req")
		world.obj.stop_server_if_needed()
		world.forget()
		world.servers[1].complete(15)
		F.expect_trace(world, { "listener proof", "reset" })
		helpers.assert_eq(request.settled, false)
		world.probes[1].complete(1, "")
		F.expect_trace(world, { "listener proof", "reset", "req settle" })
		helpers.assert_eq(request.settled, true)
	end)

	F.it("waits for the retry timer of a server that already exited", function(world)
		local request = start_for(world, "req")
		world.probes[1].complete(1, "")
		world.obj.stop_server_if_needed()
		world.servers[1].complete(15)
		helpers.assert_eq(request.settled, false)
		world.forget()
		world.timers[1].fire()
		helpers.assert_eq(times(world, "req settle"), 1)
	end)

	F.it("keeps the request while a retry or a second probe is due", function(world)
		local request = start_for(world, "req")
		world.probes[1].complete(1, "")
		helpers.assert_eq(request.settled, false)
		world.timers[1].fire()
		helpers.assert_eq(request.settled, false)
		world.create_probe = false
		world.probes[2].complete(1, "")
		world.timers[2].fire()
		helpers.assert_eq(request.settled, false)
		helpers.assert_eq(times(world, "req settle"), 0)
	end)

	F.it("releases the request when a cancelled retry finally settles", function(world)
		local request = start_for(world, "req")
		world.probes[1].complete(1, "")
		world.cancel_timer = false
		world.servers[1].stream("Starting httpd at", "")
		helpers.assert_eq(request.settled, false)
		world.forget()
		world.timers[1].settle()
		F.expect_trace(world, { "req settle" })
	end)

	F.it("releases the request at once when the ready server had only a retry pending", function(world)
		start_for(world, "req")
		world.probes[1].complete(1, "")
		world.forget()
		world.servers[1].stream("Starting httpd at", "")
		F.expect_trace(world, { "cancel timer", "req settle", "req ready" })
	end)

	F.it("releases the request with a server that crashed between probes", function(world)
		start_for(world, "req")
		world.create_probe = false
		world.probes[1].complete(1, "")
		world.obj._server_lifecycle_owner.readiness_timer = nil
		world.forget()
		world.servers[1].complete(1)
		F.expect_trace(world, { "req cancelled server_start_failed", "listener proof", "reset", "req settle" })
	end)

	F.it("leaves a request that moved to another owner during the release", function(world)
		local first = start_for(world, "first")
		local second = start_for(world, "second")
		local other = { requirement_requests = {} }
		first.lifecycle.settle = function() world.note("settled") second.owner = other end
		second.lifecycle.settle = function() world.note("settled") first.owner = other end
		world.probes[1].complete(0, F.models("Model-A"))
		helpers.assert_eq(times(world, "settled"), 1)
	end)
end)

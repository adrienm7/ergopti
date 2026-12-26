--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_readiness_handles.lua

--- ==============================================================================
--- MODULE: MLX Server Readiness Handles
--- DESCRIPTION:
--- Refuses, delays and duplicates the native probe and its retry timer. Asserts
--- which exact handle stays pinned, and when the startup closes.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

local NOT_COMMITTED = "error MLX readiness retry timer was not committed."
local PROBE_REFUSED = "error MLX readiness task cancellation refused; exact handle retained: "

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





-- ==================================
-- ==================================
-- ======= 1/ Probe Ownership =======
-- ==================================
-- ==================================

--- Asserts the startup closed and its server was signalled.
--- @param world table
--- @param probe_signals number
local function expect_closed(world, probe_signals)
	local tail = { "start MLX readiness probe" }
	for _ = 1, probe_signals do tail[#tail + 1] = "terminate probe" end
	tail[#tail + 1] = "Model-A cancelled server_start_failed"
	tail[#tail + 1] = "terminate server"
	F.expect_list({ table.unpack(world.trace, #world.trace - #tail + 1) }, tail)
end

helpers.describe("MLX readiness probe ownership", function()
	F.it("releases a probe whose refused start left nothing running", function(world)
		world.start_probe = false
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		expect_closed(world, 0)
		helpers.assert_nil(world.gc_root[world.probes[1]])
		helpers.assert_nil(world.obj._server_lifecycle_owner.readiness_task_owner)
		F.expect_no_error(world)
	end)

	F.it("releases a probe that completed inside its refused start", function(world)
		world.refused_keeps_running = true
		world.start_probe = function(task) task.complete(0, F.models("Model-A")) task.running = true return false end
		F.launch(world, "Model-A")
		expect_closed(world, 0)
		helpers.assert_nil(world.gc_root[world.probes[1]])
		helpers.assert_eq(world.obj._server_ready, false)
		helpers.assert_nil(world.obj._server_lifecycle_owner.readiness_task_owner)
	end)

	F.it("pins a probe that still runs after a refused start until it completes", function(world)
		for _, running in ipairs({ true, "raise", "missing", 1 }) do
			world.forget()
			world.refused_keeps_running = true
			world.start_probe = function(task)
				if running == "missing" then task.isRunning = nil end
				if running == "raise" then world.running_answer = function() error("state", 0) end end
				if running == 1 then world.running_answer = 1 end
				return false
			end
			F.launch(world, "Model-A")
			expect_closed(world, 1)
			if running ~= "raise" then F.expect_no_error(world) end
			local probe = world.probes[#world.probes]
			helpers.assert_eq(world.gc_root[probe], true)
			local raised = 0
			for _, line in ipairs(world.logs) do
				if line:find("error MLX readiness start refusal running-state probe raised: state", 1, true) == 1 then
					raised = raised + 1
				end
			end
			helpers.assert_eq(raised, running == "raise" and 1 or 0)
			world.forget()
			helpers.assert_eq(probe.complete(0, F.models("Model-A")), true)
			F.expect_trace(world, {})
			helpers.assert_nil(world.gc_root[probe])
			helpers.assert_eq(world.obj._server_ready, false)
			world.running_answer = nil
			world.servers[#world.servers].complete(15)
		end
	end)

	F.it("signals an in-flight probe once when the server is ready first", function(world)
		local server, probe, owner = launch(world)
		server.stream("Starting httpd at 127.0.0.1", "")
		F.expect_trace(world, { "terminate probe", "Model-A ready" })
		helpers.assert_eq(world.gc_root[probe], true)
		helpers.assert_eq(owner.readiness_task_owner.termination_accepted, true)
		helpers.assert_eq(owner.readiness_task_owner.authorized, false)
		F.expect_no_error(world)
		helpers.assert_eq(probe.complete(0, F.models("Model-A")), true)
		F.expect_trace(world, { "terminate probe", "Model-A ready" })
		helpers.assert_nil(world.gc_root[probe])
		helpers.assert_nil(owner.readiness_task_owner)
	end)
end)

helpers.describe("MLX readiness probe ownership (2)", function()
	F.it("keeps the exact probe handle when its signal is refused", function(world)
		for _, case in ipairs({ { false, "false" }, { "nil", "nil" }, { function() error("sig", 0) end, "sig" } }) do
			local server = F.launch(world, "Model-A")
			local probe = world.probes[#world.probes]
			world.forget()
			world.terminate_probe = case[1]
			if case[1] == "nil" then world.terminate_probe = nil end
			server.stream("Starting httpd at", "")
			F.expect_trace(world, { "terminate probe", "Model-A ready" })
			local lines = {}
			for _, line in ipairs(world.logs) do
				if line:find(PROBE_REFUSED .. case[2], 1, true) == 1 then lines[#lines + 1] = line end
			end
			helpers.assert_eq(#lines, 1)
			helpers.assert_eq(world.gc_root[probe], true)
			helpers.assert_eq(world.obj._server_lifecycle_owner.readiness_task_owner.termination_accepted, false)
			world.obj.stop_server_if_needed()
			server.complete(15)
		end
	end)

	F.it("keeps a probe that cannot be signalled", function(world)
		local server, probe = launch(world)
		probe.terminate = nil
		server.stream("Starting httpd at", "")
		F.expect_log(world, PROBE_REFUSED .. "false.")
		helpers.assert_eq(world.gc_root[probe], true)
	end)

	F.it("trusts a completion delivered inside the signal", function(world)
		local server, probe, owner = launch(world)
		world.terminate_probe = function(task) task.complete(15, "") return false end
		server.stream("Starting httpd at", "")
		F.expect_trace(world, { "terminate probe", "Model-A ready" })
		F.expect_no_error(world)
		helpers.assert_nil(world.gc_root[probe])
		helpers.assert_nil(owner.readiness_task_owner)
	end)

	F.it("never overwrites an occupied probe slot", function(world)
		local _, probe, owner = launch(world)
		probe.complete(1, "")
		world.forget()
		owner.readiness_task_owner = { settled = true }
		world.timers[1].fire()
		F.expect_trace(world, { "Model-A cancelled server_start_failed", "terminate server" })
		helpers.assert_eq(#world.probes, 1)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Retry Timers =======
-- ===============================
-- ===============================

helpers.describe("MLX readiness retry timers", function()
	F.it("closes the startup when the retry cannot be armed", function(world)
		for _, mode in ipairs({ "refused", "debt", "raise" }) do
			world.timer_mode = mode
			F.launch(world, "Model-A")
			local owner = world.obj._server_lifecycle_owner
			world.forget()
			helpers.assert_eq(world.probes[#world.probes].complete(1, ""), true)
			F.expect_trace(world, { "timer 0.5", "Model-A cancelled server_start_failed", "terminate server" })
			F.expect_log(world, NOT_COMMITTED)
			F.expect_log(world, "error Callback 'MLX readiness retry timer' raised", mode == "raise" and 1 or 0)
			local handle = world.timers[#world.timers]
			helpers.assert_eq(owner.readiness_timer, mode == "debt" and handle or nil)
			world.forget()
			if mode == "debt" then helpers.assert_eq(handle.fire(), false) end
			F.expect_trace(world, {})
			owner.readiness_timer = nil
			world.servers[#world.servers].complete(15)
		end
	end)

	F.it("never overwrites an occupied timer slot", function(world)
		local _, probe, owner = launch(world)
		local other = { timer = {} }
		owner.readiness_timer = other
		probe.complete(1, "")
		F.expect_trace(world, { "Model-A cancelled server_start_failed", "terminate server" })
		F.expect_log(world, "error MLX readiness retry refused without an empty exact slot.")
		helpers.assert_eq(owner.readiness_timer, other)
	end)

	F.it("cancels a pending retry when the server is ready first", function(world)
		local server, probe, owner = launch(world)
		probe.complete(1, "")
		world.forget()
		server.stream("Starting httpd at", "")
		F.expect_trace(world, { "cancel timer", "Model-A ready" })
		helpers.assert_nil(owner.readiness_timer)
		F.expect_no_error(world)
	end)

	F.it("retains a retry whose cancellation is refused until it settles", function(world)
		for _, answer in ipairs({ false, 1, "raise" }) do
			local server = F.launch(world, "Model-A")
			local owner = world.obj._server_lifecycle_owner
			world.probes[#world.probes].complete(1, "")
			local handle = world.timers[#world.timers]
			world.forget()
			world.cancel_timer = answer == "raise" and function() error("cancel") end or answer
			server.stream("Starting httpd at", "")
			F.expect_trace(world, { "cancel timer", "observe timer", "Model-A ready" })
			F.expect_log(world, "error Callback 'MLX readiness retry cancellation' raised", answer == "raise" and 1 or 0)
			helpers.assert_eq(owner.readiness_timer, handle)
			helpers.assert_eq(owner.readiness_timer_observed, handle)
			local probes = #world.probes
			handle.settle()
			helpers.assert_nil(owner.readiness_timer)
			helpers.assert_nil(owner.readiness_timer_observed)
			helpers.assert_eq(handle.fire(), false)
			helpers.assert_eq(#world.probes, probes)
			world.cancel_timer = true
			world.obj.stop_server_if_needed()
			server.complete(15)
		end
	end)
end)

helpers.describe("MLX readiness retry timers (2)", function()
	F.it("does not mark a retry observed when the observer is refused", function(world)
		for _, answer in ipairs({ false, 1, "raise" }) do
			local server = F.launch(world, "Model-A")
			local owner = world.obj._server_lifecycle_owner
			world.probes[#world.probes].complete(1, "")
			world.forget()
			world.cancel_timer = false
			world.observe_timer = answer == "raise" and function() error("observe") end or answer
			server.stream("Starting httpd at", "")
			F.expect_log(world, "error Callback 'MLX readiness retry settlement observation' raised",
				answer == "raise" and 1 or 0)
			helpers.assert_nil(owner.readiness_timer_observed)
			helpers.assert_eq(owner.readiness_timer, world.timers[#world.timers])
			world.obj.stop_server_if_needed()
			server.complete(15)
		end
	end)

	F.it("ignores a revoked retry that the runloop still delivers", function(world)
		local server, probe, owner = launch(world)
		probe.complete(1, "")
		world.cancel_timer = false
		world.observe_timer = false
		server.stream("Starting httpd at", "")
		world.forget()
		owner.readiness_timer_observed = "stale"
		helpers.assert_eq(world.timers[1].fire(), false)
		F.expect_trace(world, {})
		helpers.assert_nil(owner.readiness_timer)
		helpers.assert_nil(owner.readiness_timer_observed)
		helpers.assert_eq(world.timers[1].fire(), false)
	end)

	F.it("closes the startup when a retry raises", function(world)
		local _, probe = launch(world)
		probe.complete(1, "")
		world.forget()
		world.create_probe = function() error("native", 0) end
		helpers.assert_eq(world.timers[1].fire(), false)
		F.expect_trace(world, { "task MLX readiness probe", "Model-A cancelled server_start_failed",
			"terminate server" })
		helpers.assert_true(world.logs[1]:find(
			"error Async callback 'MLX readiness retry timer' raised: native", 1, true) == 1, world.logs[1])
	end)

	F.it("ignores a late probe or retry after the startup closed", function(world)
		local server, probe = launch(world)
		world.terminate_server = false
		world.terminate_probe = false
		probe.complete(1, "")
		world.obj.stop_server_if_needed()
		server.stream("line", "")
		world.on_decode = function() error("close it") end
		world.timers[1].fire()
		world.probes[2].complete(0, "{}")
		world.forget()
		world.on_decode = nil
		server.stream("Starting httpd at", "")
		F.expect_trace(world, {})
		helpers.assert_eq(world.obj._server_ready, false)
	end)
end)

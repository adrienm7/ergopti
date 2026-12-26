--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_process_events.lua

--- ==============================================================================
--- MODULE: MLX Server Native Events
--- DESCRIPTION:
--- Drives refused and early starts and the exit of a launched server. Asserts the
--- diagnosis written and who still owns the process afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

--- Launches Model-A and drops the launch trace.
--- @param world table
--- @param opts table|nil
--- @return table server
--- @return table owner
local function launch(world, opts)
	local server = F.launch(world, "Model-A", opts)
	world.forget()
	return server, world.obj._server_lifecycle_owner
end

--- Asserts that nothing owns a server any more.
--- @param world table
local function expect_unowned(world)
	helpers.assert_nil(world.obj._server_lifecycle_owner)
	helpers.assert_nil(world.obj._server_owner)
	helpers.assert_nil(world.obj._server_identity)
	helpers.assert_nil(world.deps.active_tasks.mlx_server)
	helpers.assert_nil(world.gc_root.mlx_server)
	helpers.assert_eq(world.obj._server_ready, false)
end





-- ===============================
-- ===============================
-- ======= 1/ Native Start =======
-- ===============================
-- ===============================

local HEAD = { "repo Model-A", "curl check the MLX adoption probe", "reset awaiting pgid",
	"hf path Org/Model-A", "task MLX server launch", "start MLX server launch" }

--- Asserts the trace after the native start call.
--- @param world table
--- @param tail table
local function expect_after_start(world, tail)
	F.expect_list({ table.unpack(world.trace, 1, #HEAD) }, HEAD)
	F.expect_list({ table.unpack(world.trace, #HEAD + 1) }, tail)
end

helpers.describe("MLX server native start", function()
	F.it("releases a refused server that is proved not running", function(world)
		world.start_server = false
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		expect_after_start(world, { "Model-A cancelled server_start_failed", "listener proof", "reset" })
		expect_unowned(world)
		F.expect_no_error(world)
		world.servers[1].complete(1)
		expect_after_start(world, { "Model-A cancelled server_start_failed", "listener proof", "reset" })
	end)

	F.it("signals a refused server that still runs and keeps it until it ends", function(world)
		world.start_server = false
		world.refused_keeps_running = true
		local task, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		expect_after_start(world, { "Model-A cancelled server_start_failed", "terminate server" })
		local owner = world.obj._server_lifecycle_owner
		helpers.assert_eq(owner.intent.kind, "start_refusal")
		helpers.assert_eq(owner.authorized, false)
		helpers.assert_eq(world.gc_root.mlx_server, task)
		helpers.assert_eq(world.deps.active_tasks.mlx_server, task)
		world.forget()
		helpers.assert_eq(task.complete(1), true)
		F.expect_trace(world, { "listener proof", "reset" })
		F.expect_list(world.logs, { "debug MLX listener absence proved on port 3460." })
		expect_unowned(world)
	end)

	F.it("names the refused server whose state cannot be read", function(world)
		world.start_server = false
		world.running_answer = function() error("state", 0) end
		F.launch(world, "Model-A")
		local seen = 0
		for _, line in ipairs(world.logs) do
			if line:find("error MLX server start refusal running-state probe raised: state", 1, true) == 1 then
				seen = seen + 1
			end
		end
		helpers.assert_eq(seen, 1)
		expect_after_start(world, { "Model-A cancelled server_start_failed", "terminate server" })
	end)

	F.it("replays a completion delivered inside a refused start", function(world)
		world.refused_keeps_running = true
		world.start_server = function(task)
			helpers.assert_eq(task.complete(3), true)
			helpers.assert_eq(task.complete(4), true)
			task.running = true
			return false
		end
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		expect_after_start(world, { "Model-A cancelled server_start_failed", "listener proof", "reset" })
		F.expect_no_error(world)
		expect_unowned(world)
	end)

	F.it("replays the first completion delivered inside an accepted start", function(world)
		world.start_server = function(task) task.complete(3) task.complete(4) return true end
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		expect_after_start(world, { "Model-A cancelled server_start_failed", "listener proof", "reset" })
		F.expect_log(world, "error MLX server for model ‘Model-A’ crashed (code 3).")
		F.expect_log(world, "info MLX server task started for model ‘Model-A’.", 0)
		expect_unowned(world)
	end)
end)

helpers.describe("MLX server native start (2)", function()
	F.it("reports no launch when a stop took the server during its start", function(world)
		world.execute_answer = function() return false end
		world.start_server = function() world.obj._server_lifecycle_owner = { settled = true } return true end
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		expect_after_start(world, {})
		world.obj._server_lifecycle_owner = nil
		world.deps.active_tasks.mlx_server = nil
		world.forget()
		world.start_server = function() world.obj._server_lifecycle_owner.phase = "cleanup" return true end
		_, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		expect_after_start(world, {})
	end)

	F.it("reports no launch when its completion left a cleanup owner", function(world)
		world.execute_answer = function() return false end
		world.start_server = function(task) task.complete(1) return true end
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		F.expect_log(world, "info MLX server task started for model ‘Model-A’.", 0)
		helpers.assert_eq(world.obj._server_lifecycle_owner.phase, "cleanup")
		helpers.assert_eq(#world.probes, 0)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Process Exit =======
-- ===============================
-- ===============================

local PROVED = "debug MLX listener absence proved on port 3460."

helpers.describe("MLX server process exit", function()
	F.it("diagnoses an exit before readiness by its code", function(world)
		for _, case in ipairs({
			{ 15, { "info MLX server process was terminated before readiness." } },
			{ 0, { "error MLX server for model ‘Model-A’ exited before readiness (code 0)." } },
			{ 7, { "error MLX server for model ‘Model-A’ crashed (code 7).",
				"info MLX server process exited with code 7." } },
		}) do
			local server = launch(world)
			server.complete(case[1])
			local expected = { table.unpack(case[2]) }
			expected[#expected + 1] = PROVED
			F.expect_list(world.logs, expected)
			F.expect_trace(world, { "Model-A cancelled server_start_failed", "listener proof", "reset" })
			expect_unowned(world)
			world.forget()
			server.complete(case[1])
			F.expect_trace(world, {})
			F.expect_list(world.logs, {})
			world.probes[#world.probes].complete(1, "")
		end
	end)

	F.it("reports the exit of a ready server without failing anyone", function(world)
		for _, code in ipairs({ 0, 1 }) do
			local server = F.launch_ready(world, "Model-A")
			server.complete(code)
			F.expect_list(world.logs, { "info MLX server process exited with code " .. code .. ".", PROVED })
			F.expect_trace(world, { "listener proof", "reset" })
			expect_unowned(world)
		end
	end)

	F.it("ignores output that arrives after a ready server exited", function(world)
		local server = F.launch_ready(world, "Model-A")
		server.complete(0)
		world.forget()
		helpers.assert_eq(server.stream("late line", ""), false)
		F.expect_trace(world, {})
		F.expect_list(world.logs, {})
	end)

	F.it("quotes the most informative line of a crash", function(world)
		for _, case in ipairs({
			{ "a\nLoad ERROR here\nTraceback\nlast", "Load ERROR here" },
			{ "a\nTraceback (most recent)\nlast", "Traceback (most recent)" },
			{ "a\nCaught Exception\nlast", "Caught Exception" },
			{ "a\nCUDA missing\nlast", "CUDA missing" },
			{ "a\nb\nlast", "last" }, { "only", "only" },
		}) do
			local server = launch(world)
			server.stream(case[1], "")
			server.complete(9)
			F.expect_log(world, "error MLX server for model ‘Model-A’ crashed (code 9): " .. case[2])
			world.probes[#world.probes].complete(1, "")
		end
	end)

	F.it("still releases the process when its diagnosis raises", function(world)
		local server = launch(world)
		world.on_log = function(_, text)
			if text:find("terminated before readiness", 1, true) then error("sink", 0) end
		end
		server.complete(15)
		F.expect_trace(world, { "Model-A cancelled server_start_failed", "listener proof", "reset" })
		helpers.assert_true(world.logs[2]:find(
			"error Async callback 'MLX server completion' raised: sink", 1, true) == 1, world.logs[2])
		expect_unowned(world)
	end)
end)

helpers.describe("MLX server process exit (3)", function()
	F.it("leaves handles that belong to a newer server", function(world)
		local server = launch(world)
		local newer = {}
		world.deps.active_tasks.mlx_server = newer
		world.gc_root.mlx_server = newer
		world.obj._server_owner = newer
		server.complete(15)
		helpers.assert_eq(world.deps.active_tasks.mlx_server, newer)
		helpers.assert_eq(world.gc_root.mlx_server, newer)
		helpers.assert_eq(world.obj._server_owner, newer)
	end)
end)

helpers.describe("MLX server process exit (2)", function()
	F.it("ignores the exit of a server it no longer owns", function(world)
		local server, owner = launch(world)
		for _, foreign in ipairs({ { phase = "native", task = {} }, { phase = "adopted", task = server }, false,
			{ phase = "native", task = server, completion_seen = true, authorized = true } }) do
			world.obj._server_lifecycle_owner = foreign
			server.complete(15)
			F.expect_trace(world, {})
			helpers.assert_eq(world.obj._server_owner, server)
			F.expect_list(world.logs, {})
			if foreign then
				helpers.assert_true(foreign.phase ~= "cleanup")
				helpers.assert_eq(foreign.completion_seen, foreign.authorized)
			end
		end
		world.obj._server_lifecycle_owner = owner
		server.complete(15)
		expect_unowned(world)
		helpers.assert_eq(owner.completion_seen, true)
	end)

	F.it("releases a process that ended without a shared task table", function(world)
		local server = launch(world)
		world.deps.active_tasks = nil
		server.complete(15)
		helpers.assert_nil(world.gc_root.mlx_server)
		helpers.assert_nil(world.obj._server_lifecycle_owner)
	end)
end)

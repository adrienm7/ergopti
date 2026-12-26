--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_start_entry.lua

--- ==============================================================================
--- MODULE: MLX Server Start Gates
--- DESCRIPTION:
--- Drives obj.start_server up to the native launch: request freshness, repository
--- lookup, joining a startup in flight and the cold-launch gates. Asserts the exact
--- ordered effects, so a lost gate shows as an effect that ran too late.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

local COLD_TRACE = {
	"repo Model-A", "curl check the MLX adoption probe", "reset awaiting pgid", "hf path Org/Model-A",
	"task MLX server launch", "start MLX server launch", "task MLX readiness probe", "start MLX readiness probe",
}

--- Returns opts whose freshness a test can end from a log line.
--- @param world table
--- @param needle string|nil Log text that makes the request stale.
--- @return table opts
local function fresh_until(world, needle)
	local current = true
	world.expire = function() current = false end
	world.on_log = function(_, text)
		if needle and text:find(needle, 1, true) then current = false end
	end
	return { is_current = function() return current end }
end





-- ================================
-- ================================
-- ======= 1/ Request Entry =======
-- ================================
-- ================================

helpers.describe("MLX start request entry", function()
	F.it("launches a cold server in one exact order", function(world)
		local task, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		F.expect_trace(world, COLD_TRACE)
		F.expect_list(world.logs, {
			"info Ensuring MLX server for model Model-A…",
			"info Starting MLX server process for model Model-A — output prefixed [MLX-SERVER] in " .. F.LOG_FILE,
			"debug MLX server bash_cmd: " .. task.args[2],
			"info MLX server task started for model ‘Model-A’.",
		})
		helpers.assert_eq(world.queries[1], "/usr/bin/curl --silent --max-time 1 --no-keepalive "
			.. "-H 'Connection: close' http://127.0.0.1:3460/v1/models")
		helpers.assert_eq(#world.queries, 1)
		helpers.assert_eq(task.executable, "/bin/bash")
		helpers.assert_eq(task.args[1], "-c")
		helpers.assert_eq(#task.args, 2)
		helpers.assert_eq(world.obj._server_target, "Model-A")
		helpers.assert_eq(world.obj._server_port, 3460)
		helpers.assert_eq(world.obj._server_ready, false)
		helpers.assert_eq(world.obj._server_owner, task)
		helpers.assert_eq(world.deps.active_tasks.mlx_server, task)
		helpers.assert_eq(world.gc_root.mlx_server, task)
		helpers.assert_eq(world.gc_root[world.probes[1]], true)
		local owner = world.obj._server_lifecycle_owner
		helpers.assert_eq(owner.task, task)
		helpers.assert_eq(owner.phase, "native")
		helpers.assert_eq(owner.completion_seen, false)
		helpers.assert_eq(owner.settled, false)
		helpers.assert_eq(owner.stop_requested, false)
		helpers.assert_nil(owner.intent)
		helpers.assert_eq(owner.epoch, 1)
		helpers.assert_eq(owner.authorized, true)
		helpers.assert_eq(owner.start_committed, true)
		helpers.assert_eq(owner.startup_closed, false)
		helpers.assert_eq(owner.readiness_revoked, false)
		helpers.assert_nil(owner.readiness_timer)
		helpers.assert_nil(owner.readiness_timer_observed)
		helpers.assert_eq(type(owner.requirement_requests), "table")
		helpers.assert_eq(owner.identity, world.obj._server_identity)
		helpers.assert_eq(owner.identity.backend, "mlx")
		helpers.assert_eq(owner.identity.model, "Model-A")
		helpers.assert_eq(owner.identity.port, 3460)
	end)

	F.it("ignores options that are not a table", function(world)
		local _, accepted = F.launch(world, "Model-A", "options")
		helpers.assert_eq(accepted, true)
		F.expect_trace(world, COLD_TRACE)
	end)

	F.it("targets the pinned port of a deferred request, not the live one", function(world)
		F.launch(world, "Model-A", { _mlx_port = "4000" })
		helpers.assert_eq(world.obj._server_port, 4000)
		helpers.assert_true(world.queries[1]:find("127.0.0.1:4000/", 1, true) ~= nil)
		helpers.assert_eq(world.probes[1].args[7], "http://127.0.0.1:4000/v1/models")
	end)

	F.it("releases the caller when the model has no repository", function(world)
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-A", "Model-A cancelled repository_unavailable" })
		F.expect_list(world.logs, {
			"warn Cannot start MLX server: no repository found for model Model-A." })
		helpers.assert_eq(world.obj.start_server("Model-A"), false)
	end, function(world) world.repo = false end)
end)

helpers.describe("MLX start request entry (2)", function()
	for _, case in ipairs({ "false", "truthy", "raise" }) do
		F.it("refuses a request that is not literally current: " .. case, function(world)
			local _, accepted = F.launch(world, "Model-A", { is_current = function()
				if case == "raise" then error("freshness") end
				return case == "truthy" and 1 or false
			end })
			helpers.assert_eq(accepted, false)
			F.expect_trace(world, { "Model-A cancelled stale" })
			F.expect_list(world.logs, case == "raise"
				and { "error Callback 'MLX server freshness check' raised" } or {})
		end)
	end

	F.it("stops before the adoption probe once the request is stale", function(world)
		local _, accepted = F.launch(world, "Model-A", fresh_until(world, "Ensuring MLX server"))
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-A", "Model-A cancelled stale" })
	end)

	F.it("contains a cancellation callback that raises", function(world)
		helpers.assert_eq(world.obj.start_server("Model-A", nil, function() error("caller") end), false)
		F.expect_log(world, "error Callback 'MLX server on_cancel' raised")
	end, function(world) world.repo = false end)

	F.it("refuses a published task that has no owner", function(world)
		world.deps.active_tasks.mlx_server = {}
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-A", "Model-A cancelled lifecycle_owner_unavailable" })
		F.expect_log(world, "error Cannot replace MLX server: native task has no exact lifecycle owner.")
	end)

	F.it("launches without a shared task table", function(world)
		world.deps.active_tasks = nil
		local task, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(world.gc_root.mlx_server, task)
	end)

	F.it("does not probe for adoption beside a task published during the gate", function(world)
		F.launch(world, "Model-A", { is_current = function()
			if world.trace[1] ~= nil then world.deps.active_tasks.mlx_server = {} end
			return true
		end })
		helpers.assert_eq(#world.queries, 0)
		helpers.assert_eq(world.trace[2], "reset awaiting pgid")
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Joining A Startup =======
-- ====================================
-- ====================================

helpers.describe("MLX join of a startup in flight", function()
	F.it("queues each duplicate request and drains them once ready", function(world)
		local task = F.launch(world, "Model-A")
		world.forget()
		local ready, cancelled = world.caller("second")
		helpers.assert_eq(world.obj.start_server("Model-A", ready, cancelled), true)
		helpers.assert_eq(world.obj.start_server("Model-A", nil, cancelled), true)
		helpers.assert_eq(world.obj.start_server("Model-A", (world.caller("fourth"))), true)
		helpers.assert_eq(world.obj.start_server("Model-A"), true)
		F.expect_trace(world, { "repo Model-A", "repo Model-A", "repo Model-A", "repo Model-A" })
		helpers.assert_eq(#world.obj._server_waiters, 3)
		F.expect_log(world, "debug Existing MLX owner found — phase=native, running=true, "
			.. "server_target='Model-A', target_model='Model-A', server_port='3460', target_port='3460'.", 4)
		F.expect_log(world, "info MLX server for 'Model-A' still starting — joined as waiter #1.")
		F.expect_log(world, "info MLX server for 'Model-A' still starting — joined as waiter #2.")
		F.expect_log(world, "info MLX server for 'Model-A' still starting — joined as waiter #3.")
		F.expect_log(world, "info MLX server already ready for 'Model-A' — reusing.", 0)
		world.forget()
		task.stream("Uvicorn running on", "")
		F.expect_trace(world, { "terminate probe", "Model-A ready", "second ready", "fourth ready" })
		helpers.assert_eq(#world.obj._server_waiters, 0)
	end)

	F.it("creates the waiter list when none exists", function(world)
		F.launch(world, "Model-A")
		world.obj._server_waiters = nil
		helpers.assert_eq(world.obj.start_server("Model-A", function() end), true)
		helpers.assert_eq(#world.obj._server_waiters, 1)
	end)

	F.it("refuses an owner whose published task differs", function(world)
		F.launch_ready(world, "Model-A")
		world.deps.active_tasks.mlx_server = {}
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-A", "Model-A cancelled lifecycle_owner_mismatch" })
		F.expect_log(world, "error Cannot replace MLX server: active task and lifecycle owner disagree.")
	end)

	F.it("ignores an owner that already settled", function(world)
		world.obj._server_lifecycle_owner = { settled = true }
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		F.expect_trace(world, COLD_TRACE)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Cold Launch Gates =======
-- ====================================
-- ====================================

helpers.describe("MLX cold launch gates", function()
	F.it("stops before the endpoint reset once the request is stale", function(world)
		local opts = fresh_until(world)
		world.probe_body = "{}"
		world.on_decode = function() world.expire() return {} end
		local _, accepted = F.launch(world, "Model-A", opts)
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-A", "curl check the MLX adoption probe", "Model-A cancelled stale" })
	end)

	F.it("publishes nothing when the endpoints cannot reset", function(world)
		world.reset_answer = false
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-A", "curl check the MLX adoption probe", "reset awaiting pgid",
			"Model-A cancelled endpoint_reset_refused" })
		F.expect_log(world, "error Cold server launch refused MLX endpoint reset: false.")
		helpers.assert_nil(world.obj._server_identity)
		helpers.assert_nil(world.obj._server_target)
	end)

	F.it("reports an endpoint owner that is no module at all", function(world)
		local _, accepted = F.launch(world, "Model-A", { _mlx_port = 4000 })
		helpers.assert_eq(accepted, false)
		F.expect_log(world, "error Cold server launch refused MLX endpoint reset: false.")
	end, function(world) world.api = true end)

	F.it("launches without an endpoint path setter", function(world)
		world.api.set_model_hf_path = nil
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
	end)

	F.it("creates no task for a request that expires while its diagnostic is written", function(world)
		local _, accepted = F.launch(world, "Model-A", fresh_until(world, "Starting MLX server process"))
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(world.trace[#world.trace], "Model-A cancelled stale")
		helpers.assert_eq(#world.servers, 0)
	end)

	F.it("yields to an owner or an epoch published while its diagnostic is written", function(world)
		for _, field in ipairs({ "_server_lifecycle_owner", "_server_transition_epoch" }) do
			world.forget()
			world.on_log = function(_, text)
				if text:find("Starting MLX server process", 1, true) then
					world.obj[field] = field == "_server_transition_epoch" and 99 or { settled = true }
				end
			end
			local _, accepted = F.launch(world, "Model-A")
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(world.trace[#world.trace], "Model-A cancelled superseded")
			helpers.assert_eq(#world.servers, 0)
			world.obj._server_lifecycle_owner = nil
		end
	end)

	F.it("releases waiters left by an earlier process and clears readiness", function(world)
		world.obj._server_ready = true
		world.obj._server_waiters = {
			{ on_cancel = function() world.note("old waiter cancelled") end },
			function() world.note("a plain waiter only hears about readiness") end,
			{ on_cancel = function() error("waiter") end },
		}
		F.launch(world, "Model-A")
		helpers.assert_eq(world.trace[5], "old waiter cancelled")
		helpers.assert_eq(world.obj._server_ready, false)
		helpers.assert_eq(#world.obj._server_waiters, 0)
		F.expect_log(world, "error Callback 'MLX server waiter on_cancel' raised")
	end)
end)

helpers.describe("MLX cold launch gates (2)", function()
	F.it("releases everything when no native task can be created", function(world)
		world.create_server = false
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-A", "curl check the MLX adoption probe", "reset awaiting pgid",
			"hf path Org/Model-A", "task MLX server launch", "Model-A cancelled server_start_failed" })
		helpers.assert_nil(world.obj._server_identity)
		helpers.assert_nil(world.obj._server_target)
		helpers.assert_nil(world.obj._server_port)
		helpers.assert_nil(world.obj._server_lifecycle_owner)
		helpers.assert_eq(world.obj._server_ready, false)
	end)
end)

--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_start_replacement.lua

--- ==============================================================================
--- MODULE: MLX Server Replacement
--- DESCRIPTION:
--- Starts a second identity over a running one. Asserts that the successor launches
--- only after the predecessor settled, and that every caller gets one terminal.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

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





-- =====================================
-- =====================================
-- ======= 1/ Replacing A Server =======
-- =====================================
-- =====================================

local QUEUED = "info MLX server identity changed — queueing replacement after exact predecessor settlement."

helpers.describe("MLX replacement of another identity", function()
	F.it("stops the predecessor, then launches with the captured port and options", function(world)
		local old = F.launch_ready(world, "Model-A")
		local current_calls = 0
		local opts = { is_current = function() current_calls = current_calls + 1 return true end }
		local _, accepted = F.launch(world, "Model-B", opts)
		helpers.assert_eq(accepted, true)
		F.expect_trace(world, { "repo Model-B", "terminate server" })
		F.expect_log(world, QUEUED)
		F.expect_log(world, "debug Existing MLX owner found — phase=native, running=true, "
			.. "server_target='Model-A', target_model='Model-B', server_port='3460', target_port='3460'.")
		helpers.assert_eq(world.obj._server_lifecycle_owner.intent.kind, "replace")
		helpers.assert_nil(opts._mlx_port)
		world.port = 9999
		world.forget()
		current_calls = 0
		old.complete(15)
		F.expect_trace(world, { "listener proof", "reset", "repo Model-B", "curl check the MLX adoption probe",
			"reset awaiting pgid", "hf path Org/Model-B", "task MLX server launch", "start MLX server launch",
			"task MLX readiness probe", "start MLX readiness probe" })
		helpers.assert_true(current_calls > 0, "the successor keeps the caller's freshness check")
		helpers.assert_eq(world.obj._server_port, 3460)
		helpers.assert_eq(world.obj._server_target, "Model-B")
		F.expect_no_error(world)
		world.servers[2].stream("Uvicorn running on", "")
		helpers.assert_eq(world.trace[#world.trace], "Model-B ready")
	end)

	F.it("launches at once when the predecessor settles inside its stop", function(world)
		F.launch_ready(world, "Model-A")
		world.terminate_server = function(task) task.complete(15) return true end
		local ready, cancelled = world.caller("Model-B")
		helpers.assert_eq(world.obj.start_server("Model-B", ready, cancelled), true)
		helpers.assert_eq(#world.servers, 2)
		local waiters = world.obj._server_waiters
		world.obj.start_server("Model-B", world.caller("joined"))
		helpers.assert_eq(#waiters, 1)
		for _, entry in ipairs(world.trace) do
			helpers.assert_true(entry:find("cancelled", 1, true) == nil, entry)
		end
	end)

	F.it("releases the predecessor's waiters without a reason", function(world)
		F.launch(world, "Model-A")
		world.obj.start_server("Model-A", world.caller("joined"))
		-- An owner whose stop reports no acceptance hook leaves its queue to the replacement.
		world.obj._server_lifecycle_owner.on_stop_accepted = nil
		world.forget()
		F.launch(world, "Model-B")
		F.expect_trace(world, { "repo Model-B", "terminate server", "joined cancelled nil" })
		helpers.assert_eq(#world.obj._server_waiters, 0)
	end)

	F.it("releases a waiter once when the stop itself already drained the queue", function(world)
		F.launch(world, "Model-A")
		world.obj._server_waiters = { { on_cancel = function() world.note("raw waiter cancelled") end } }
		world.forget()
		F.launch(world, "Model-B")
		F.expect_trace(world, { "repo Model-B", "terminate server", "Model-A cancelled server_start_failed",
			"raw waiter cancelled" })
	end)

	F.it("keeps a caller that joined the successor during a synchronous handover", function(world)
		F.launch_ready(world, "Model-A")
		world.terminate_server = function(task) task.complete(15) return true end
		world.start_server = function()
			world.start_server = true
			world.obj.start_server("Model-B", world.caller("joined"))
			return true
		end
		F.launch(world, "Model-B")
		world.servers[2].stream("Uvicorn running on", "")
		helpers.assert_eq(world.trace[#world.trace], "joined ready")
	end)
end)

helpers.describe("MLX replacement of another identity (2)", function()
	F.it("replaces a cleanup owner even when its old task still claims to run", function(world)
		local old = F.launch_ready(world, "Model-A")
		world.execute_answer = function() return false end
		old.complete(1)
		world.running_answer = true
		world.execute_answer = function() return true end
		world.forget()
		F.launch(world, "Model-A")
		F.expect_log(world, QUEUED)
		helpers.assert_eq(#world.servers, 2)
	end)

	F.it("replaces a ready server that has no waiter list", function(world)
		F.launch_ready(world, "Model-A")
		world.obj._server_waiters = nil
		local _, accepted = F.launch(world, "Model-B")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(#world.obj._server_waiters, 0)
	end)

	F.it("replaces an identical request it can no longer join", function(world)
		for _, change in ipairs({
			function(owner) owner.stop_requested = true end,
			function(owner) owner.identity = nil end,
			function(owner) owner.startup_closed = true end,
			function(owner) owner.identity = { backend = "other", model = "Model-A", port = 3460 } end,
			function(owner) owner.identity = { backend = "mlx", model = "Model-B", port = 3460 } end,
			function(owner) owner.identity = { backend = "mlx", model = "Model-A", port = 1 } end,
			function() world.running_answer = false end,
			function() world.running_answer = 1 end,
			function() world.running_answer = function() error("running") end end,
			function(owner) owner.task.isRunning = nil end,
		}) do
			F.launch_ready(world, "Model-A")
			change(world.obj._server_lifecycle_owner)
			F.launch(world, "Model-A")
			F.expect_log(world, QUEUED)
			F.expect_log(world, "info MLX server already ready for 'Model-A' — reusing.", 0)
			world.running_answer = nil
			world.obj._server_lifecycle_owner = nil
			world.deps.active_tasks.mlx_server = nil
		end
	end)

	F.it("replaces an adopted server without a native task", function(world)
		world.probe_body = F.models("Model-A")
		F.launch(world, "Model-A")
		world.forget()
		local _, accepted = F.launch(world, "Model-B")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(world.trace[2], "listener proof")
		helpers.assert_eq(#world.servers, 1)
		F.expect_log(world, "debug Existing MLX owner found — phase=adopted, running=true, "
			.. "server_target='Model-A', target_model='Model-B', server_port='3460', target_port='3460'.")
	end)

	F.it("retires a detached cleanup owner before launching", function(world)
		world.execute_answer = function() return false end
		world.obj.stop_server_if_needed()
		world.execute_answer = function() return true end
		world.forget()
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		F.expect_log(world, "debug Existing MLX owner found — phase=cleanup, running=false, "
			.. "server_target='nil', target_model='Model-A', server_port='3460', target_port='3460'.")
		helpers.assert_eq(#world.servers, 1)
	end)
end)

helpers.describe("MLX replacement of another identity (4)", function()
	F.it("tells the caller once when the predecessor refuses to stop", function(world)
		F.launch_ready(world, "Model-A")
		world.terminate_server = false
		local _, accepted = F.launch(world, "Model-B")
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-B", "terminate server", "Model-B cancelled termination_refused" })
	end)

	F.it("keeps the joined callers of a predecessor that refuses to stop", function(world)
		F.launch(world, "Model-A")
		world.obj.start_server("Model-A", world.caller("joined"))
		world.terminate_server = false
		F.launch(world, "Model-B")
		helpers.assert_eq(#world.obj._server_waiters, 1)
	end)
end)

helpers.describe("MLX replacement of another identity (3)", function()
	F.it("reports a successor that raises or refuses", function(world)
		for _, answer in ipairs({ "raise", "refuse" }) do
			local old = F.launch_ready(world, "Model-A")
			F.launch(world, "Model-B")
			world.forget()
			world.repo = function()
				if answer == "raise" then error("lookup") end
				return false
			end
			old.complete(15)
			F.expect_trace(world, { "listener proof", "reset", "repo Model-B", "Model-B cancelled "
				.. (answer == "raise" and "successor_launch_error" or "repository_unavailable") })
			F.expect_log(world, "error MLX server 'replace' settlement continuation was refused.")
			F.expect_log(world, "error Callback 'MLX server successor launch' raised", answer == "raise" and 1 or 0)
			world.repo = nil
		end
	end)

	F.it("leaves the predecessor alone when the request expires before queueing", function(world)
		F.launch_ready(world, "Model-A")
		local _, accepted = F.launch(world, "Model-B", fresh_until(world, "Existing MLX owner found"))
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-B", "Model-B cancelled stale" })
		F.expect_log(world, QUEUED, 0)
		world.forget()
		_, accepted = F.launch(world, "Model-B", fresh_until(world, "identity changed"))
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-B", "Model-B cancelled stale" })
	end)

	F.it("yields to a predecessor or an epoch replaced while queueing", function(world)
		for _, field in ipairs({ "_server_lifecycle_owner", "_server_transition_epoch" }) do
			F.launch_ready(world, "Model-A")
			local owner = world.obj._server_lifecycle_owner
			world.on_log = function(_, text)
				if text:find("identity changed", 1, true) then
					world.obj[field] = field == "_server_transition_epoch" and 99 or { settled = false }
				end
			end
			local _, accepted = F.launch(world, "Model-B")
			helpers.assert_eq(accepted, false)
			F.expect_trace(world, { "repo Model-B", "Model-B cancelled superseded" })
			world.on_log = nil
			world.obj._server_lifecycle_owner = owner
			world.terminate_server = function(task) task.complete(15) return true end
			world.obj.stop_server_if_needed()
			world.terminate_server = true
		end
	end)
end)

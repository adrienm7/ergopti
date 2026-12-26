--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_stop_native.lua

--- ==============================================================================
--- MODULE: MLX Server Stop Transactions
--- DESCRIPTION:
--- Stops native and mismatched owners. Asserts the single signal, the latest intent
--- that inherits it, the settlement of each waiter, and the quit that never waits.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

--- Builds stop callbacks that record under a name.
--- @param world table
--- @param name string
--- @param kind string|nil
--- @return function on_stopped
--- @return table opts
local function stopper(world, name, kind)
	return function() world.note(name .. " stopped") end, {
		kind = kind,
		on_cancel = function(reason) world.note(name .. " withdrawn " .. tostring(reason)) end,
	}
end





-- ====================================
-- ====================================
-- ======= 1/ Settlement Intent =======
-- ====================================
-- ====================================

helpers.describe("MLX stop continuations", function()
	F.it("reports a continuation that refuses or raises", function(world)
		for _, case in ipairs({ { "backend", function() return false end }, { nil, function() error("x") end } }) do
			world.forget()
			helpers.assert_eq(world.obj.stop_server_if_needed(case[2], { kind = case[1] }), false)
			F.expect_log(world, "error MLX server '" .. (case[1] or "stop")
				.. "' settlement continuation was refused.")
			F.expect_log(world, "error Callback 'MLX server transition settlement' raised",
				case[1] == nil and 1 or 0)
			helpers.assert_nil(world.obj._server_lifecycle_owner)
		end
		helpers.assert_eq(world.obj.stop_server_if_needed(function() end, "not a table"), true)
		helpers.assert_eq(world.obj.stop_server_if_needed(function() return false end, "not a table"), false)
	end)

	F.it("withdraws an intent whose epoch was overtaken during cleanup", function(world)
		world.reset_answer = function()
			world.obj._server_transition_epoch = world.obj._server_transition_epoch + 1
			return true
		end
		local on_stopped, opts = stopper(world, "stop")
		helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), false)
		F.expect_trace(world, { "listener proof", "reset", "stop withdrawn stale_epoch" })
		helpers.assert_nil(world.obj._server_lifecycle_owner)
	end)

	F.it("keeps an intent another transition published during cleanup", function(world)
		local other = {}
		world.reset_answer = function() world.obj._server_transition_intent = other return true end
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		helpers.assert_eq(world.obj._server_transition_intent, other)
		world.reset_answer = false
		world.execute_answer = function()
			world.obj._server_transition_intent = other
			return false
		end
		helpers.assert_eq(world.obj.stop_server_if_needed(), false)
		helpers.assert_eq(world.obj._server_transition_intent, other)
	end)

	F.it("keeps a newer lifecycle owner published during cleanup", function(world)
		local other = { settled = false }
		world.reset_answer = function() world.obj._server_lifecycle_owner = other return true end
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		helpers.assert_eq(world.obj._server_lifecycle_owner, other)
	end)

	F.it("contains a withdrawn waiter that raises", function(world)
		world.execute_answer = function() return false end
		helpers.assert_eq(world.obj.stop_server_if_needed(nil,
			{ on_cancel = function() error("waiter") end }), false)
		F.expect_log(world, "error Callback 'Superseded MLX server intent' raised")
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Native Servers =======
-- =================================
-- =================================

local ACCEPTED = "debug MLX server stop signal accepted; awaiting exact task completion."

helpers.describe("MLX stop of a native server", function()
	F.it("signals once, hands the wait to the latest intent, settles on completion", function(world)
		local task = F.launch_ready(world, "Model-A")
		local owner = world.obj._server_lifecycle_owner
		local first, first_opts = stopper(world, "first")
		local second, second_opts = stopper(world, "second", "backend")
		helpers.assert_eq(world.obj.stop_server_if_needed(first, first_opts), true)
		F.expect_trace(world, { "terminate server" })
		F.expect_list(world.logs, { ACCEPTED })
		helpers.assert_eq(owner.stop_requested, true)
		helpers.assert_eq(owner.intent.kind, "stop")
		helpers.assert_eq(world.obj._server_transition_intent, owner.intent)
		helpers.assert_eq(owner.intent.epoch, world.obj._server_transition_epoch)
		helpers.assert_eq(world.obj.stop_server_if_needed(second, second_opts), true)
		F.expect_trace(world, { "terminate server", "first withdrawn superseded" })
		helpers.assert_eq(owner.intent.kind, "backend")
		helpers.assert_eq(world.deps.active_tasks.mlx_server, task)
		world.forget()
		task.complete(15)
		F.expect_trace(world, { "listener proof", "reset", "second stopped" })
		F.expect_list(world.logs, {
			"info MLX server process exited with code 15.",
			"debug MLX listener absence proved on port 3460.",
		})
		helpers.assert_nil(world.deps.active_tasks.mlx_server)
		helpers.assert_nil(world.gc_root.mlx_server)
		helpers.assert_nil(world.obj._server_owner)
		helpers.assert_eq(world.obj._server_ready, false)
	end)

	F.it("returns to a retryable owner when the signal is refused", function(world)
		local task = F.launch_ready(world, "Model-A")
		local owner = world.obj._server_lifecycle_owner
		for _, case in ipairs({
			{ false, "false" }, { nil, "nil" }, { function() error("sig", 0) end, "sig" },
		}) do
			world.forget()
			world.terminate_server = case[1]
			local on_stopped, opts = stopper(world, "stop")
			helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), false)
			F.expect_trace(world, { "terminate server", "stop withdrawn termination_refused" })
			helpers.assert_true(world.logs[1]:find(
				"error MLX server stop signal was refused: " .. case[2], 1, true) == 1, world.logs[1])
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_eq(owner.stop_requested, false)
			helpers.assert_nil(owner.intent)
			helpers.assert_eq(world.deps.active_tasks.mlx_server, task)
			helpers.assert_eq(world.obj._server_ready, true)
		end
	end)

	F.it("reports the settlement of a completion delivered inside terminate", function(world)
		for _, clean in ipairs({ true, false }) do
			F.launch_ready(world, "Model-A")
			world.terminate_server = function(task) task.complete(15) return true end
			world.execute_answer = function() return clean end
			local on_stopped, opts = stopper(world, "stop")
			helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), clean)
			F.expect_trace(world, clean and { "terminate server", "listener proof", "reset", "stop stopped" }
				or { "terminate server", "listener proof", "stop withdrawn cleanup_refused" })
			F.expect_log(world, ACCEPTED, 0)
		end
	end)

	F.it("reports a continuation refused inside terminate", function(world)
		F.launch_ready(world, "Model-A")
		world.terminate_server = function(task) task.complete(15) return true end
		helpers.assert_eq(world.obj.stop_server_if_needed(function() return false end), false)
	end)
end)

helpers.describe("MLX stop of a native server (2)", function()
	F.it("withdraws the waiter when the cleanup itself raises inside terminate", function(world)
		F.launch_ready(world, "Model-A")
		world.terminate_server = function(task) task.complete(15) return true end
		world.spawn_hook = function() error("spawn") end
		local on_stopped, opts = stopper(world, "quit", "shutdown")
		helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), false)
		F.expect_trace(world, { "terminate server", "spawn", "quit withdrawn cleanup_refused" })
		F.expect_log(world, ACCEPTED, 0)
	end)

	F.it("withdraws the waiter once the exited server's port cannot be proved free", function(world)
		local task = F.launch_ready(world, "Model-A")
		local on_stopped, opts = stopper(world, "stop")
		world.obj.stop_server_if_needed(on_stopped, opts)
		world.execute_answer = function() return false end
		world.forget()
		task.complete(15)
		F.expect_trace(world, { "listener proof", "stop withdrawn cleanup_refused" })
	end)

	F.it("keeps a newer intent when an older stop is refused", function(world)
		F.launch_ready(world, "Model-A")
		local newer, newer_opts = stopper(world, "newer", "backend")
		world.terminate_server = function() world.obj.stop_server_if_needed(newer, newer_opts) return false end
		local older, older_opts = stopper(world, "older")
		helpers.assert_eq(world.obj.stop_server_if_needed(older, older_opts), false)
		F.expect_trace(world, { "terminate server", "older withdrawn superseded" })
		local intent = world.obj._server_lifecycle_owner.intent
		helpers.assert_eq(intent.kind, "backend")
		helpers.assert_eq(world.obj._server_transition_intent, intent)
	end)

	F.it("contains an acceptance hook that raises", function(world)
		F.launch_ready(world, "Model-A")
		world.obj._server_lifecycle_owner.on_stop_accepted = function() error("hook") end
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		F.expect_log(world, "error Callback 'MLX server accepted-stop terminal' raised")
	end)

	F.it("releases the callers of a server stopped before it was ready", function(world)
		F.launch(world, "Model-A")
		world.forget()
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		F.expect_trace(world, { "terminate server", "Model-A cancelled server_start_failed" })
	end)

	F.it("does not run a continuation its own withdrawal already ended", function(world)
		local task = F.launch_ready(world, "Model-A")
		world.obj.stop_server_if_needed(function() world.note("first stopped") end, {
			on_cancel = function(reason)
				world.note("first withdrawn " .. reason)
				task.complete(15)
			end,
		})
		world.forget()
		world.obj.stop_server_if_needed(function() world.note("second stopped") end)
		F.expect_trace(world, { "first withdrawn superseded", "listener proof", "reset" })
	end)

	F.it("withdraws a waiter once, even when its own withdrawal ends in a refusal", function(world)
		local task = F.launch_ready(world, "Model-A")
		world.execute_answer = function() return false end
		world.obj.stop_server_if_needed(nil, { on_cancel = function(reason)
			world.note("first withdrawn " .. reason)
			if task.running then task.complete(15) end
		end })
		world.forget()
		world.obj.stop_server_if_needed()
		F.expect_trace(world, { "first withdrawn superseded", "listener proof", "listener proof" })
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Incoherent Owners =======
-- ====================================
-- ====================================

helpers.describe("MLX stop of an incoherent owner", function()
	F.it("refuses when the published task is not the owner's", function(world)
		local task = F.launch_ready(world, "Model-A")
		world.deps.active_tasks.mlx_server = {}
		local epoch = world.obj._server_transition_epoch
		helpers.assert_eq(world.obj.stop_server_if_needed(), false)
		F.expect_trace(world, {})
		F.expect_list(world.logs, {
			"error MLX server stop refused: active task and lifecycle owner disagree." })
		helpers.assert_eq(world.obj._server_transition_epoch, epoch)
		world.deps.active_tasks.mlx_server = task
		world.obj._server_lifecycle_owner.phase = "cleanup"
		helpers.assert_eq(world.obj.stop_server_if_needed(), false)
		F.expect_trace(world, {})
	end)

	F.it("withdraws the waiter of an owner without a stoppable task", function(world)
		for _, owner in ipairs({ { phase = "native" }, { phase = "unknown", task = {} } }) do
			world.forget()
			world.obj._server_lifecycle_owner = owner
			local on_stopped, opts = stopper(world, "stop")
			helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), false)
			F.expect_trace(world, { "stop withdrawn owner_unavailable" })
			F.expect_list(world.logs, {
				"error MLX server stop refused: exact lifecycle owner is unavailable." })
			helpers.assert_nil(owner.stop_requested)
			helpers.assert_nil(owner.intent)
		end
	end)

	F.it("stops a native server that no task table lists", function(world)
		F.launch_ready(world, "Model-A")
		world.deps.active_tasks = nil
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		F.expect_trace(world, { "terminate server" })
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Quit With A Server =======
-- =====================================
-- =====================================

--- Publishes an adopted server on a port given as a float.
--- @param world table
local function adopt(world)
	world.probe_body = F.models("Org/Model-A")
	F.launch(world, "Model-A", { _mlx_port = "4567.0" })
	world.forget()
end

helpers.describe("MLX shutdown of an owned server", function()
	F.it("dispatches the listener kill without waiting for a proof", function(world)
		adopt(world)
		local on_stopped, opts = stopper(world, "quit", "shutdown")
		helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), true)
		F.expect_trace(world, { "spawn", "reset", "quit stopped" })
		helpers.assert_eq(world.spawns[1].executable, "/bin/sh")
		F.expect_list(world.spawns[1].args, {
			"-c",
			"/usr/sbin/lsof -nP -tiTCP:4567 -sTCP:LISTEN | /usr/bin/xargs /bin/kill -9 2>/dev/null",
		})
		helpers.assert_nil(world.spawns[1].on_done)
		F.expect_list(world.logs, { "debug MLX listener shutdown kill dispatched on port 4567." })
	end)

	F.it("keeps the owner when the kill cannot be dispatched", function(world)
		adopt(world)
		for _, case in ipairs({ { false, "false" }, { 1, "1" }, { function() error("sp", 0) end, "sp" } }) do
			world.forget()
			world.spawn_start = case[1]
			local on_stopped, opts = stopper(world, "quit", "shutdown")
			helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), false)
			F.expect_trace(world, { "spawn", "quit withdrawn cleanup_refused" })
			helpers.assert_true(world.logs[1]:find("error Cannot dispatch MLX listener shutdown kill on port 4567: "
				.. case[2], 1, true) == 1, world.logs[1])
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_not_nil(world.obj._server_lifecycle_owner)
		end
	end)
end)

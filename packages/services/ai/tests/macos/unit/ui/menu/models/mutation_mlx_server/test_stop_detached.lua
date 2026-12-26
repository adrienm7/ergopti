--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_stop_detached.lua

--- ==============================================================================
--- MODULE: MLX Server Stop Without A Process
--- DESCRIPTION:
--- Installs the mixin and stops listeners that have no native task: a quit with no
--- server, and a detached port that must be proved free. Asserts the verdict, the
--- retained owner and the reason each waiter receives.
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





-- =====================================
-- =====================================
-- ======= 1/ Mixin Installation =======
-- =====================================
-- =====================================

helpers.describe("MLX server mixin installation", function()
	for _, path in ipairs({ false, "", 12 }) do
		F.it("refuses an unusable active-model path: " .. tostring(path), function(world)
			local ok, err = pcall(world.install)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "MLX active-model path is unavailable")
			helpers.assert_nil(world.obj.start_server)
		end, function(world)
			world.model_file = path
			world.install_manually = true
		end)
	end

	F.it("owns its task root when the parent gives none", function(world)
		local task, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(world.deps.active_tasks.mlx_server, task)
	end, function(world) world.gc_root = nil end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Session Quit =======
-- ===============================
-- ===============================

local SKIPPED = "debug MLX shutdown: no server owned this session; listener proof skipped."

helpers.describe("MLX shutdown without a session server", function()
	F.it("settles at once and runs no listener command", function(world)
		local on_stopped, opts = stopper(world, "quit", "shutdown")
		helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), true)
		F.expect_trace(world, { "quit stopped" })
		F.expect_list(world.logs, { SKIPPED })
		helpers.assert_eq(world.obj.stop_server_if_needed(nil, opts), true)
		helpers.assert_eq(world.obj.stop_server_if_needed(function() return true end, opts), true)
		helpers.assert_eq(world.obj.stop_server_if_needed(function() return false end, opts), false)
		F.expect_no_error(world)
		helpers.assert_eq(world.obj.stop_server_if_needed(function() error("quit") end, opts), false)
		F.expect_log(world, "error Callback 'MLX server shutdown settlement' raised")
		helpers.assert_eq(#world.commands + #world.spawns, 0)
	end)

	F.it("treats an owner that already settled as no owner", function(world)
		world.obj._server_lifecycle_owner = { settled = true, phase = "cleanup" }
		world.deps.active_tasks = nil
		local on_stopped, opts = stopper(world, "quit", "shutdown")
		helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), true)
		F.expect_trace(world, { "quit stopped" })
	end)

	F.it("refuses to report a quit over a task nobody owns", function(world)
		world.deps.active_tasks.mlx_server = {}
		local on_stopped, opts = stopper(world, "quit", "shutdown")
		helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), false)
		F.expect_trace(world, {})
		F.expect_list(world.logs, {
			"error MLX server stop refused: exact lifecycle owner is unavailable." })
		helpers.assert_nil(world.obj._server_lifecycle_owner)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Detached Listeners =======
-- =====================================
-- =====================================

helpers.describe("MLX stop of a detached listener", function()
	F.it("proves the configured port free, resets the endpoints, then settles", function(world)
		world.port = "5678"
		world.obj._server_target = "Old"
		world.obj._server_ready = true
		local on_stopped, opts = stopper(world, "stop")
		helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), true)
		F.expect_trace(world, { "listener proof", "reset", "stop stopped" })
		F.expect_list(world.logs, { "debug MLX listener absence proved on port 5678." })
		helpers.assert_nil(world.obj._server_lifecycle_owner)
		helpers.assert_nil(world.obj._server_transition_intent)
		helpers.assert_nil(world.obj._server_identity)
		helpers.assert_nil(world.obj._server_target)
		helpers.assert_nil(world.obj._server_port)
		helpers.assert_eq(world.obj._server_ready, false)
	end)

	F.it("works without a shared task table and without callbacks", function(world)
		world.deps.active_tasks = nil
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		F.expect_trace(world, { "listener proof", "reset" })
		F.expect_no_error(world)
	end)

	F.it("keeps a retryable owner when the port cannot be proved free", function(world)
		world.obj._server_target = "Old"
		world.port = "5678"
		world.execute_answer = function() return false, "exit", 7 end
		local on_stopped, opts = stopper(world, "stop")
		helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), false)
		F.expect_trace(world, { "listener proof", "stop withdrawn cleanup_refused" })
		F.expect_list(world.logs, {
			"error Cannot prove MLX listener absence on port 5678: result=false, kind=exit, code=7." })
		local owner = world.obj._server_lifecycle_owner
		helpers.assert_eq(owner.phase, "cleanup")
		helpers.assert_nil(owner.task)
		helpers.assert_eq(owner.completion_seen, true)
		helpers.assert_eq(owner.settled, false)
		helpers.assert_eq(owner.stop_requested, false)
		helpers.assert_eq(owner.settlement_result, false)
		helpers.assert_eq(owner.epoch, 1)
		helpers.assert_nil(owner.intent)
		helpers.assert_eq(F.count(owner.requirement_requests), 0)
		helpers.assert_eq(type(owner.requirement_requests), "table")
		helpers.assert_eq(owner.identity.backend, "mlx")
		helpers.assert_eq(owner.identity.model, "Old")
		helpers.assert_eq(owner.identity.port, 5678)
		helpers.assert_eq(world.obj._server_identity, owner.identity)
		helpers.assert_eq(world.obj._server_port, 5678)
		helpers.assert_nil(world.obj._server_transition_intent)
		helpers.assert_eq(world.obj._server_transition_epoch, 2)

		world.forget()
		world.execute_answer = function() return true, "exit", 0 end
		helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), true)
		F.expect_trace(world, { "listener proof", "reset", "stop stopped" })
		helpers.assert_eq(owner.settled, true)
		helpers.assert_nil(owner.intent)
		helpers.assert_eq(owner.settlement_result, true)
	end)

	for _, answer in ipairs({ "raise", "nil", "one" }) do
		F.it("accepts only a literal true proof: " .. answer, function(world)
			world.execute_answer = function()
				if answer == "raise" then error("no shell", 0) end
				if answer == "one" then return 1, "exit", 0 end
				return nil, "signal", 9
			end
			helpers.assert_eq(world.obj.stop_server_if_needed(), false)
			F.expect_log(world, "error Cannot prove MLX listener absence on port 3460: " .. ({
				raise = "result=no shell, kind=nil, code=nil.",
				["nil"] = "result=nil, kind=signal, code=9.",
				one = "result=1, kind=exit, code=0.",
			})[answer])
		end)
	end
end)

helpers.describe("MLX stop of a detached listener (2)", function()
	F.it("keeps the identity a previous owner published", function(world)
		local identity = { backend = "mlx", model = "Kept", port = 4567 }
		world.obj._server_identity = identity
		world.execute_answer = function() return false end
		helpers.assert_eq(world.obj.stop_server_if_needed(), false)
		helpers.assert_eq(world.obj._server_lifecycle_owner.identity, identity)
		helpers.assert_true(world.commands[1]:find("TCP:4567 ", 1, true) ~= nil)
		helpers.assert_nil(world.obj._server_port)
	end)

	F.it("proves the port free again when the last owner already settled", function(world)
		world.obj._server_lifecycle_owner = { settled = true, phase = "cleanup" }
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		F.expect_trace(world, { "listener proof", "reset" })
	end)

	F.it("marks the owner as stopping while the port is being proved free", function(world)
		local seen
		world.execute_answer = function()
			seen = world.obj._server_lifecycle_owner.stop_requested
			return true
		end
		world.obj.stop_server_if_needed()
		helpers.assert_eq(seen, true)
	end)

	F.it("refuses a published owner without an identity", function(world)
		world.obj._server_lifecycle_owner = { phase = "adopted" }
		helpers.assert_eq(world.obj.stop_server_if_needed(), false)
		F.expect_list(world.logs, {
			"error Cannot clean MLX listener: owner port identity is unavailable." })
	end)

	F.it("refuses a published identity without a port", function(world)
		world.obj._server_identity = { backend = "mlx", model = "Kept" }
		helpers.assert_eq(world.obj.stop_server_if_needed(), false)
		F.expect_trace(world, {})
		F.expect_list(world.logs, {
			"error Cannot clean MLX listener: owner port identity is unavailable." })
	end)

	F.it("refuses to stop when the port lookup fails", function(world)
		for _, case in ipairs({
			{ function() error("no port", 0) end, "no port" }, { false, "false" }, { "abc", "abc" },
		}) do
			world.forget()
			world.port = case[1]
			helpers.assert_eq(world.obj.stop_server_if_needed(function() world.note("stopped") end), false)
			F.expect_trace(world, {})
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_true(world.logs[1]:find(
				"error Cannot create MLX cleanup owner: port lookup failed (" .. case[2], 1, true) == 1,
				world.logs[1])
			helpers.assert_nil(world.obj._server_lifecycle_owner)
			helpers.assert_nil(world.obj._server_identity)
		end
	end)
end)

helpers.describe("MLX stop of a detached listener (4)", function()
	F.it("keeps the owner when the endpoint reset is refused", function(world)
		for _, case in ipairs({
			{ false, "false" }, { nil, "nil" }, { 1, "1" },
			{ function() error("reset broke", 0) end, "reset broke" },
		}) do
			world.forget()
			world.reset_answer = case[1]
			local on_stopped, opts = stopper(world, "stop")
			helpers.assert_eq(world.obj.stop_server_if_needed(on_stopped, opts), false)
			F.expect_trace(world, { "listener proof", "reset", "stop withdrawn endpoint_reset_refused" })
			helpers.assert_true(world.logs[2]:find(
				"error Server settlement refused MLX endpoint reset: " .. case[2], 1, true) == 1,
				world.logs[2])
			local owner = world.obj._server_lifecycle_owner
			helpers.assert_eq(owner.phase, "cleanup")
			helpers.assert_eq(owner.settled, false)
			helpers.assert_eq(owner.stop_requested, false)
			helpers.assert_eq(owner.settlement_result, false)
			helpers.assert_not_nil(world.obj._server_identity)
		end
	end)

	F.it("refuses when the endpoint owner cannot reset", function(world)
		world.api.reset_endpoints = nil
		helpers.assert_eq(world.obj.stop_server_if_needed(), false)
		F.expect_log(world, "error Server settlement refused MLX endpoint reset: false.")
	end)
end)

helpers.describe("MLX stop of a detached listener (3)", function()
	F.it("leaves the endpoints of a newer identity alone", function(world)
		local newer = { backend = "mlx", model = "New", port = 9999 }
		world.obj._server_lifecycle_owner = {
			phase = "adopted", settled = false, identity = { backend = "mlx", model = "Old", port = 4567 },
		}
		world.obj._server_identity = newer
		world.obj._server_ready = true
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		F.expect_trace(world, { "listener proof" })
		helpers.assert_eq(world.obj._server_identity, newer)
		helpers.assert_eq(world.obj._server_ready, true)
		helpers.assert_nil(world.obj._server_lifecycle_owner)
	end)
end)

--- tests/unit/ai/engine/mlx/inference/test_mlx_inference_stream_watchdog.lua

--- ==============================================================================
--- MODULE: MLX request engine — idle deadline of a stream
--- DESCRIPTION:
--- Pins that every chunk grants one full new deadline, that an idle stream is
--- stopped and reported exactly once after its curl really exited, and that a
--- deadline the scheduler could not cancel or arm never leaves a stream unbounded.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

local IDLE = World.IDLE_DEADLINE





-- ==============================
-- ==============================
-- ======= 1/ Re-arming =========
-- ==============================
-- ==============================

helpers.describe("MLX stream deadline", function()
	helpers.it("starts with the stream and restarts on each chunk", function()
		World.inference(function(world)
			local stream = world.ctx.stream
			local task = world.stream()
			local first = world.timer(IDLE)
			helpers.assert_true(rawequal(stream.timeout, first.handle))
			helpers.assert_eq(task.chunk(":\n"), true)
			helpers.assert_eq({ #world.timers_of(IDLE), #world.cancels, stream.has_chunks }, { 2, 1, true })
			helpers.assert_true(rawequal(world.cancels[1], first.handle))
			helpers.assert_true(rawequal(stream.timeout, world.timer(IDLE).handle))
			helpers.assert_eq(task.terminations, 0)
		end)
	end)

	for _, outcome in ipairs({ "false", "throw" }) do
		helpers.it("keeps the one deadline whose cancellation answers " .. outcome, function()
			World.inference(function(world)
				local stream = world.ctx.stream
				local task = world.stream()
				local first = world.timer(IDLE)
				world.cancel_outcomes = { outcome }
				helpers.assert_eq(task.chunk(":\n"), true)
				helpers.assert_true(rawequal(stream.timeout, first.handle))
				helpers.assert_eq({ #world.timers_of(IDLE), task.terminations }, { 1, 0 })
				helpers.assert_eq(world.logged("error",
					"[short-name] #1 STREAM watchdog cancellation did not commit (result: "), 1)
				-- The late expiry belongs to a chunk that has been answered since
				world.fire(first)
				helpers.assert_eq({ #world.timers_of(IDLE), task.terminations, world.failures }, { 2, 0, 0 })
				helpers.assert_true(rawequal(stream.timeout, world.timer(IDLE).handle))
				world.fire(world.timer(IDLE))
				helpers.assert_eq(task.terminations, 1)
			end)
		end)
	end

	helpers.it("does not restart a late expiry once the curl is gone", function()
		World.inference(function(world)
			world.stream()
			world.cancel_outcomes = { "false" }
			world.tasks[1].chunk(":\n")
			world.ctx.stream.task = nil
			world.fire(world.timer(IDLE))
			helpers.assert_eq(#world.timers_of(IDLE), 1)
			helpers.assert_nil(world.ctx.stream.timeout)
		end)
	end)

	helpers.it("accepts a cancellation that answers nothing", function()
		World.inference(function(world)
			local task = world.stream()
			world.cancel_outcomes = { "nil", "nil" }
			task.chunk(World.event({ content = "hello" }) .. World.DONE)
			helpers.assert_true(rawequal(world.ctx.stream.timeout, world.timer(IDLE).handle))
			helpers.assert_eq(#world.timers_of(IDLE), 2)
			task.exit(0, "", "")
			helpers.assert_nil(world.ctx.stream.timeout)
			helpers.assert_eq({ #world.successes, world.logged("error", "") }, { 1, 0 })
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Expiry =========
-- ===========================
-- ===========================

helpers.describe("MLX stream idle expiry", function()
	helpers.it("stops the curl and reports once it exited", function()
		World.inference(function(world)
			local stream = world.ctx.stream
			local task = world.stream()
			world.fire(world.timer(IDLE))
			helpers.assert_true(world.logged_exactly("warn",
				"[short-name] #1 STREAM idle timeout (90s) — terminating hung task."))
			helpers.assert_eq({ task.terminations, world.failures, #world.timers_of(IDLE) }, { 1, 0, 1 })
			helpers.assert_true(rawequal(stream.task, task))
			helpers.assert_nil(stream.timeout)
			helpers.assert_not_nil(World.read_file(task.path), "a live curl still reads its payload")
			helpers.assert_eq(task.chunk(World.event({ content = "late" })), false)
			helpers.assert_eq({ #world.partials, #world.timers_of(IDLE) }, { 0, 1 })
			task.exit(15, "", "")
			helpers.assert_eq({ world.failures, #world.successes }, { 1, 0 })
			helpers.assert_nil(stream.task)
			helpers.assert_nil(World.read_file(task.path))
		end)
	end)

	helpers.it("reports a failure even when the stopped curl had completed", function()
		World.inference(function(world)
			local task = world.stream()
			task.chunk(World.event({ content = "hello" }) .. World.DONE)
			world.fire(world.timer(IDLE))
			task.exit(0, "", "")
			helpers.assert_eq({ world.failures, #world.successes }, { 1, 0 })
		end)
	end)

	helpers.it("reports at once when the curl exits within the stop", function()
		World.inference(function(world)
			local task = world.stream()
			world.terminate_outcomes = { "settle" }
			world.fire(world.timer(IDLE))
			helpers.assert_eq(world.failures, 1)
			helpers.assert_nil(world.ctx.stream.task)
			helpers.assert_nil(World.read_file(task.path))
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("retries a refused stop after another full deadline", function()
		World.inference(function(world)
			local task = world.stream()
			world.terminate_outcomes = { "false", "settle" }
			world.fire(world.timer(IDLE))
			helpers.assert_eq({ world.failures, #world.timers_of(IDLE), world.observations }, { 0, 2, 2 })
			helpers.assert_true(world.logged_exactly("error",
				"[short-name] #1 STREAM timeout termination did not commit (result: refused)."))
			world.fire(world.timer(IDLE))
			helpers.assert_eq({ task.terminations, world.failures, #world.timers_of(IDLE) }, { 2, 1, 2 })
			helpers.assert_eq(world.observations, 2, "one exit is observed once by each owner")
		end)
	end)
end)

helpers.describe("MLX stream expiry whose exit could not be observed", function()
	helpers.it("reports from the curl's own completion when its exit could not be observed", function()
		World.inference(function(world)
			local task = world.stream()
			world.observe_outcomes = { "false" }
			world.fire(world.timer(IDLE))
			helpers.assert_eq({ task.terminations, world.failures }, { 1, 0 })
			task.exit(15, "", "")
			helpers.assert_eq({ world.failures, #world.successes }, { 1, 0 })
		end)
	end)
end)

helpers.describe("MLX stream expiry around its exit", function()
	for _, outcome in ipairs({ "false", "throw" }) do
		helpers.it("observes the exit again after an observation answering " .. outcome, function()
			World.inference(function(world)
				world.stream()
				world.observe_outcomes = { outcome }
				world.terminate_outcomes = { "false", "settle" }
				world.fire(world.timer(IDLE))
				helpers.assert_eq(world.observations, 2)
				world.fire(world.timer(IDLE))
				helpers.assert_eq({ world.observations, world.failures }, { 3, 1 })
			end)
		end)
	end

	helpers.it("stays silent for a superseded stream", function()
		World.inference(function(world)
			local task = world.stream()
			world.ctx.stream.generation = world.ctx.stream.generation + 1
			world.fire(world.timer(IDLE))
			helpers.assert_eq({ task.terminations, world.failures, world.logged("warn", "idle") }, { 0, 0, 0 })
			helpers.assert_nil(world.ctx.stream.timeout)
		end)
	end)

	helpers.it("reports nothing when superseded between the stop and the exit", function()
		World.inference(function(world)
			local task = world.stream()
			world.fire(world.timer(IDLE))
			world.ctx.stream.generation = world.ctx.stream.generation + 1
			task.exit(15, "", "")
			helpers.assert_eq(world.failures, 0)
			helpers.assert_nil(world.ctx.stream.task)
		end)
	end)

	helpers.it("ignores an expiry that no longer holds the deadline", function()
		World.inference(function(world)
			local task = world.stream()
			local successor = {}
			world.ctx.stream.timeout = successor
			world.fire(world.timer(IDLE))
			helpers.assert_eq({ task.terminations, world.logged("warn", "idle") }, { 0, 0 })
			helpers.assert_true(rawequal(world.ctx.stream.timeout, successor))
		end)
	end)

	helpers.it("does nothing once the curl is gone", function()
		World.inference(function(world)
			local task = world.stream()
			world.ctx.stream.task = nil
			world.fire(world.timer(IDLE))
			helpers.assert_eq({ task.terminations, world.failures, world.logged("warn", "idle") }, { 0, 0, 0 })
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("logs an expiry that raises instead of losing it", function()
		World.inference(function(world)
			world.stream()
			world.ctx.stream.task = nil
			setmetatable(world.ctx.stream, { __index = function(_, key)
				if key == "task" then error("STATE_RAISED") end
			end })
			world.fire(world.timer(IDLE))
			helpers.assert_eq(world.logged("error", "[short-name] #1 STREAM watchdog callback raised: "), 1)
			helpers.assert_eq(world.logged("error", "STATE_RAISED"), 1)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Refused Deadline ========
-- ====================================
-- ====================================

helpers.describe("MLX stream without a committed deadline", function()
	-- The payload cleanup is armed first, so the second outcome is the deadline's
	for _, outcome in ipairs({ "refuse", "throw" }) do
		helpers.it("never starts unbounded when the scheduler answers " .. outcome, function()
			World.inference(function(world)
				world.after_outcomes = { "ok", outcome }
				world.terminate_outcomes = { "settle" }
				local task = world.stream()
				helpers.assert_eq({ task.terminations, world.failures }, { 1, 1 })
				helpers.assert_nil(world.ctx.stream.task)
				helpers.assert_nil(world.ctx.stream.timeout)
				helpers.assert_nil(World.read_file(task.path))
				helpers.assert_eq(world.logged("error",
					"[short-name] #1 STREAM watchdog arm did not commit (result: "), 1)
				helpers.assert_eq(world.logged("error", "retained after initial"), 0)
			end)
		end)

		helpers.it("stops a running stream when a chunk's deadline answers " .. outcome, function()
			World.inference(function(world)
				local task = world.stream()
				world.after_outcomes = { outcome }
				helpers.assert_eq(task.chunk(World.event({ content = "lost" })), false)
				helpers.assert_eq({ task.terminations, world.failures, #world.partials }, { 1, 0, 0 })
				helpers.assert_nil(world.ctx.stream.timeout, "the revoked deadline is not kept as if it were live")
				helpers.assert_eq(world.logged("error", "retained"), 0)
				task.exit(15, "", "")
				helpers.assert_eq(world.failures, 1)
			end)
		end)
	end
end)

helpers.describe("MLX stream whose refused deadline it cannot settle at once", function()
	helpers.it("removes the payload itself when the exit could not be observed", function()
		World.inference(function(world)
			world.after_outcomes = { "ok", "refuse" }
			world.observe_outcomes = { "false" }
			world.terminate_outcomes = { "settle" }
			local task = world.stream()
			helpers.assert_eq(world.failures, 1)
			helpers.assert_nil(World.read_file(task.path))
		end)
	end)

	helpers.it("waits for the exit of a curl it had just started", function()
		World.inference(function(world)
			world.after_outcomes = { "ok", "refuse" }
			local task = world.stream()
			helpers.assert_eq({ task.terminations, world.failures }, { 1, 0 })
			helpers.assert_eq(world.logged("error", "retained"), 0)
			helpers.assert_not_nil(World.read_file(task.path))
			task.exit(15, "", "")
			helpers.assert_eq(world.failures, 1)
			helpers.assert_nil(World.read_file(task.path))
		end)
	end)

	helpers.it("names a curl it can neither bound nor stop", function()
		World.inference(function(world)
			world.after_outcomes = { "ok", "refuse" }
			world.terminate_outcomes = { "false" }
			local first = world.stream()
			helpers.assert_true(rawequal(world.ctx.stream.task, first))
			helpers.assert_true(world.logged_exactly("error",
				"[short-name] #1 STREAM task retained after initial watchdog failure: refused"))
			helpers.assert_not_nil(World.read_file(first.path))
			helpers.assert_eq(world.failures, 0)

			world.ctx.stream.task = nil
			local second = world.stream()
			world.after_outcomes = { "refuse" }
			world.terminate_outcomes = { "false" }
			helpers.assert_eq(second.chunk(":\n"), false)
			helpers.assert_true(world.logged_exactly("error",
				"[short-name] #2 STREAM task retained after watchdog loss: refused"))
		end)
	end)

	helpers.it("reports a chunk's refused deadline when no curl is owned", function()
		World.inference(function(world)
			local task = world.stream()
			world.ctx.stream.task = nil
			world.after_outcomes = { "refuse" }
			helpers.assert_eq(task.chunk(":\n"), false)
			helpers.assert_eq({ task.terminations, world.failures }, { 0, 1 })
		end)
	end)
end)

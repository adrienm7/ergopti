--- tests/unit/ai/engine/mlx/deps/test_deps_checker_pause_work.lua

--- ==============================================================================
--- MODULE: MLX Dependency Checker Pause-Owned Work
--- DESCRIPTION:
--- Drives the real checker, pause owner and timers through ScriptControl's
--- pause and resume. States what a pause must stop before it counts as settled,
--- what a resume starts again, and what a waiter hears when it cannot.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.mlx_deps_world_fixture")

local waiter, finish_sync, assert_free = World.waiter, World.finish_sync, World.assert_free

-- constants.toml: tooltip.success_banner_autohide_ms and
-- llm.dependency_bootstrap_timeout_ms.
local HIDE_SEC = 1.5
local DEADLINE_SEC = 1800





-- ================================
-- ================================
-- ======= 1/ Initial Check =======
-- ================================
-- ================================

helpers.describe("The boot-time MLX check", function()
	helpers.it("is armed once, then reads the runtime when its timer fires", World.scoped(function(world, checker)
		helpers.assert_true(checker.schedule_initial_check())
		helpers.assert_true(checker.schedule_initial_check(), "an armed check already serves the second caller")
		helpers.assert_eq(#world.timers, 1)
		helpers.assert_eq(checker.get_state(), "pending")
		world.running(0)[1].fire()
		helpers.assert_eq(checker.get_state(), "missing")
		assert_free(world, checker)
	end))

	helpers.it("is refused while paused", World.scoped(function(world, checker)
		world.pause()
		helpers.assert_eq(checker.schedule_initial_check(), false)
		helpers.assert_eq(#world.timers, 0)
		helpers.assert_eq(world.logged("debug"), { "MLX initial bootstrap rejected by pause admission." })
	end))

	helpers.it("adds nothing to a running bootstrap", World.scoped(function(world, checker)
		World.start(world, checker)
		helpers.assert_true(checker.schedule_initial_check())
		helpers.assert_eq(#world.running(0), 0)
	end))

	helpers.it("is refused while a finished sync still owns its closing window", World.scoped(function(world, checker)
		finish_sync(world, World.start(world, checker))
		helpers.assert_eq(checker.schedule_initial_check(), false)
		helpers.assert_eq(#world.running(0), 0)
	end))

	helpers.it("releases its intent when the timer cannot start", World.scoped(function(world, checker)
		world.timer_start = false
		helpers.assert_eq(checker.schedule_initial_check(), false)
		helpers.assert_contains(world.logged("error")[1], "MLX initial bootstrap timer acquisition refused")
		world.timer_start = nil
		assert_free(world, checker)
	end))

	for read = 1, 2 do
		helpers.it("arms no timer when a pause follows admission " .. read, World.scoped(function(world, checker)
			world.pause_after(read)
			helpers.assert_eq(checker.schedule_initial_check(), false)
			helpers.assert_true(world.paused)
			helpers.assert_eq(#world.timers, 0)
		end))
	end

	helpers.it("checks nothing when the pause epoch moved before the timer fired", World.scoped(function(world, checker)
		helpers.assert_true(checker.schedule_initial_check())
		world.epoch = world.epoch + 1
		world.running(0)[1].fire()
		helpers.assert_eq(checker.get_state(), "pending")
	end))

	helpers.it("is stopped by a pause and armed again by the resume", World.scoped(function(world, checker)
		helpers.assert_true(checker.schedule_initial_check())
		helpers.assert_true(world.pause(), "a stopped timer settles the pause")
		helpers.assert_eq(#world.running(0), 0)
		helpers.assert_true(world.resume())
		helpers.assert_eq(#world.running(0), 1)
		world.running(0)[1].fire()
		helpers.assert_eq(checker.get_state(), "missing")
	end))
end)





-- ===================================
-- ===================================
-- ======= 2/ Settling A Pause =======
-- ===================================
-- ===================================

helpers.describe("A pause of the MLX bootstrap", function()
	helpers.it("registers under the checker's own name, for one ScriptControl", World.scoped(function(world, checker)
		helpers.assert_eq(world.owner_name, "mlx_dependency_bootstrap")
		helpers.assert_eq(checker.configure_pause_owner({}), false)
	end))

	helpers.it("ends the script once and settles with its exit only", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		helpers.assert_eq(world.pause(), false, "an accepted termination is not an exit yet")
		helpers.assert_eq(world.logged("error", "llm.dependency_bootstrap_pause_owner"),
			{ "MLX dependency bootstrap quiescence refused: false." })
		helpers.assert_eq(world.logged("debug"),
			{ "MLX dependency bootstrap termination accepted; awaiting exact completion." })
		helpers.assert_eq(world.owner.pause(), false)
		helpers.assert_eq(task.terminations, 1, "one accepted termination is enough")
		helpers.assert_true(checker.is_task_running())
		task.finish(143)
		helpers.assert_eq(checker.is_task_running(), false)
		helpers.assert_true(world.owner.pause())
		helpers.assert_eq(task.terminations, 1)
		helpers.assert_eq(checker.get_state(), "pending", "a paused script did not fail")
	end))

	helpers.it("asks again after a refused termination", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		world.task_terminate = false
		helpers.assert_eq(world.pause(), false)
		helpers.assert_eq(world.owner.pause(), false)
		helpers.assert_eq(task.terminations, 2)
	end))

	helpers.it("settles at once when the script exits while it is ended", World.scoped(function(world, checker)
		World.start(world, checker)
		world.on_terminate = function(task) task.finish(143) end
		helpers.assert_true(world.pause())
	end))

end)

helpers.describe("The cleanup a pause of the MLX bootstrap waits for", function()
	for _, slot in ipairs({
		{ name = "boot check", label = "MLX initial bootstrap", arm = function(_, checker) checker.schedule_initial_check() end },
		{ name = "closing window", label = "MLX bootstrap auto-hide", arm = function(world, checker) finish_sync(world, World.start(world, checker)) end },
		{ name = "deadline", label = "MLX dependency bootstrap deadline", exits = true,
			arm = function(world, checker) World.start(world, checker) end },
	}) do
		helpers.it("does not settle over a " .. slot.name .. " timer that will not stop", World.scoped(function(world, checker)
			slot.arm(world, checker)
			world.timer_stop = false
			world.clear()
			if slot.exits then world.on_terminate = function(task) task.finish(143) end end
			helpers.assert_eq(world.pause(), false)
			helpers.assert_contains(world.logged("error")[1],
				slot.label .. " timer cancellation refused; exact handle retained")
			world.timer_stop = nil
			helpers.assert_true(world.owner.pause(), "the same timer stops on the next try")
			helpers.assert_eq(#world.running(0) + #world.running(HIDE_SEC) + #world.running(DEADLINE_SEC), 0)
		end))
	end

	helpers.it("reads no failure into the exit of a script a resume ended", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		helpers.assert_eq(world.owner.resume(), false, "a running script must end before a resume can replay it")
		helpers.assert_eq(task.terminations, 1)
		task.finish(143)
		helpers.assert_eq(checker.get_state(), "pending")
	end))

	helpers.it("keeps the running script's place when a script that never started exits late", World.scoped(function(world, checker)
		world.timer_start = false
		helpers.assert_eq(checker.install_for_selection(), false)
		world.timer_start = nil
		World.start(world, checker)
		helpers.assert_eq(#world.tasks, 2)
		world.tasks[1].finish(143)
		helpers.assert_true(checker.is_task_running())
		helpers.assert_true(checker.check_and_install_deps(), "another caller still joins the running script")
		helpers.assert_eq(#world.tasks, 2)
	end))

	helpers.it("keeps no reference to a script that ended", World.scoped(function(world, checker)
		World.start(world, checker).finish(1)
		local ended = setmetatable({ world.task() }, { __mode = "v" })
		world.tasks, world.timers = {}, {}
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(ended[1], "a finished hs.task must be collectable")
	end))

end)

helpers.describe("The native MLX launch a pause cleans up", function()
	helpers.it("retries the cleanup of a native launch that was never started", World.scoped(function(world, checker)
		local rollbacks, cleaned = 0, false
		World.native_transport({ rollback = function() rollbacks = rollbacks + 1; return cleaned end }, false)
		helpers.assert_eq(checker.install_for_selection(), false)
		helpers.assert_eq(rollbacks, 1)
		helpers.assert_eq(world.pause(), false, "an unremoved receipt keeps the pause open")
		helpers.assert_eq(rollbacks, 2)
		cleaned = true
		helpers.assert_true(world.owner.pause())
		helpers.assert_true(world.owner.pause())
		helpers.assert_eq(rollbacks, 3, "a removed receipt is not removed again")
	end))

	helpers.it("retries the receipt of a native script that already exited", World.scoped(function(world, checker)
		local receipts, cleaned = {}, false
		World.native_transport({
			executable = "/fixture/worker", arguments = {},
			rollback = function() return false end,
			bind_input = function() return true end,
			mark_start_attempted = function() return true end,
			settle = function(code) receipts[#receipts + 1] = code; return cleaned end,
		}, true)
		local task = World.start(world, checker)
		task.finish(143)
		helpers.assert_eq(receipts, { 143 })
		helpers.assert_true(checker.is_task_running(), "an unsettled receipt keeps its owner")
		helpers.assert_eq(world.pause(), false)
		helpers.assert_eq(receipts, { 143, 143 })
		cleaned = true
		local terminations = task.terminations
		helpers.assert_true(world.owner.pause())
		helpers.assert_eq(receipts, { 143, 143, 143 })
		helpers.assert_eq(task.terminations, terminations, "a script that exited is not ended again")
		helpers.assert_eq(checker.is_task_running(), false)
	end))
end)





-- ====================================
-- ====================================
-- ======= 3/ Resumed Bootstrap =======
-- ====================================
-- ====================================

helpers.describe("A resumed MLX bootstrap", function()
	for _, repair in ipairs({ false, true }) do
		helpers.it("runs the same script again" .. (repair and ", still in repair mode" or ", never as a repair"),
			World.scoped(function(world, checker)
				local on_complete, verdicts = waiter()
				local first = World.start(world, checker, on_complete, { repair = repair })
				local command = first.command()
				helpers.assert_eq(command:find("ERGOPTI_MLX_REPAIR=1", 1, true) ~= nil, repair)
				world.pause()
				first.finish(143)
				helpers.assert_true(world.resume())
				helpers.assert_eq(#world.tasks, 2)
				helpers.assert_eq(world.task().command(), command)
				helpers.assert_eq(verdicts, {})
				world.task().finish(0)
				helpers.assert_eq(verdicts, { true })
			end))
	end

	helpers.it("fails its waiters when the resume is lost to another epoch", World.scoped(function(world, checker)
		local on_complete, verdicts = waiter()
		local task = World.start(world, checker, on_complete)
		world.pause()
		task.finish(143)
		world.epoch, world.paused = world.epoch + 1, false
		helpers.assert_true(world.owner.resume())
		world.epoch = world.epoch + 1
		world.running(0)[1].fire()
		helpers.assert_eq(verdicts, { false })
		helpers.assert_eq(checker.get_state(), "failed")
		helpers.assert_eq(checker.get_failure_message(), "mlx.deps_failed")
		assert_free(world, checker)
	end))

	helpers.it("never answers a waiter of a script that timed out with a later success", World.scoped(function(world, checker)
		local on_complete, verdicts = waiter()
		World.start(world, checker, function() world.pause() end)
		checker.check_and_install_deps(on_complete)
		world.running(DEADLINE_SEC)[1].fire()
		helpers.assert_true(world.paused, "the first waiter cut the delivery")
		world.task().finish(143)
		world.resume()
		World.start(world, checker).finish(0)
		helpers.assert_eq(checker.get_state(), "ready")
		for _, verdict in ipairs(verdicts) do helpers.assert_eq(verdict, false) end
	end))

	helpers.it("keeps a ready runtime ready when only its window's closing is lost", World.scoped(function(world, checker)
		finish_sync(world, World.start(world, checker))
		world.pause()
		world.epoch, world.paused = world.epoch + 1, false
		helpers.assert_true(world.owner.resume())
		world.epoch = world.epoch + 1
		world.running(0)[1].fire()
		helpers.assert_eq(checker.get_state(), "ready")
		helpers.assert_nil(checker.get_failure_message())
		assert_free(world, checker)
	end))
end)

--- tests/unit/ai/engine/mlx/deps/test_deps_task_deadline.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Deadline Tests
--- DESCRIPTION:
--- The deadline of the installer's native task: what it publishes, when it must
--- stay quiet, and what stays owned when the native layer refuses to arm it, to
--- stop it or to stop the process.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.mlx_launch_fixture")
local scenario = Fixture.scenario

local REMOVED = "wrapper.remove:" .. Fixture.WRAPPER
local MARKER = Fixture.MARKER
local DEADLINE_SEC = require("core.timing.engine.timings").sec("llm", "dependency_bootstrap_timeout_ms")
local settle_timers = Fixture.settle_timers

-- The owner that could not be stopped is named each time it is asked, so a
-- stuck timer or process is found in the log under the step that left it.
local DEADLINE_KEPT = "MLX dependency bootstrap deadline timer cancellation refused; exact handle retained: false."

--- Counts one exact ERROR line.
local function errors(world, text)
	local total = 0
	for _, line in ipairs(world.logged("error")) do if line == text then total = total + 1 end end
	return total
end





-- ====================================
-- ====================================
-- ======= 1/ Deadline ================
-- ====================================
-- ====================================

helpers.describe("MLX task deadline", function()
	helpers.it("names the timeout, answers and stops the process", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.tasks[1].emit(MARKER, "stuck on wheel\n")
		world.clear()
		helpers.assert_eq(world.timers[1].delay, DEADLINE_SEC)
		world.timers[1]:fire()
		helpers.assert_eq(world.journal, { "set_error:mlx.cause_exit(124) mlx.repair_detail(stuck on wheel)",
			"callback:false", "task.terminate" })
		helpers.assert_true(world.checker.has_failed())
		helpers.assert_eq(world.checker.get_failure_cause().exit_code, 124)
		helpers.assert_eq(world.logged("error"), { string.format(
			"MLX dependency bootstrap timed out after %.1f seconds; terminating the exact child. Last output: stuck on wheel",
			DEADLINE_SEC) })
		helpers.assert_true(world.checker.is_task_running(), "the next install waits for the real exit")
		helpers.assert_true(world.traced("debug",
			"MLX dependency bootstrap timeout termination accepted; awaiting exact completion."))

		world.clear()
		helpers.assert_eq(world.tasks[1].finish(0, MARKER), false)
		helpers.assert_eq(world.journal, { REMOVED }, "a late success does not undo the timeout")
		helpers.assert_true(world.checker.has_failed())
		helpers.assert_eq(world.checker.is_task_running(), false)
		helpers.assert_true(world.select(), "the timed-out install holds no lock")
	end))

	helpers.it("shows its error only in a window it owns", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.clear()
		world.timers[1]:fire()
		helpers.assert_eq(world.journal, { "callback:false", "task.terminate" })
	end))

	helpers.it("does nothing once admission is closed", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.clear()
		world.transition = true
		world.timers[1]:fire()
		helpers.assert_eq(world.journal, {})
		helpers.assert_eq(world.checker.get_state(), "pending")
	end))

	helpers.it("does nothing for a task whose start has not returned", scenario(nil, function(world)
		world.on["task.start"] = function() world.timers[1]:fire() end
		helpers.assert_true(world.select())
		helpers.assert_eq(world.results, {})
		helpers.assert_eq(world.tasks[1].terminations, 0)
		helpers.assert_true(world.checker.is_pending())
	end))

	helpers.it("does not call an ended task late while its output is still shown", scenario(nil, function(world)
		world.on["task.start"] = function()
			world.tasks[1].emit(MARKER)
			world.tasks[1].finish(0, MARKER)
		end
		world.on.show = function() world.timers[1]:fire() end
		helpers.assert_true(world.select())
		helpers.assert_eq(world.count("set_error"), 0)
		helpers.assert_eq(world.results, { true })
		helpers.assert_true(world.checker.is_ready())
	end))

	helpers.it("drops the callers left when one of them pauses", scenario(nil, function(world)
		local late = {}
		helpers.assert_true(world.select())
		helpers.assert_true(world.checker.install_for_selection(function(ok) late[#late + 1] = ok end))
		world.on.callback = function() world.on.callback = nil; world.transition = true end
		world.timers[1]:fire()
		helpers.assert_eq(world.results, { false })
		helpers.assert_eq(world.tasks[1].terminations, 1, "the process is stopped whatever the callers do")
		world.tasks[1].finish(143)
		world.transition = false
		helpers.assert_true(world.select())
		world.tasks[2].finish(0)
		helpers.assert_eq(late, {}, "a dropped caller never receives another install's result")
	end))
end)

helpers.describe("MLX task deadline that is not armed or not stopped", function()
	helpers.it("starts no process it could not time", scenario(nil, function(world)
		world.refuse_timer = true
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.journal, { "wrapper.create:MLX dependency", REMOVED, "callback:false" })
		helpers.assert_eq(world.checker.get_failure_message(), "mlx.deps_failed")
		helpers.assert_eq(world.checker.is_task_running(), false)
		world.refuse_timer = false
		helpers.assert_true(world.select())
		helpers.assert_eq(#world.tasks, 2)
	end))

	for _, cleaned in ipairs({ true, false }) do
		helpers.it("rolls back the native receipt it could not time, cleaned=" .. tostring(cleaned),
			scenario({ pythons = {} }, function(world)
				world.refuse_timer, world.native.rollback = true, cleaned
				helpers.assert_eq(world.select(), false)
				helpers.assert_eq(world.count("native.rollback"), 1)
				helpers.assert_eq(world.count("task.start"), 0)
				helpers.assert_eq(world.pause(), cleaned)
			end))
	end

	helpers.it("holds the outcome until the deadline's timer really stopped", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.clear()
		world.refuse_timer_stop = true
		helpers.assert_eq(world.tasks[1].finish(0), false)
		helpers.assert_eq(world.journal, {})
		helpers.assert_true(world.checker.is_task_running())
		settle_timers(world)
		helpers.assert_eq(world.journal, { REMOVED, "callback:true" })
		helpers.assert_true(world.checker.is_ready())
		helpers.assert_eq(world.checker.is_task_running(), false)
	end))

	helpers.it("keeps the exact exit code and output while it waits", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.refuse_timer_stop = true
		world.tasks[1].finish(9, "", "wheel refused\n")
		settle_timers(world)
		local cause = world.checker.get_failure_cause()
		helpers.assert_eq(cause.exit_code, 9)
		helpers.assert_eq(cause.line, "wheel refused")
	end))
end)





-- ====================================
-- ====================================
-- ======= 2/ Refused Cleanup =========
-- ====================================
-- ====================================

helpers.describe("MLX launch whose cleanup is refused too", function()
	helpers.it("names the deadline and the task of a refused start", scenario(nil, function(world)
		world.start_result, world.refuse_timer_stop, world.refuse_terminate = "refused", true, true
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(errors(world, DEADLINE_KEPT), 1)
		helpers.assert_eq(errors(world, "MLX dependency bootstrap start rollback task termination was refused."), 1)
		helpers.assert_eq(world.results, { false }, "the caller does not wait for the cleanup")
	end))

	helpers.it("names the deadline of a start its receipt refused", scenario({ pythons = {} }, function(world)
		world.native.mark, world.refuse_timer_stop = false, true
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(errors(world, DEADLINE_KEPT), 1)
		helpers.assert_eq(world.results, { false })
	end))

	helpers.it("asks again for the task a pause could not stop during the start", scenario(nil, function(world)
		world.refuse_timer_stop, world.refuse_terminate = true, true
		world.on["task.start"] = function() world.pause() end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(errors(world, DEADLINE_KEPT), 2, "the pause, then the rollback")
		helpers.assert_eq(errors(world, "MLX dependency bootstrap commit rollback task termination was refused."), 1)
		helpers.assert_eq(world.tasks[1].terminations, 2)
		helpers.assert_true(world.checker.is_task_running())
	end))

	helpers.it("names the deadline of a launch its first output stopped", scenario(nil, function(world)
		world.refuse_timer_stop = true
		world.on["task.start"] = function() world.tasks[1].emit(MARKER) end
		world.on.show = function() world.transition = true end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(errors(world, DEADLINE_KEPT), 1)
	end))

	helpers.it("names the deadline an exit could not disarm", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.refuse_timer_stop = true
		world.tasks[1].finish(0)
		helpers.assert_eq(errors(world, DEADLINE_KEPT), 1)
	end))

	helpers.it("waits once for an exit raised by the output the start held back", scenario(nil, function(world)
		world.refuse_timer_stop = true
		world.on["task.start"] = function() world.tasks[1].emit(MARKER) end
		world.on.show = function() world.tasks[1].finish(0) end
		helpers.assert_true(world.select())
		helpers.assert_eq(errors(world, DEADLINE_KEPT), 1, "one exit asks its deadline to stop once")
		helpers.assert_eq(world.results, {})
		settle_timers(world)
		helpers.assert_eq(world.results, { true })
		helpers.assert_eq(world.count("wrapper.remove"), 1)
	end))

	helpers.it("names the deadline that could not be armed", scenario(nil, function(world)
		world.refuse_timer = true
		helpers.assert_eq(world.select(), false)
		local errors_seen = world.logged("error")
		helpers.assert_eq(errors_seen[#errors_seen]:match("^.- refused"),
			"MLX dependency bootstrap deadline timer acquisition refused")
	end))
end)

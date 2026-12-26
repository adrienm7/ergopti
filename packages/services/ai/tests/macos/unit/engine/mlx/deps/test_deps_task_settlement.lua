--- tests/unit/ai/engine/mlx/deps/test_deps_task_settlement.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Task Settlement Tests
--- DESCRIPTION:
--- The start and the exit of the installer's native task. A native start may
--- deliver output or the exit before it returns, or be refused after it mutated
--- the task: each task is still settled once, and its wrapper removed once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.mlx_launch_fixture")
local scenario = Fixture.scenario

local REMOVED = "wrapper.remove:" .. Fixture.WRAPPER
local MARKER = Fixture.MARKER
local AUTO_HIDE_SEC = require("core.timing.engine.timings").sec("tooltip", "success_banner_autohide_ms")





-- ====================================
-- ====================================
-- ======= 1/ Reentrant Start =========
-- ====================================
-- ====================================

helpers.describe("MLX task that answers before its start returns", function()
	helpers.it("handles output and exit in order once the start committed", scenario(nil, function(world)
		world.on["task.start"] = function()
			local task = world.tasks[1]
			helpers.assert_eq(task.emit(MARKER), true)
			helpers.assert_eq(task.emit("downloading\n"), true)
			helpers.assert_eq(task.finish(0, MARKER), true)
			helpers.assert_eq(task.emit("too late\n"), false, "nothing follows the exit")
			helpers.assert_eq(task.finish(1), false, "a task ends once")
			helpers.assert_eq(world.journal[#world.journal], "task.start", "nothing is shown before the start committed")
		end
		helpers.assert_true(world.select())
		helpers.assert_eq(world.journal, {
			"wrapper.create:MLX dependency", "task.start", "show:mlx.deps_preparing",
			"set_detail:downloading", "append_log:downloading",
			REMOVED, "set_step:mlx.deps_step_ready", "set_progress:100", "callback:true",
		})
		helpers.assert_true(world.checker.is_ready())
		helpers.assert_eq(world.checker.is_task_running(), false)
		helpers.assert_eq(world.timers[1].live, false, "the deadline is disarmed")
	end))

	helpers.it("streams live once the start returned", scenario(nil, function(world)
		helpers.assert_true(world.select())
		helpers.assert_eq(world.tasks[1].emit(MARKER), true)
		helpers.assert_eq(world.count("show"), 1)
	end))

	helpers.it("refuses a task that ended while it was being created", scenario(nil, function(world)
		world.on["task.new"] = function(task) helpers.assert_eq(task.finish(0), true) end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.journal, { "wrapper.create:MLX dependency", REMOVED, "callback:false" })
		helpers.assert_eq(world.checker.get_failure_message(), "mlx.deps_task_start_failed")
		helpers.assert_eq(world.checker.is_task_running(), false)
		helpers.assert_eq(#world.timers, 0, "no deadline is armed for an ended task")
	end))

	helpers.it("stops the process when its first output pauses the launch", scenario(nil, function(world)
		world.on["task.start"] = function()
			world.tasks[1].emit(MARKER)
			world.tasks[1].emit("next line\n")
		end
		world.on.show = function() world.epoch = world.epoch + 1; world.transition = true end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.journal, { "wrapper.create:MLX dependency", "task.start",
			"show:mlx.deps_preparing", "task.terminate" })
		helpers.assert_true(world.traced("debug",
			"MLX dependency bootstrap stream rollback termination accepted; awaiting exact completion."))
		helpers.assert_eq(world.timers[1].live, false)
		helpers.assert_eq(world.results, {})
		world.tasks[1].finish(143)
		helpers.assert_eq(world.checker.is_task_running(), false)
		helpers.assert_eq(world.results, {}, "a stopped process publishes no outcome")
	end))
end)





-- ====================================
-- ====================================
-- ======= 2/ Refused Start ===========
-- ====================================
-- ====================================

helpers.describe("MLX task whose start is refused", function()
	helpers.it("stops the task, answers the caller and waits for the real exit", scenario(nil, function(world)
		world.start_result = "refused"
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.journal,
			{ "wrapper.create:MLX dependency", "task.start", "task.terminate", "callback:false" })
		helpers.assert_eq(world.checker.get_failure_message(), "mlx.deps_task_start_failed")
		helpers.assert_true(world.checker.has_failed())
		helpers.assert_eq(world.timers[1].live, false)
		helpers.assert_true(world.checker.is_task_running(), "an accepted signal is not an exit")
		helpers.assert_true(world.traced("debug",
			"MLX dependency bootstrap start rollback termination accepted; awaiting exact completion."))
		helpers.assert_eq(world.logged("error"), { "MLX dependency bootstrap task start was refused." })
		world.clear()
		helpers.assert_eq(world.tasks[1].finish(143), false)
		helpers.assert_eq(world.journal, { REMOVED }, "its exit only settles what it owned")
		helpers.assert_eq(world.checker.is_task_running(), false)
		world.start_result = nil
		helpers.assert_true(world.select(), "the refused start holds no lock")
	end))

	helpers.it("does not signal a task that already ended", scenario(nil, function(world)
		world.start_result = "refused"
		world.on["task.start"] = function() world.tasks[1].finish(0, MARKER) end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.journal,
			{ "wrapper.create:MLX dependency", "task.start", REMOVED, "callback:false" })
		helpers.assert_true(world.checker.has_failed(), "a refused start never reports success")
		helpers.assert_eq(world.checker.is_task_running(), false)
	end))

	helpers.it("publishes no failure when the start was refused by a pause", scenario(nil, function(world)
		world.start_result = "refused"
		world.on["task.start"] = function() world.pause() end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.checker.get_state(), "pending")
		helpers.assert_eq(world.tasks[1].terminations, 1, "one signal, whoever asks for it")
		world.tasks[1].finish(143)
		helpers.assert_true(world.owner.pause())
		world.publish_pause()
		world.start_result = nil
		world.on["task.start"] = nil
		world.paused = false
		helpers.assert_true(world.select(), "an intent that never started is not kept")
		world.results = {}
		world.tasks[2].finish(0)
		helpers.assert_eq(world.results, { true }, "the abandoned caller is not answered by a later install")
	end))

	helpers.it("stops answering callers once one of them pauses", scenario(nil, function(world)
		world.start_result = "refused"
		local late = {}
		world.on["task.start"] = function()
			helpers.assert_true(world.checker.install_for_selection(function(ok) late[#late + 1] = ok end))
		end
		world.on.callback = function() world.pause() end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.results, { false })
		helpers.assert_eq(late, {})
		world.tasks[1].finish(143)
		world.transition = false
		world.start_result, world.on["task.start"], world.on.callback = nil, nil, nil
		helpers.assert_true(world.select())
		world.tasks[2].finish(0)
		helpers.assert_eq(late, {}, "a dropped caller never receives another install's result")
	end))
end)





-- ====================================
-- ====================================
-- ======= 3/ Pause During The Start ==
-- ====================================
-- ====================================

helpers.describe("MLX task paused during its start", function()
	helpers.it("stops the started process and keeps no intent to replay", scenario(nil, function(world)
		world.on["task.start"] = function() world.pause() end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.tasks[1].terminations, 1)
		helpers.assert_eq(world.timers[1].live, false)
		helpers.assert_true(world.checker.is_task_running(), "its exit has not arrived yet")
		world.tasks[1].finish(143)
		helpers.assert_eq(world.checker.is_task_running(), false)
		helpers.assert_true(world.owner.pause())
		world.transition, world.on["task.start"] = false, nil
		helpers.assert_true(world.select())
		helpers.assert_eq(#world.tasks, 2)
		world.results = {}
		world.tasks[2].finish(0)
		helpers.assert_eq(world.results, { true })
	end))

	helpers.it("settles a process that ended while its start was paused", scenario(nil, function(world)
		world.on["task.start"] = function()
			world.tasks[1].finish(0, MARKER)
			world.pause()
		end
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.count("wrapper.remove"), 1)
		helpers.assert_eq(world.checker.is_task_running(), false)
		helpers.assert_eq(world.checker.get_state(), "pending")
		helpers.assert_eq(world.results, {})
	end))

	helpers.it("replays a committed install after the resume, repair included", scenario(nil, function(world)
		world.files[Fixture.VENV] = "directory"
		helpers.assert_true(world.select({ repair = true }))
		helpers.assert_eq(world.pause(), false)
		world.tasks[1].finish(143)
		helpers.assert_true(world.owner.pause())
		world.publish_pause()
		helpers.assert_true(world.resume())
		helpers.assert_eq(#world.tasks, 2)
		helpers.assert_true(world.tasks[2].args[2]:find("ERGOPTI_MLX_REPAIR=1", 1, true) ~= nil,
			"the replay must not reuse the runtime the user asked to rebuild")
		world.tasks[2].finish(0)
		helpers.assert_eq(world.results, { true }, "the original caller gets the replay's result")
	end))

	for _, start_result in ipairs({ "accepted", "refused" }) do
		helpers.it("still answers the caller of a replay paused during its start, " .. start_result,
			scenario(nil, function(world)
				helpers.assert_true(world.select())
				world.pause()
				world.tasks[1].finish(143)
				world.publish_pause()
				world.start_result = start_result
				world.on["task.start"] = function() world.pause() end
				world.resume()
				helpers.assert_eq(#world.tasks, 2)
				helpers.assert_eq(world.tasks[2].terminations, 1)
				helpers.assert_eq(world.results, {}, "a paused replay has no verdict yet")
				helpers.assert_eq(world.checker.has_failed(), false)
				world.tasks[2].finish(143)
				world.start_result, world.on["task.start"] = nil, nil
				world.publish_pause()
				helpers.assert_true(world.resume())
				helpers.assert_eq(#world.tasks, 3)
				world.tasks[3].finish(0)
				helpers.assert_eq(world.results, { true }, "a committed install never drops the caller it kept waiting")
			end))
	end

	helpers.it("replays a plain install without the repair", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.pause()
		world.tasks[1].finish(143)
		world.publish_pause()
		helpers.assert_true(world.resume())
		helpers.assert_eq(#world.tasks, 2)
		helpers.assert_nil(world.tasks[2].args[2]:find("ERGOPTI_MLX_REPAIR", 1, true))
	end))
end)





-- ====================================
-- ====================================
-- ======= 4/ Native Receipt ==========
-- ====================================
-- ====================================

helpers.describe("MLX native transport exit", function()
	helpers.it("publishes an exit once its receipt is settled", scenario({ pythons = {} }, function(world)
		helpers.assert_true(world.select())
		world.clear()
		world.tasks[1].finish(0)
		helpers.assert_eq(world.native_handles[1].settled_with, { 0 })
		helpers.assert_eq(world.results, { true })
		helpers.assert_true(world.checker.is_ready())
	end))

	helpers.it("keeps the task owned while its receipt is unsettled", scenario({ pythons = {} }, function(world)
		helpers.assert_true(world.select())
		world.tasks[1].emit(MARKER)
		world.clear()
		world.native.settle = false
		helpers.assert_eq(world.tasks[1].finish(5), false)
		helpers.assert_eq(world.journal, { "set_error:mlx.deps_failed" })
		helpers.assert_true(world.checker.has_failed())
		helpers.assert_eq(world.checker.get_failure_message(), "mlx.deps_failed")
		helpers.assert_true(world.checker.is_task_running())
		local errors = world.logged("error")
		helpers.assert_eq(errors[#errors],
			"Native bootstrap completion retained: physical receipt or cleanup is unsettled.")

		helpers.assert_eq(world.pause(), false)
		world.native.settle = true
		helpers.assert_true(world.owner.pause())
		helpers.assert_eq(world.native_handles[1].settled_with, { 5, 5, 5 }, "each retry reads the same exit code")
		helpers.assert_eq(world.checker.is_task_running(), false)
	end))

	helpers.it("shows an unsettled receipt only in a window it owns", scenario({ pythons = {} }, function(world)
		helpers.assert_true(world.select())
		world.clear()
		world.native.settle = false
		world.tasks[1].finish(5)
		helpers.assert_eq(world.journal, {})
		helpers.assert_true(world.checker.has_failed())
	end))

	helpers.it("publishes nothing for an unsettled receipt after a pause", scenario({ pythons = {} }, function(world)
		helpers.assert_true(world.select())
		world.tasks[1].emit(MARKER)
		world.native.settle = false
		world.pause()
		world.clear()
		world.tasks[1].finish(143)
		helpers.assert_eq(world.journal, {})
		helpers.assert_eq(world.checker.get_state(), "pending")
	end))

	helpers.it("arms the closing delay on this transport too", scenario({ pythons = {} }, function(world)
		helpers.assert_true(world.select())
		world.tasks[1].emit(MARKER)
		world.tasks[1].finish(0, MARKER)
		helpers.assert_eq(world.timers[#world.timers].delay, AUTO_HIDE_SEC)
	end))
end)

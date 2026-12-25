--- tests/unit/ai/engine/mlx/deps/test_deps_bootstrap_outcome.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Outcome Tests
--- DESCRIPTION:
--- What the end of the installer process publishes: the state, the cause, the
--- shared progress window and the waiting callers. The window belongs to
--- whichever operation showed it last.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.mlx_launch_fixture")
local scenario = Fixture.scenario

local REMOVED = "wrapper.remove:" .. Fixture.WRAPPER
local MARKER = Fixture.MARKER
local start_real_sync = Fixture.start_real_sync
local retry_after_failure = Fixture.retry_after_failure
local AUTO_HIDE_SEC = require("core.timing.engine.timings").sec("tooltip", "success_banner_autohide_ms")





-- ====================================
-- ====================================
-- ======= 1/ Success =================
-- ====================================
-- ====================================

helpers.describe("MLX bootstrap success after a real synchronisation", function()
	helpers.it("announces the engine, then closes its window after a delay", scenario(nil, function(world)
		local task = start_real_sync(world)
		helpers.assert_eq(task.finish(0, MARKER), true)
		helpers.assert_eq(world.journal,
			{ REMOVED, "set_step:mlx.deps_step_ready", "set_progress:100", "callback:true" })
		helpers.assert_true(world.checker.is_ready())
		helpers.assert_eq(world.checker.is_task_running(), false)
		helpers.assert_nil(world.checker.get_failure_message())
		helpers.assert_eq(world.logged("success"), { "MLX virtualenv synchronised — engine ready." })

		local hide = world.timers[#world.timers]
		helpers.assert_eq(hide.delay, AUTO_HIDE_SEC)
		hide:fire()
		helpers.assert_eq(world.journal[#world.journal], "hide")
		helpers.assert_eq(world.results, { true }, "closing the window is not a second answer")
	end))

	helpers.it("closes its window at once when the delay cannot be armed", scenario(nil, function(world)
		local task = start_real_sync(world)
		world.refuse_timer = true
		task.finish(0, MARKER)
		helpers.assert_eq(world.journal,
			{ REMOVED, "set_step:mlx.deps_step_ready", "set_progress:100", "hide", "callback:true" })
		-- A released claim: the next launch must not write into this window.
		world.refuse_timer = false
		world.clear()
		helpers.assert_true(world.select(), "the finished install holds no lock")
		helpers.assert_eq(world.count("append_log"), 0)
	end))

	helpers.it("leaves a window taken over while the delay was refused", scenario(nil, function(world)
		local task = start_real_sync(world)
		world.on["timer.start"] = function()
			world.refuse_timer = true
			world.window.session = world.window.session + 1
		end
		task.finish(0, MARKER)
		helpers.assert_eq(world.count("hide"), 0)
		helpers.assert_true(world.traced("debug",
			"Immediate hide skipped: the progress window now belongs to another operation."))
		helpers.assert_eq(world.results, { true })
		helpers.assert_true(world.checker.is_ready())
	end))

	helpers.it("writes nothing into another operation's window", scenario(nil, function(world)
		local task = start_real_sync(world)
		world.window.session = world.window.session + 1
		local timers = #world.timers
		task.finish(0, MARKER)
		helpers.assert_eq(world.journal, { REMOVED, "callback:true" })
		helpers.assert_eq(#world.timers, timers, "a foreign window is never closed later either")
	end))
end)

helpers.describe("MLX bootstrap success with nothing left to do", function()
	helpers.it("stays silent when everything was already in place", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.clear()
		helpers.assert_eq(world.tasks[1].finish(0), true)
		helpers.assert_eq(world.journal, { REMOVED, "callback:true" })
		helpers.assert_eq(world.logged("success"), { "MLX virtualenv already in sync — fast path." })
		helpers.assert_true(world.checker.is_ready())
		-- The runtime vanished: a new selection must be able to install again.
		helpers.assert_true(world.select())
		helpers.assert_eq(#world.tasks, 2)
	end))

	helpers.it("closes the window a failed attempt left when the retry has nothing to do", scenario(nil, function(world)
		retry_after_failure(world).finish(0)
		helpers.assert_eq(world.journal, { REMOVED, "hide", "callback:true" })
		helpers.assert_nil(world.checker.get_failure_cause(), "the earlier cause is cleared")
		for revision = 1, 10 do
			helpers.assert_eq(world.checker.failure_action_admitted(revision), false, "a success leaves nothing to retry")
		end
		helpers.assert_nil(world.checker.get_failure_message())
		world.clear()
		helpers.assert_true(world.select())
		helpers.assert_eq(world.count("append_log"), 0, "the closed window is no longer claimed")
	end))

	helpers.it("keeps another operation's window on the silent path", scenario(nil, function(world)
		local task = retry_after_failure(world)
		world.window.session = world.window.session + 1
		task.finish(0)
		helpers.assert_eq(world.journal, { REMOVED, "callback:true" })
		helpers.assert_true(world.traced("debug",
			"Fast-path hide skipped: the window now belongs to another operation."))
	end))

	helpers.it("clears the broken flag of the runtime it rebuilt", scenario(nil, function(world)
		helpers.assert_true(world.checker.invalidate_runtime({ kind = "import_failed", repairable = true }))
		helpers.assert_true(world.select())
		helpers.assert_true(world.checker.is_runtime_broken(), "broken until the rebuild succeeded")
		world.tasks[1].finish(0)
		helpers.assert_eq(world.checker.is_runtime_broken(), false)
		helpers.assert_nil(world.checker.get_failure_cause())
	end))

	helpers.it("answers every caller that joined the running install, in order", scenario(nil, function(world)
		local order = {}
		helpers.assert_true(world.select())
		helpers.assert_true(world.checker.install_for_selection(function(ok) order[#order + 1] = { "second", ok } end))
		world.on.callback = function() order[#order + 1] = { "first", true } end
		world.tasks[1].finish(0)
		helpers.assert_eq(order, { { "first", true }, { "second", true } })
		helpers.assert_eq(#world.tasks, 1)
	end))
end)





-- ====================================
-- ====================================
-- ======= 2/ Failure =================
-- ====================================
-- ====================================

helpers.describe("MLX bootstrap failure in the progress window", function()
	helpers.it("opens the window to show a failure nothing was shown for", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.tasks[1].emit("first line\n", "uv exploded\n")
		world.clear()
		helpers.assert_eq(world.tasks[1].finish(3), true)
		helpers.assert_eq(world.journal, { REMOVED, "show:mlx.deps_failed",
			"set_error:mlx.cause_exit(3) mlx.repair_detail(uv exploded)", "callback:false" })
		helpers.assert_eq(world.shown,
			{ { kind = "mlx_install", title = "mlx.install_title", subtitle = "mlx.deps_failed" } })
		helpers.assert_true(world.checker.has_failed())
		helpers.assert_eq(world.checker.get_failure_message(),
			"mlx.cause_exit(3)\nmlx.repair_detail(uv exploded)\n\nmlx.repair_action(" .. Fixture.VENV
			.. ", mlx.repair_button)\n\nmlx.repair_log(/logs/today.log)")
		helpers.assert_eq(world.logged("error"),
			{ "MLX bootstrap failed (exit=3, cause=exit, path=nil). Last output: first line | uv exploded" })
	end))

	helpers.it("reuses the window its own progress already opened", scenario(nil, function(world)
		local task = start_real_sync(world)
		task.finish(1, "", "uv exploded\n")
		helpers.assert_eq(world.journal, { REMOVED, "set_detail:uv exploded", "append_log:uv exploded",
			"set_error:mlx.cause_exit(1) mlx.repair_detail(uv exploded)", "callback:false" })
	end))

	helpers.it("never writes its error into another operation's window", scenario(nil, function(world)
		world.window.active, world.window.session = true, 7
		helpers.assert_true(world.select())
		world.clear()
		world.tasks[1].finish(1)
		helpers.assert_eq(world.journal, { REMOVED, "callback:false" })
		helpers.assert_true(world.checker.has_failed(), "the failure itself is still published")
	end))

	helpers.it("treats a window it cannot read as somebody else's", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.clear()
		world.on.is_active = function() error("webview gone") end
		world.tasks[1].finish(1)
		helpers.assert_eq(world.journal, { REMOVED, "callback:false" })
		helpers.assert_true(world.checker.has_failed())
	end))

	helpers.it("claims no window that refused to open", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.clear()
		world.on.show = function() error("webview refused") end
		world.tasks[1].finish(1)
		helpers.assert_eq(world.journal, { REMOVED, "show:mlx.deps_failed", "callback:false" })
	end))
end)

helpers.describe("MLX bootstrap failure cause", function()
	helpers.it("keeps the platform in the cause so an unsupported Mac is named", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.tasks[1].finish(1, "", "dyld: bad CPU type in executable\n")
		helpers.assert_eq(world.checker.get_failure_cause().kind, "python",
			"this Mac is supported, so the interpreter is at fault")
	end))

	helpers.it("answers a pre-child network refusal with the shared contract's cause", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.tasks[1].emit("", "__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n")
		world.tasks[1].finish(78)
		local cause = world.checker.get_failure_cause()
		helpers.assert_eq(cause.kind, "proxy")
		helpers.assert_eq(cause.exit_code, 78)
	end))

	helpers.it("shows the last words of a script that ended without a newline", scenario(nil, function(world)
		local task = start_real_sync(world)
		task.emit("unfinished output", "unfinished error")
		world.clear()
		task.finish(1)
		helpers.assert_eq(world.journal, { REMOVED, "set_detail:unfinished error", "append_log:unfinished error",
			"set_detail:unfinished output", "append_log:unfinished output",
			"set_error:mlx.cause_exit(1) mlx.repair_detail(unfinished error)", "callback:false" })
		helpers.assert_true(world.traced("error",
			"MLX bootstrap failed (exit=1, cause=exit, path=nil). Last output: unfinished output | unfinished error"),
			"the two streams are never spliced into one line")
	end))

	helpers.it("accepts a retry once the failure was answered", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.tasks[1].finish(1)
		helpers.assert_eq(world.results, { false })
		helpers.assert_true(world.select())
		helpers.assert_eq(#world.tasks, 2)
		helpers.assert_nil(world.checker.get_failure_cause(), "a running retry has not failed")
		helpers.assert_nil(world.checker.get_failure_message())
	end))
end)

--- tests/unit/ai/engine/ollama/deps/test_deps_checker_deadline.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Deadline
--- DESCRIPTION:
--- A script that never ends is failed and terminated at its deadline; one that
--- ends publishes only after that deadline is physically gone.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama_deps_fixture")

local function deadline()
	return require("core.timing.engine.timings").sec("llm", "dependency_bootstrap_timeout_ms")
end

local function started(options, body)
	F.run(options, function(state, checker)
		local done, verdicts = F.completion()
		helpers.assert_true(checker.check_and_install_deps(done))
		body(state, checker, verdicts, F.live_timer(state, deadline()))
	end)
end

helpers.describe("Ollama checker deadline", function()
	helpers.it("fails the run, tells the caller and terminates the child", function()
		started(nil, function(state, checker, verdicts, timer)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			timer:fire()
			helpers.assert_eq(checker.get_state(), "failed")
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_failed")
			helpers.assert_eq(F.ui(state, "set_error")[1].args[1], "ollama.deps_failed")
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(state.tasks[1].terminations, 1)
			helpers.assert_true(F.logged(state, "error",
				string.format("timed out after %.1f seconds", deadline())))
		end)
	end)

	helpers.it("writes no window it does not hold", function()
		started(nil, function(state, _, _, timer)
			timer:fire()
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("refuses new callers and a reset until the terminated child is gone", function()
		started(nil, function(state, checker, verdicts, timer)
			timer:fire()
			local late, heard = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(late), false)
			helpers.assert_true(F.logged(state, "debug", "Stale Ollama dependency task"))
			helpers.assert_eq(checker.reset_bootstrap_state(), false)
			helpers.assert_true(F.logged(state, "debug", "already running — ignoring"))
			helpers.assert_eq(checker.get_state(), "failed")
			state.tasks[1]:complete(0)
			helpers.assert_eq(checker.get_state(), "failed")
			helpers.assert_eq(#state.daemon_requests, 0)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(heard, {})
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)

	helpers.it("drops the callers left waiting when one of them pauses the script", function()
		F.run(nil, function(state, checker)
			local heard = {}
			checker.check_and_install_deps(function()
				heard[#heard + 1] = "first"
				state.paused = true
			end)
			checker.check_and_install_deps(function() heard[#heard + 1] = "second" end)
			F.live_timer(state, deadline()):fire()
			state.tasks[1]:complete(143)
			state.paused = false
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[2]:complete(1)
			helpers.assert_eq(heard, { "first" })
		end)
	end)
end)

helpers.describe("Ollama checker deadline arming", function()
	helpers.it("does nothing while paused", function()
		started(nil, function(state, checker, verdicts, timer)
			state.paused = true
			timer:fire()
			helpers.assert_eq(checker.get_state(), "pending")
			helpers.assert_eq(state.tasks[1].terminations, 0)
			helpers.assert_eq(verdicts, {})
		end)
	end)

	helpers.it("does nothing while the start has not committed", function()
		F.run({ start_hook = function() end }, function(state, checker)
			state.start_hook = function() F.live_timer(state, deadline()):fire() end
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_eq(checker.get_state(), "pending")
			helpers.assert_eq(state.tasks[1].terminations, 0)
		end)
	end)

	helpers.it("is disarmed by the completion", function()
		started(nil, function(state, _, _, timer)
			state.tasks[1]:complete(1)
			helpers.assert_eq(timer.live, false)
		end)
	end)

	helpers.it("never starts a child without one", function()
		F.run({ timer_start_mode = function() return "false" end }, function(state, checker)
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), false)
			helpers.assert_eq(state.tasks[1].starts, 0)
			helpers.assert_eq(state.wrappers_removed, { F.WRAPPER })
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_failed")
			helpers.assert_eq(verdicts, { false })
			helpers.assert_true(checker.provisioning_idle())
		end)
	end)

	helpers.it("holds the completion until a refused disarm settles", function()
		local stuck = true
		started({ timer_stop_mode = function() return stuck and "false" or "true" end },
			function(state, checker, verdicts, timer)
				state.tasks[1]:complete(1, "", "late cause\n")
				helpers.assert_eq(checker.get_state(), "pending")
				helpers.assert_eq(verdicts, {})
				helpers.assert_true(checker.is_task_running())
				stuck = false
				timer:fire()
				helpers.assert_eq(checker.get_failure_message(), "late cause")
				helpers.assert_eq(verdicts, { false })
				helpers.assert_eq(checker.is_task_running(), false)
			end)
	end)
end)

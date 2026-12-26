--- tests/unit/ai/engine/ollama/deps/test_deps_checker_initial_and_pause.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Initial Check And Pause Joins
--- DESCRIPTION:
--- The boot-time check runs on a zero delay, and a script pause is complete
--- only once every timer and the running task are physically settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local function sec(section, key)
	return require("core.timing.engine.timings").sec(section, key)
end

--- Pauses the script the way ScriptControl does: publish, then join owners.
local function pause(state)
	state.epoch = state.epoch + 1
	state.paused = true
	return state.owner.pause()
end

helpers.describe("Ollama checker initial check", function()
	helpers.it("runs one check on a zero delay", function()
		F.run(nil, function(state, checker)
			helpers.assert_true(checker.schedule_initial_check())
			helpers.assert_true(checker.schedule_initial_check())
			helpers.assert_eq(#state.timers, 1)
			helpers.assert_eq(state.timers[1].delay, 0)
			helpers.assert_eq(#state.tasks, 0)
			state.timers[1]:fire()
			helpers.assert_eq(#state.tasks, 1)
		end)
	end)

	helpers.it("arms nothing while a check is already running", function()
		F.run(nil, function(state, checker)
			checker.check_and_install_deps(nil)
			local armed = #state.timers
			helpers.assert_true(checker.schedule_initial_check())
			helpers.assert_eq(#state.timers, armed)
		end)
	end)

	helpers.it("is rejected while paused", function()
		F.run(nil, function(state, checker)
			state.paused = true
			helpers.assert_eq(checker.schedule_initial_check(), false)
			helpers.assert_eq(#state.timers, 0)
			helpers.assert_true(F.logged(state, "debug", "initial bootstrap rejected by pause admission"))
		end)
	end)

	helpers.it("is refused while a finished run's window still awaits its close", function()
		F.run(nil, function(state, checker)
			checker.check_and_install_deps(nil)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(true)
			local armed = #state.timers
			helpers.assert_eq(checker.schedule_initial_check(), false)
			helpers.assert_eq(#state.timers, armed)
		end)
	end)

	helpers.it("reports a refused delay and leaves the checker usable", function()
		F.run({ timer_start_mode = function() return "false" end }, function(state, checker)
			helpers.assert_eq(checker.schedule_initial_check(), false)
			state.timer_start_mode = function() return "true" end
			helpers.assert_true(checker.schedule_initial_check())
		end)
	end)

	helpers.it("starts nothing when the delay fires after a pause", function()
		F.run(nil, function(state, checker)
			checker.schedule_initial_check()
			state.paused = true
			state.timers[1]:fire()
			helpers.assert_eq(#state.tasks, 0)
			helpers.assert_eq(state.stats, nil)
		end)
	end)

	helpers.it("answers the registration refusal of the script control", function()
		F.run({ unconfigured = true }, function(_, checker)
			helpers.assert_eq(checker.configure_pause_owner({
				is_paused = function() return false end,
				is_pause_transition_pending = function() return false end,
				get_pause_epoch = function() return 0 end,
				register_pause_owner = function() return false end,
			}), false)
			helpers.assert_eq(checker.schedule_initial_check(), false)
		end)
	end)
end)

helpers.describe("Ollama checker pause joins", function()
	helpers.it("terminates the running task once and waits for its completion", function()
		F.run(nil, function(state, checker)
			checker.check_and_install_deps(nil)
			local task = state.tasks[1]
			helpers.assert_eq(pause(state), false)
			helpers.assert_eq(task.terminations, 1)
			helpers.assert_true(F.logged(state, "debug",
				"Ollama dependency bootstrap termination accepted; awaiting exact completion."))
			helpers.assert_eq(state.owner.pause(), false)
			helpers.assert_eq(task.terminations, 1)
			helpers.assert_true(checker.is_task_running())
			task:complete(143)
			helpers.assert_eq(checker.is_task_running(), false)
			helpers.assert_eq(state.owner.pause(), true)
			helpers.assert_eq(checker.get_state(), "pending")
		end)
	end)

	helpers.it("terminates again after a refused termination", function()
		F.run({ terminate_result = false }, function(state, checker)
			checker.check_and_install_deps(nil)
			helpers.assert_eq(pause(state), false)
			helpers.assert_eq(state.owner.pause(), false)
			helpers.assert_eq(state.tasks[1].terminations, 2)
			helpers.assert_eq(F.logged(state, "debug", "termination accepted"), false)
		end)
	end)

	for _, accepted in ipairs({ true, false }) do
		helpers.it("is settled at once when the task completes inside a termination answering "
			.. tostring(accepted), function()
			F.run({ terminate_result = accepted,
				terminate_hook = function(task) task:complete(143) end }, function(state, checker)
				checker.check_and_install_deps(nil)
				helpers.assert_eq(pause(state), true)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "the deadline", delay = function() return sec("llm", "dependency_bootstrap_timeout_ms") end,
			arrange = function(checker) checker.check_and_install_deps(nil) end },
		{ name = "the initial delay", delay = function() return 0 end,
			arrange = function(checker) checker.schedule_initial_check() end },
		{ name = "the window close", delay = function()
			return sec("tooltip", "success_banner_autohide_ms")
		end, arrange = function(checker, state)
			checker.check_and_install_deps(nil)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(true)
		end },
	}) do
		helpers.it("stays unsettled while " .. case.name .. " timer refuses to stop", function()
			local stuck = true
			F.run({ terminate_hook = function(task) task:complete(143) end,
				timer_stop_mode = function(timer)
					if stuck and timer.delay == case.delay() then return "false" end
					return "true"
				end }, function(state, checker)
				case.arrange(checker, state)
				helpers.assert_eq(pause(state), false)
				stuck = false
				helpers.assert_eq(state.owner.pause(), true)
			end)
		end)
	end
end)

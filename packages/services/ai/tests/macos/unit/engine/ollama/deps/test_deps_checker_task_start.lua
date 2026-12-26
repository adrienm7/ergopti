--- tests/unit/ai/engine/ollama/deps/test_deps_checker_task_start.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Task Start
--- DESCRIPTION:
--- The window between asking the native task to start and committing it: a
--- refused start, output or a completion delivered before the call returns,
--- and a pause arriving inside it.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local function pause(state)
	state.epoch = state.epoch + 1
	state.paused = true
	return state.owner.pause()
end

local function run(options, body)
	F.run(options, function(state, checker)
		local done, verdicts = F.completion()
		body(state, checker, function() return checker.check_and_install_deps(done) end, verdicts)
	end)
end

helpers.describe("Ollama checker refused start", function()
	helpers.it("publishes the failure and terminates the task it could not start", function()
		run({ start_result = false }, function(state, checker, check, verdicts)
			helpers.assert_eq(check(), false)
			helpers.assert_eq(checker.get_state(), "failed")
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_task_start_failed")
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(state.tasks[1].terminations, 1)
			helpers.assert_eq(F.live_timer(state), nil)
			helpers.assert_true(checker.is_task_running())
			state.tasks[1]:complete(1)
			helpers.assert_eq(checker.is_task_running(), false)
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_task_start_failed")
			state.start_result = true
			helpers.assert_true(check())
		end)
	end)

	helpers.it("settles a completion the refused start had already delivered", function()
		run({ start_result = false, start_hook = function(task) task:complete(0) end },
			function(state, checker, check, verdicts)
				helpers.assert_eq(check(), false)
				helpers.assert_eq(state.tasks[1].terminations, 0)
				helpers.assert_eq(checker.is_task_running(), false)
				helpers.assert_eq(checker.get_state(), "failed")
				helpers.assert_eq(verdicts, { false })
				helpers.assert_eq(#state.daemon_requests, 0)
			end)
	end)

	helpers.it("drops the intent, publishing nothing, when a pause arrived inside the start", function()
		local state_ref
		run({ start_result = false, start_hook = function() state_ref.paused = true end },
			function(state, checker, check, verdicts)
				state_ref = state
				helpers.assert_eq(check(), false)
				helpers.assert_eq(checker.get_state(), "pending")
				helpers.assert_eq(verdicts, {})
				state.tasks[1]:complete(1)
				state.paused, state.start_result, state.start_hook = false, true, nil
				helpers.assert_true(checker.check_and_install_deps(nil))
				state.tasks[2]:complete(1)
				helpers.assert_eq(verdicts, {})
			end)
	end)

	helpers.it("forgets the callers left waiting when one of them pauses the script", function()
		run({ start_result = false }, function(state, checker)
			local heard = {}
			state.start_hook = function()
				checker.check_and_install_deps(function() heard[#heard + 1] = "second" end)
			end
			helpers.assert_eq(checker.check_and_install_deps(function()
				heard[#heard + 1] = "first"
				state.paused = true
			end), false)
			state.tasks[1]:complete(1)
			state.paused, state.start_result, state.start_hook = false, true, nil
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[2]:complete(1)
			helpers.assert_eq(heard, { "first" })
		end)
	end)
end)

helpers.describe("Ollama checker completion before the start", function()
	helpers.it("treats a completion delivered at creation as a failed start", function()
		run(nil, function(state, checker, check, verdicts)
			local new = hs.task.new
			hs.task.new = function(executable, done, stream, args)
				local task = new(executable, done, stream, args)
				done(0, "", "")
				return task
			end
			helpers.assert_eq(check(), false)
			helpers.assert_eq(state.tasks[1].starts, 0)
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_task_start_failed")
			helpers.assert_eq(checker.is_task_running(), false)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(#state.daemon_requests, 0, "a task that never started provisioned nothing")
		end)
	end)
end)

helpers.describe("Ollama checker output during the start", function()
	helpers.it("keeps early output and the early completion for after the commit", function()
		run({ start_hook = function(task)
			helpers.assert_eq(task:chunk("OLLAMA_INSTALLING\n", ""), true)
			helpers.assert_eq(task:chunk("early line\n", ""), true)
		end }, function(state, _, check)
			helpers.assert_true(check())
			helpers.assert_eq(F.writes(state), "show,set_detail,append_log")
			helpers.assert_eq(F.ui(state, "set_detail")[1].args[1], "early line")
		end)
	end)

	helpers.it("consumes held output once, before the held completion", function()
		run({ start_hook = function(task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			helpers.assert_eq(task:complete(0), true)
			helpers.assert_eq(task:complete(1), false)
			helpers.assert_eq(task:chunk("too late\n", ""), false)
		end }, function(state, checker, check)
			helpers.assert_true(check())
			helpers.assert_eq(F.ui(state, "show")[1].args[1].subtitle, "ollama.deps_step_installing")
			helpers.assert_eq(checker.get_state(), "ready")
			helpers.assert_eq(#state.daemon_requests, 1)
			helpers.assert_eq(checker.is_task_running(), false)
		end)
	end)

	helpers.it("terminates when consuming the held output is revoked", function()
		run(nil, function(state, _, check)
			state.start_hook = function(task)
				task:chunk("OLLAMA_INSTALLING\n", "")
				task:chunk("second chunk\n", "")
			end
			state.hooks.show = function() state.paused = true end
			helpers.assert_eq(check(), false)
			helpers.assert_eq(state.tasks[1].terminations, 1)
			helpers.assert_eq(F.live_timer(state), nil)
			helpers.assert_eq(F.logged(state, "info", "[script] second chunk"), false)
		end)
	end)

end)

helpers.describe("Ollama checker pause inside the start", function()
	helpers.it("rolls the start back when a pause revokes the intent inside it", function()
		local state_ref
		run({ start_hook = function() pause(state_ref) end }, function(state, checker, check, verdicts)
			state_ref = state
			helpers.assert_eq(check(), false)
			helpers.assert_eq(state.tasks[1].terminations, 1)
			helpers.assert_eq(F.live_timer(state), nil)
			state.tasks[1]:complete(143)
			state.paused, state.start_hook = false, nil
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[2]:complete(1)
			helpers.assert_eq(verdicts, {}, "the dropped caller hears no later run")
		end)
	end)

	helpers.it("settles a held completion when a pause revokes the intent inside the start", function()
		local state_ref
		run({ start_hook = function(task)
			task:complete(0)
			pause(state_ref)
		end }, function(state, checker, check)
			state_ref = state
			helpers.assert_eq(check(), false)
			helpers.assert_eq(checker.is_task_running(), false)
			helpers.assert_eq(state.tasks[1].terminations, 1)
		end)
	end)
end)

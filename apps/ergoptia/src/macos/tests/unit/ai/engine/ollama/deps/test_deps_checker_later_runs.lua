--- tests/unit/ai/engine/ollama/deps/test_deps_checker_later_runs.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Later Runs
--- DESCRIPTION:
--- Whatever way a run ended or was cut, nothing of it reaches the next one: a
--- later run that a pause cuts is launched again instead of being answered
--- with an old verdict, and callers that were dropped stay dropped.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama_deps_fixture")

local function sec(section, key)
	return require("core.timing.engine.timings").sec(section, key)
end

local function pause(state)
	state.epoch, state.paused = state.epoch + 1, true
	return state.owner.pause()
end

local function resume(state)
	state.epoch, state.paused = state.epoch + 1, false
	helpers.assert_true(state.owner.resume())
	F.live_timer(state, 0):fire()
end

--- Starts a run, cuts it with a pause and requires the resume to launch it.
local function relaunches(state, checker)
	local done, verdicts = F.completion()
	helpers.assert_true(checker.check_and_install_deps(done))
	local launched = #state.tasks
	pause(state)
	state.tasks[launched]:complete(143)
	resume(state)
	helpers.assert_eq(#state.tasks, launched + 1, "the cut run is launched again")
	helpers.assert_eq(verdicts, {}, "no verdict of an earlier run")
end

--- Three callers; the first one pauses the script from inside its verdict.
local function pausing_callers(state, checker)
	for index = 1, 3 do
		checker.check_and_install_deps(function()
			if index == 1 then state.paused = true end
		end)
	end
end

local function close_window(state)
	state.paused = false
	F.live_timer(state, sec("tooltip", "success_banner_autohide_ms")):fire()
end

helpers.describe("Ollama checker after a delivery finished late", function()
	for _, replaced in ipairs({ false, true }) do
		helpers.it("relaunches once the close delivered the rest, replaced=" .. tostring(replaced), function()
			F.run(nil, function(state, checker)
				checker.check_and_install_deps(nil)
				state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
				pausing_callers(state, checker)
				state.tasks[1]:complete(0)
				state.daemon_requests[1].on_settled(true)
				if replaced then state.ui_session = state.ui_session + 1 end
				close_window(state)
				relaunches(state, checker)
			end)
		end)
	end

	helpers.it("relaunches once a resume delivered the rest", function()
		F.run(nil, function(state, checker)
			pausing_callers(state, checker)
			state.tasks[1]:complete(1)
			state.owner.pause()
			resume(state)
			helpers.assert_eq(F.logged(state, "error", "replay refused"), false)
			relaunches(state, checker)
		end)
	end)

	helpers.it("relaunches after a resume that lost its epoch", function()
		F.run(nil, function(state, checker)
			checker.check_and_install_deps(nil)
			pause(state)
			state.tasks[1]:complete(143)
			state.epoch, state.paused = state.epoch + 1, false
			state.owner.resume()
			state.epoch = state.epoch + 1
			F.live_timer(state, 0):fire()
			helpers.assert_eq(checker.get_state(), "failed")
			relaunches(state, checker)
		end)
	end)
end)

helpers.describe("Ollama checker after an ordinary or cut ending", function()
	local endings = {
		{ name = "a failure", finish = function(state) state.tasks[1]:complete(1) end },
		{ name = "a success", finish = function(state)
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(true)
		end },
		{ name = "a timeout", finish = function(state)
			F.live_timer(state, sec("llm", "dependency_bootstrap_timeout_ms")):fire()
			state.tasks[1]:complete(143)
		end },
	}
	for _, ending in ipairs(endings) do
		helpers.it("relaunches the next run after " .. ending.name, function()
			F.run(nil, function(state, checker)
				checker.check_and_install_deps(function() end)
				ending.finish(state)
				relaunches(state, checker)
			end)
		end)
	end

	helpers.it("relaunches the next run after a timeout whose callers paused", function()
		F.run(nil, function(state, checker)
			pausing_callers(state, checker)
			F.live_timer(state, sec("llm", "dependency_bootstrap_timeout_ms")):fire()
			state.tasks[1]:complete(143)
			state.paused = false
			relaunches(state, checker)
		end)
	end)
end)

helpers.describe("Ollama checker replayed launch that cannot commit", function()
	--- A run cut by a pause, whose replay meets `break_start`.
	local function replayed(break_start, body)
		F.run(nil, function(state, checker)
			local done, verdicts = F.completion()
			checker.check_and_install_deps(done)
			pause(state)
			state.tasks[1]:complete(143)
			break_start(state)
			resume(state)
			state.start_hook, state.start_result = nil, nil
			if state.tasks[2] then state.tasks[2]:complete(143) end
			body(state, verdicts)
		end)
	end

	for _, case in ipairs({
		{ name = "a refused start cut by a pause", arrange = function(state)
			state.start_result = false
			state.start_hook = function() pause(state) end
		end },
		{ name = "a pause inside the start", arrange = function(state)
			state.start_hook = function() pause(state) end
		end },
	}) do
		helpers.it("keeps its caller for the next resume after " .. case.name, function()
			replayed(case.arrange, function(state, verdicts)
				helpers.assert_eq(verdicts, {})
				resume(state)
				helpers.assert_eq(#state.tasks, 3)
				state.tasks[3]:complete(1)
				helpers.assert_eq(verdicts, { false })
			end)
		end)
	end
end)

helpers.describe("Ollama checker stray native answers", function()
	helpers.it("leaves a running check alone when a task that never started completes", function()
		local refuse = true
		F.run({ timer_start_mode = function() return refuse and "false" or "true" end },
			function(state, checker)
				checker.check_and_install_deps(nil)
				refuse = false
				helpers.assert_true(checker.check_and_install_deps(nil))
				state.tasks[1]:complete(0)
				helpers.assert_eq(checker.is_task_running(), true)
				helpers.assert_eq(checker.provisioning_idle(), false)
			end)
	end)

	helpers.it("frees an intent left committed without a script to replay", function()
		F.run(nil, function(state, checker)
			-- A lost resume first leaves no replayable intent behind.
			checker.check_and_install_deps(nil)
			pause(state)
			state.tasks[1]:complete(143)
			state.epoch, state.paused = state.epoch + 1, false
			state.owner.resume()
			state.epoch = state.epoch + 1
			F.live_timer(state, 0):fire()
			F.managed_preparation(state, { lapses_at = 11 })
			checker.install_native_for_selection("decision", F.RESOLVED_BIN, "native_managed",
				F.NATIVE_DIR, "/models")
			state.tasks[2]:complete(143)
			pause(state)
			resume(state)
			helpers.assert_eq(F.logged(state, "error", "replay refused"), false)
			helpers.assert_eq(#state.tasks, 2, "nothing is left to launch")
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)
end)

local DEADLINE = "Ollama dependency bootstrap deadline"

local function deadline_stuck(timer)
	return timer.delay == sec("llm", "dependency_bootstrap_timeout_ms") and "false" or "true"
end

local function refused(state, label)
	helpers.assert_true(F.logged(state, "error",
		label .. " timer cancellation refused; exact handle retained"))
end

helpers.describe("Ollama checker names of its cancelled timers", function()
	for _, case in ipairs({
		{ name = "a currency withdrawn as it is armed", from = 7 },
		{ name = "a start that cannot be marked", from = 99, mark = false },
		{ name = "a currency withdrawn after the mark", from = 9 },
		{ name = "a currency withdrawn at commit", from = 10 },
	}) do
		helpers.it("names the deadline it cannot stop after " .. case.name, function()
			F.run({ timer_stop_mode = deadline_stuck }, function(state, checker)
				F.managed_preparation(state, { lapses_at = case.from, mark = case.mark })
				checker.install_native_for_selection("decision", F.RESOLVED_BIN, "native_managed",
					F.NATIVE_DIR, "/models")
				refused(state, DEADLINE)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "a refused start", arrange = function(state) state.start_result = false end },
		{ name = "revoked held output", arrange = function(state)
			state.start_hook = function(task) task:chunk("OLLAMA_INSTALLING\n", "") end
			state.hooks.show = function() state.paused = true end
		end },
		{ name = "a completion", arrange = function(state)
			state.start_hook = function(task) task:complete(1) end
		end },
	}) do
		helpers.it("names the deadline it cannot stop after " .. case.name, function()
			F.run({ timer_stop_mode = deadline_stuck }, function(state, checker)
				case.arrange(state)
				checker.check_and_install_deps(nil)
				refused(state, DEADLINE)
			end)
		end)
	end
end)

helpers.describe("Ollama checker cancellations around arming", function()
	helpers.it("tries no second stop of a deadline that was never armed", function()
		F.run({ timer_start_mode = function() return "false" end,
			timer_stop_mode = deadline_stuck }, function(state, checker)
			checker.check_and_install_deps(nil)
			helpers.assert_eq(state.timers[1].live, false)
			helpers.assert_eq(F.logged(state, "error", "cancellation refused"), false)
		end)
	end)

	helpers.it("names the close it cannot take back when a pause lands while arming it", function()
		local state_ref
		F.run({ timer_start_mode = function(timer)
			if timer.delay == sec("tooltip", "success_banner_autohide_ms") then state_ref.paused = true end
			return "true"
		end, timer_stop_mode = function(timer)
			return timer.delay == sec("tooltip", "success_banner_autohide_ms") and "false" or "true"
		end }, function(state, checker)
			state_ref = state
			checker.check_and_install_deps(nil)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(true)
			refused(state, "Ollama bootstrap auto-hide rollback")
		end)
	end)
end)

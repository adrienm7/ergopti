--- tests/unit/ai/engine/ollama/deps/test_deps_checker_replay.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Replay
--- DESCRIPTION:
--- What a resume owes a paused bootstrap: the delayed initial check, the script
--- run, the window close or the verdicts not yet delivered, and nothing twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local function hide_delay()
	return require("core.timing.engine.timings").sec("tooltip", "success_banner_autohide_ms")
end

local function pause(state)
	state.epoch = state.epoch + 1
	state.paused = true
	return state.owner.pause()
end

--- Publishes RESUMED, without delivering the staged replay.
local function stage_resume(state)
	state.epoch = state.epoch + 1
	state.paused = false
	helpers.assert_true(state.owner.resume())
	return F.live_timer(state, 0)
end

local function resume(state)
	stage_resume(state):fire()
end

--- Three callers, the chosen one pausing the script from inside its verdict.
local function callers(state, checker, pausing)
	local heard = {}
	for index, name in ipairs({ "a", "b", "c" }) do
		checker.check_and_install_deps(function(ok)
			heard[#heard + 1] = name .. "=" .. tostring(ok)
			if pausing[index] then state.paused = true end
		end)
	end
	return heard
end

--- Runs a full success with an open window, so a close is pending.
local function closing(body, options)
	F.run(options, function(state, checker)
		local done, verdicts = F.completion()
		checker.check_and_install_deps(done)
		state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
		state.tasks[1]:complete(0)
		state.daemon_requests[1].on_settled(true)
		state.ui = {}
		body(state, checker, verdicts)
	end)
end

helpers.describe("Ollama checker replay", function()
	helpers.it("re-arms an initial check the pause cancelled", function()
		F.run(nil, function(state, checker)
			checker.schedule_initial_check()
			helpers.assert_true(pause(state))
			resume(state)
			helpers.assert_eq(#state.tasks, 0)
			F.live_timer(state, 0):fire()
			helpers.assert_eq(#state.tasks, 1)
		end)
	end)

	helpers.it("runs the script again and keeps the waiting caller", function()
		F.run(nil, function(state, checker)
			local done, verdicts = F.completion()
			checker.check_and_install_deps(done)
			pause(state)
			state.tasks[1]:complete(143)
			helpers.assert_eq(verdicts, {})
			resume(state)
			helpers.assert_eq(#state.tasks, 2)
			state.tasks[2]:complete(1)
			helpers.assert_eq(verdicts, { false })
		end)
	end)
end)

helpers.describe("Ollama checker verdicts a pause interrupted", function()
	helpers.it("delivers the verdicts a pause interrupted without running again", function()
		F.run(nil, function(state, checker)
			local heard = callers(state, checker, { true })
			state.tasks[1]:complete(1, "", "broke\n")
			helpers.assert_eq(heard, { "a=false" })
			state.owner.pause()
			resume(state)
			helpers.assert_eq(heard, { "a=false", "b=false", "c=false" })
			helpers.assert_eq(#state.tasks, 1)
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)

	helpers.it("delivers interrupted success verdicts as success", function()
		F.run(nil, function(state, checker)
			local heard = callers(state, checker, { true })
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(true)
			state.owner.pause()
			resume(state)
			helpers.assert_eq(heard, { "a=true", "b=true", "c=true" })
			helpers.assert_eq(#state.tasks, 1)
		end)
	end)

	helpers.it("keeps the callers still waiting when the replayed delivery is paused again", function()
		F.run(nil, function(state, checker)
			local heard = callers(state, checker, { true, true })
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(true)
			state.owner.pause()
			resume(state)
			helpers.assert_eq(heard, { "a=true", "b=true" })
			helpers.assert_eq(checker.get_state(), "ready", "a pause does not undo a finished install")
			resume(state)
			helpers.assert_eq(heard, { "a=true", "b=true", "c=true" })
		end)
	end)

	helpers.it("fails the run when the resume loses its epoch", function()
		F.run(nil, function(state, checker)
			local done, verdicts = F.completion()
			checker.check_and_install_deps(done)
			pause(state)
			state.tasks[1]:complete(143)
			local staged = stage_resume(state)
			state.epoch = state.epoch + 1
			staged:fire()
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(checker.get_state(), "failed")
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_failed")
			helpers.assert_eq(#state.tasks, 1)
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)
end)

helpers.describe("Ollama checker replayed window close", function()
	helpers.it("re-arms a paused window close and runs nothing again", function()
		closing(function(state, _, verdicts)
			helpers.assert_true(pause(state))
			resume(state)
			helpers.assert_eq(F.writes(state), "")
			F.live_timer(state, hide_delay()):fire()
			helpers.assert_eq(F.writes(state), "hide")
			helpers.assert_eq(#state.tasks, 1)
			helpers.assert_eq(verdicts, { true })
		end)
	end)

	helpers.it("still spares a window replaced while the script was paused", function()
		closing(function(state)
			pause(state)
			state.ui_session = state.ui_session + 1
			resume(state)
			F.live_timer(state, hide_delay()):fire()
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("keeps a successful verdict when the close cannot be re-armed", function()
		closing(function(state, checker)
			pause(state)
			state.timer_start_mode = function(timer)
				return timer.delay == hide_delay() and "false" or "true"
			end
			resume(state)
			helpers.assert_eq(checker.get_state(), "ready")
			helpers.assert_eq(checker.get_failure_message(), nil)
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)

	helpers.it("closes nothing when the delay fires after a pause", function()
		closing(function(state)
			local timer = F.live_timer(state, hide_delay())
			state.paused = true
			timer:fire()
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("closes nothing when the pause arrives inside the session query", function()
		closing(function(state)
			state.hooks.session_id = function() state.paused = true end
			F.live_timer(state, hide_delay()):fire()
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("leaves no close armed when the pause arrives while arming it", function()
		local state_ref
		F.run({ timer_start_mode = function(timer)
			if timer.delay == hide_delay() then state_ref.paused = true end
			return "true"
		end }, function(state, checker)
			state_ref = state
			local done, verdicts = F.completion()
			checker.check_and_install_deps(done)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(true)
			helpers.assert_eq(F.live_timer(state, hide_delay()), nil)
			helpers.assert_eq(verdicts, {})
		end)
	end)
end)

helpers.describe("Ollama checker verdicts delivered by the window close", function()
	for _, replaced in ipairs({ false, true }) do
		local window = replaced and " on a replaced window" or ""
		helpers.it("delivers the remaining verdicts when the close fires" .. window, function()
			F.run(nil, function(state, checker)
				checker.check_and_install_deps(nil)
				state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
				local heard = callers(state, checker, { true })
				state.tasks[1]:complete(0)
				state.daemon_requests[1].on_settled(true)
				helpers.assert_eq(heard, { "a=true" })
				state.paused = false
				if replaced then state.ui_session = state.ui_session + 1 end
				F.live_timer(state, hide_delay()):fire()
				helpers.assert_eq(heard, { "a=true", "b=true", "c=true" })
				helpers.assert_true(checker.check_and_install_deps(nil))
			end)
		end)

		helpers.it("keeps the rest queued when a verdict pauses during the close" .. window, function()
			F.run(nil, function(state, checker)
				checker.check_and_install_deps(nil)
				state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
				local heard = callers(state, checker, { true, true })
				state.tasks[1]:complete(0)
				state.daemon_requests[1].on_settled(true)
				state.paused = false
				if replaced then state.ui_session = state.ui_session + 1 end
				F.live_timer(state, hide_delay()):fire()
				helpers.assert_eq(heard, { "a=true", "b=true" })
				state.paused = false
				-- The run is not complete yet: its intent is still held.
				helpers.assert_eq(checker.check_and_install_deps(nil), false)
			end)
		end)
	end

	helpers.it("closes again on resume when the pause arrived inside the close", function()
		closing(function(state)
			state.hooks.hide = function() state.paused = true end
			F.live_timer(state, hide_delay()):fire()
			state.paused = false
			state.hooks = {}
			state.ui = {}
			state.owner.pause()
			state.epoch = state.epoch + 1
			resume(state)
			F.live_timer(state, hide_delay()):fire()
			helpers.assert_eq(F.writes(state), "hide")
		end)
	end)
end)

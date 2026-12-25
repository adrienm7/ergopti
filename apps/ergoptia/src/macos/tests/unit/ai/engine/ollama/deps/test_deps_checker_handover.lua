--- tests/unit/ai/engine/ollama/deps/test_deps_checker_handover.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Handover
--- DESCRIPTION:
--- A run gives way to a pause, a resume or a successor at awkward moments: in a
--- caller's own answer, while its window closes, after a launch that never
--- started. What it still owed is then done once, by whoever took over.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local LEFT = "Ollama dependency bootstrap replay left to the newer pause."

--- Pauses the script as ScriptControl does: the owner first, then the state.
local function pause(state)
	state.epoch = state.epoch + 1
	local settled = state.owner.pause()
	state.paused = true
	return settled
end

--- Resumes it and lets the staged replay run.
local function resume(state)
	state.paused, state.epoch = false, state.epoch + 1
	helpers.assert_true(state.owner.resume())
	local timer = F.live_timer(state, 0)
	if timer then timer:fire() end
end

--- Registers three callers; the ones listed in `pausing` pause from their answer.
local function three_callers(state, checker, pausing)
	local heard = {}
	for index = 1, 3 do
		checker.check_and_install_deps(function(ok)
			heard[#heard + 1] = { index, ok }
			if pausing[index] then pause(state) end
		end)
	end
	return heard
end

helpers.describe("Ollama checker handing a verdict over", function()
	helpers.it("answers one caller per run when each answer pauses the script", function()
		F.run({}, function(state, checker)
			local heard = three_callers(state, checker, { [1] = true, [2] = true })
			state.tasks[1]:complete(1, "", "broke\n")
			helpers.assert_eq(heard, { { 1, false } })
			resume(state)
			helpers.assert_eq(heard, { { 1, false }, { 2, false } })
			helpers.assert_true(F.logged(state, "debug", LEFT))
			resume(state)
			helpers.assert_eq(#heard, 3)
			helpers.assert_eq(#state.tasks, 1, "the known verdict needs no second script")
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_eq(#state.tasks, 2)
		end)
	end)

	helpers.it("goes on in its window when a pause interrupts the closing", function()
		F.run({}, function(state, checker)
			checker.check_and_install_deps(nil)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			state.timer_start_mode = function(timer) return timer.delay > 0 and timer.delay < 60 and "false" or "true" end
			state.hooks.hide = function() state.hooks.hide = nil; pause(state) end
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(true)
			state.timer_start_mode = function() return "true" end
			state.ui_active = true
			resume(state)
			local before = #F.ui(state, "set_step")
			state.tasks[2]:chunk("OLLAMA_INSTALLING\n", "")
			helpers.assert_eq(#F.ui(state, "set_step"), before + 1)
		end)
	end)

	helpers.it("leaves its window open when the pause comes before the delayed closing", function()
		F.run({}, function(state, checker)
			package.loaded["updater.ui.download_window"].session_id = nil
			checker.check_and_install_deps(nil)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(true)
			state.paused = true
			F.live_timer(state):fire()
			helpers.assert_eq(#F.ui(state, "hide"), 0)
		end)
	end)

	helpers.it("leaves its window open when a pause lands while it is identified", function()
		F.run({}, function(state, checker)
			checker.check_and_install_deps(nil)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			state.timer_start_mode = function(timer) return timer.delay > 0 and timer.delay < 60 and "false" or "true" end
			state.tasks[1]:complete(0)
			local window = package.loaded["updater.ui.download_window"]
			local identify, asked = window.session_id, 0
			window.session_id = function()
				asked = asked + 1
				-- The first question precedes the ready step, the second the closing.
				if asked == 2 then pause(state) end
				return identify()
			end
			state.daemon_requests[1].on_settled(true)
			helpers.assert_eq(asked, 2)
			helpers.assert_eq(#F.ui(state, "hide"), 0)
		end)
	end)
end)

helpers.describe("Ollama checker whose script ends out of turn", function()
	helpers.it("ends a running script when a resume comes without a pause", function()
		F.run({}, function(state, checker)
			checker.check_and_install_deps(nil)
			helpers.assert_eq(state.owner.resume(), false)
			helpers.assert_eq(state.tasks[1].terminations, 1)
			state.tasks[1]:complete(143)
			helpers.assert_eq(checker.get_state(), "pending", "a script ended on request is no failure")
		end)
	end)

	helpers.it("ignores the late end of a script that never started", function()
		F.run({}, function(state, checker)
			state.timer_start_mode = function() return "false" end
			helpers.assert_eq(checker.check_and_install_deps(nil), false)
			state.timer_start_mode = function() return "true" end
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[1]:complete(143)
			helpers.assert_true(checker.is_task_running(), "its successor still runs")
		end)
	end)
end)

helpers.describe("Ollama checker between the script and the daemon", function()
	helpers.it("is ready as soon as the runtime is there, whatever failed before", function()
		F.run({}, function(state, checker)
			checker.check_and_install_deps(nil)
			state.tasks[1]:complete(1, "", "broke\n")
			checker.check_and_install_deps(nil)
			state.tasks[2]:complete(0)
			helpers.assert_eq(#state.daemon_requests, 1)
			helpers.assert_true(checker.is_ready())
			helpers.assert_nil(checker.get_failure_message())
			helpers.assert_eq(checker.get_daemon_state(), "pending")
		end)
	end)

	helpers.it("asks a window nothing more once a pause lands while it is looked at", function()
		F.run({}, function(state, checker)
			checker.check_and_install_deps(nil)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			state.tasks[1]:complete(0)
			local window = package.loaded["updater.ui.download_window"]
			window.is_active = function() pause(state); return true end
			local before = #F.ui(state, "session_id")
			state.daemon_requests[1].on_settled(true)
			helpers.assert_eq(state.paused, true)
			helpers.assert_eq(#F.ui(state, "session_id"), before)
		end)
	end)

	helpers.it("shows a last line the script left without its end", function()
		F.run({}, function(state, checker)
			checker.check_and_install_deps(nil)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			state.tasks[1]:complete(0, "last words", "")
			local details = F.ui(state, "set_detail")
			helpers.assert_eq(details[#details].args[1], "last words")
		end)
	end)
end)

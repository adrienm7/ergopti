--- tests/unit/ai/engine/ollama/deps/test_deps_checker_success_window.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Success Window
--- DESCRIPTION:
--- A window the script's markers opened walks to its final step, then closes
--- on its own delay. A silent run paints nothing, another operation's window
--- is never closed, and a refused delay closes the window at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local function hide_delay()
	return require("core.timing.engine.timings").sec("tooltip", "success_banner_autohide_ms")
end

--- Refuses only the auto-hide timer, running `during` as the refusal happens.
local function refuse_hide(during)
	return function(timer)
		if timer.delay ~= require("core.timing.engine.timings")
			.sec("tooltip", "success_banner_autohide_ms") then return "true" end
		if during then during() end
		return "false"
	end
end

--- Starts a run whose window is open, with one caller.
local function opened(options, body)
	F.run(options, function(state, checker)
		local done, verdicts = F.completion()
		helpers.assert_true(checker.check_and_install_deps(done))
		state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
		state.ui = {}
		body(state, checker, verdicts)
	end)
end

--- Completes the script and the daemon.
local function finish(state)
	state.tasks[1]:complete(0)
	state.daemon_requests[1].on_settled(true)
end

helpers.describe("Ollama checker success window", function()
	helpers.it("walks to ready at 100 percent, answers, then closes on its delay", function()
		opened(nil, function(state, checker, verdicts)
			finish(state)
			helpers.assert_eq(F.writes(state), "set_step,set_step,set_progress")
			helpers.assert_eq(F.ui(state, "set_step")[1].args[1], "ollama.deps_step_starting")
			helpers.assert_eq(F.ui(state, "set_step")[2].args[1], "ollama.deps_step_ready")
			helpers.assert_eq(F.ui(state, "set_progress")[1].args[1], 100)
			helpers.assert_eq(verdicts, { true })
			local timer = F.live_timer(state, hide_delay())
			helpers.assert_true(timer ~= nil)
			state.ui = {}
			timer:fire()
			helpers.assert_eq(F.writes(state), "hide")
			helpers.assert_eq(verdicts, { true })
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)

	helpers.it("ends on verified for another owner's installation", function()
		opened({ resolve = { F.RESOLVED_BIN, nil, "homebrew" } }, function(state)
			state.tasks[1]:complete(0)
			helpers.assert_eq(F.ui(state, "set_step")[2].args[1], "ollama.deps_step_verified")
			helpers.assert_eq(F.ui(state, "set_progress")[1].args[1], 100)
		end)
	end)

	helpers.it("paints nothing and arms no close on a silent run", function()
		F.run(nil, function(state, checker)
			checker.check_and_install_deps(nil)
			finish(state)
			helpers.assert_eq(F.writes(state), "")
			helpers.assert_eq(F.live_timer(state), nil)
		end)
	end)

	local gone = {
		{ name = "was closed", arrange = function(state) state.ui_active = false end },
		{ name = "belongs to another operation", arrange = function(state) state.ui_session = 99 end },
		{ name = "cannot say whether it is open",
			arrange = function(state) state.hooks.is_active = function() error("gone") end end },
	}
	for _, case in ipairs(gone) do
		helpers.it("writes nothing to a window that " .. case.name, function()
			opened(nil, function(state, _, verdicts)
				case.arrange(state)
				finish(state)
				helpers.assert_eq(F.writes(state), "")
				helpers.assert_eq(F.live_timer(state), nil)
				helpers.assert_eq(verdicts, { true })
			end)
		end)
	end
end)

helpers.describe("Ollama checker success window closing", function()
	helpers.it("leaves a window replaced during the delay open and gives up its claim", function()
		opened(nil, function(state, checker)
			finish(state)
			local timer = F.live_timer(state, hide_delay())
			local claimed = state.ui_session
			state.ui_session = claimed + 1
			state.ui = {}
			timer:fire()
			helpers.assert_eq(F.writes(state), "")
			helpers.assert_true(F.logged(state, "debug", "Auto-hide skipped"))
			state.ui_session = claimed
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[2]:chunk("OLLAMA_VERIFIED\n", "")
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("closes a window that never had a session identity", function()
		F.run(nil, function(state, checker)
			local window = package.loaded["updater.ui.download_window"]
			window.session_id = nil
			checker.check_and_install_deps(nil)
			state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
			finish(state)
			window.session_id = function() return 42 end
			state.ui = {}
			F.live_timer(state, hide_delay()):fire()
			helpers.assert_eq(F.writes(state), "hide")
		end)
	end)

	helpers.it("closes its window when the session can no longer be read", function()
		opened(nil, function(state)
			finish(state)
			package.loaded["updater.ui.download_window"].session_id = function() error("gone") end
			state.ui = {}
			F.live_timer(state, hide_delay()):fire()
			helpers.assert_eq(F.writes(state), "hide")
		end)
	end)

	helpers.it("closes at once and still answers when the delay is refused", function()
		opened({ timer_start_mode = refuse_hide() }, function(state, checker, verdicts)
			finish(state)
			helpers.assert_eq(F.writes(state), "set_step,set_step,set_progress,hide")
			helpers.assert_eq(verdicts, { true })
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)

	helpers.it("gives up its claim after closing at once", function()
		opened({ timer_start_mode = refuse_hide() }, function(state, checker)
			finish(state)
			state.ui_active = true
			state.ui = {}
			checker.check_and_install_deps(nil)
			state.tasks[2]:chunk("OLLAMA_VERIFIED\n", "")
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("does not close another operation's window when the delay is refused", function()
		local state_ref
		opened({ timer_start_mode = refuse_hide(function()
			state_ref.ui_session = 99
		end) }, function(state, _, verdicts)
			state_ref = state
			finish(state)
			helpers.assert_eq(F.writes(state), "set_step,set_step,set_progress")
			helpers.assert_true(F.logged(state, "debug", "Immediate hide skipped"))
			helpers.assert_eq(verdicts, { true })
		end)
	end)
end)

helpers.describe("Ollama checker success revoked by a pause", function()
	--- Pauses inside the nth call of `name`, then completes the script.
	local function paused_inside(name, nth, options, body)
		opened(options, function(state, checker, verdicts)
			local seen = 0
			state.hooks[name] = function()
				seen = seen + 1
				if seen == nth then state.paused = true end
			end
			state.tasks[1]:complete(0)
			if state.daemon_requests[1] then state.daemon_requests[1].on_settled(true) end
			body(state, checker, verdicts)
		end)
	end

	--- Each point, with the writes that had already happened when the pause came.
	local points = {
		{ "the first busy query", "is_active", 1, "" },
		{ "the first ownership check", "session_id", 1, "" },
		{ "the starting step", "set_step", 1, "set_step" },
		{ "the second busy query", "is_active", 2, "set_step" },
		{ "the second ownership check", "session_id", 2, "set_step" },
		{ "the final step", "set_step", 2, "set_step,set_step" },
		{ "the progress write", "set_progress", 1, "set_step,set_step,set_progress" },
	}
	for _, point in ipairs(points) do
		helpers.it("stops at " .. point[1] .. " and answers nobody", function()
			paused_inside(point[2], point[3], nil, function(state, _, verdicts)
				helpers.assert_eq(F.writes(state), point[4])
				helpers.assert_eq(F.live_timer(state, hide_delay()), nil)
				helpers.assert_eq(verdicts, {})
			end)
		end)
	end

	helpers.it("answers nobody when paused inside the immediate close", function()
		paused_inside("hide", 1, { timer_start_mode = refuse_hide() }, function(_, _, verdicts)
			helpers.assert_eq(verdicts, {})
		end)
	end)

	helpers.it("closes nothing at once when the pause is what refused the delay", function()
		local state_ref
		F.run({ timer_start_mode = refuse_hide(function() state_ref.paused = true end) },
			function(state, checker)
				state_ref = state
				local done, verdicts = F.completion()
				checker.check_and_install_deps(done)
				state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
				state.ui = {}
				finish(state)
				helpers.assert_eq(F.writes(state), "set_step,set_step,set_progress")
				helpers.assert_eq(verdicts, {})
			end)
	end)
end)

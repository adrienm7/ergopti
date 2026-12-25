--- tests/unit/ai/engine/ollama/deps/test_deps_checker_accessors.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Accessors
--- DESCRIPTION:
--- The readonly answers the menu and the runtime switch read, and the reset
--- that lets a failed bootstrap be retried.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local function hide_delay()
	return require("core.timing.engine.timings").sec("tooltip", "success_banner_autohide_ms")
end

--- Ends a run successfully with its window open, leaving the close pending.
local function close_pending(state, checker)
	checker.check_and_install_deps(nil)
	state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
	state.tasks[1]:complete(0)
	state.daemon_requests[1].on_settled(true)
end

helpers.describe("Ollama checker initial answers", function()
	helpers.it("is pending, idle and without failures before any check", function()
		F.run(nil, function(_, checker)
			helpers.assert_eq(checker.get_state(), "pending")
			helpers.assert_true(checker.is_pending())
			helpers.assert_eq(checker.is_ready(), false)
			helpers.assert_eq(checker.has_failed(), false)
			helpers.assert_eq(checker.is_missing(), false)
			helpers.assert_eq(checker.get_failure_message(), nil)
			helpers.assert_eq(checker.get_daemon_state(), "pending")
			helpers.assert_eq(checker.is_daemon_ready(), false)
			helpers.assert_eq(checker.has_daemon_failed(), false)
			helpers.assert_eq(checker.get_daemon_failure_message(), nil)
			helpers.assert_eq(checker.is_task_running(), false)
			helpers.assert_eq(checker.provisioning_idle(), true)
		end)
	end)
end)

helpers.describe("Ollama checker provisioning admission", function()
	helpers.it("is closed while the task runs", function()
		F.run(nil, function(_, checker)
			checker.check_and_install_deps(nil)
			helpers.assert_eq(checker.provisioning_idle(), false)
			helpers.assert_eq(checker.is_task_running(), true)
		end)
	end)

	helpers.it("is closed while the initial check waits", function()
		F.run(nil, function(_, checker)
			checker.schedule_initial_check()
			helpers.assert_eq(checker.provisioning_idle(), false)
		end)
	end)

	helpers.it("stays open while only a healthy window close waits", function()
		F.run(nil, function(state, checker)
			close_pending(state, checker)
			helpers.assert_true(F.live_timer(state, hide_delay()) ~= nil)
			helpers.assert_eq(checker.provisioning_idle(), true)
		end)
	end)

	helpers.it("is closed over a window close that refused to stop", function()
		F.run({ timer_stop_mode = function(timer)
			return timer.delay == hide_delay() and "false" or "true"
		end }, function(state, checker)
			close_pending(state, checker)
			state.paused = true
			state.owner.pause()
			helpers.assert_eq(checker.provisioning_idle(), false)
		end)
	end)

	helpers.it("is closed while the window close is still being acquired", function()
		local seen, checker_ref
		F.run({ timer_start_mode = function(timer)
			if timer.delay == hide_delay() then seen = checker_ref.provisioning_idle() end
			return "true"
		end }, function(state, checker)
			checker_ref = checker
			close_pending(state, checker)
			helpers.assert_eq(seen, false)
		end)
	end)
end)

helpers.describe("Ollama checker runtime presence", function()
	helpers.it("reports a resolved executable as available", function()
		F.run(nil, function(state, checker)
			helpers.assert_eq(checker.runtime_available(), true)
			state.resolve = { nil, "absent" }
			helpers.assert_eq(checker.runtime_available(), false)
		end)
	end)

	local reads = {
		{ name = "unread metadata as pending", { nil, nil, "pending" }, true },
		{ name = "a found runtime as settled", { F.RESOLVED_BIN, nil, "pending" }, false },
		{ name = "a settled absence as not pending", { nil, nil, "absent" }, false },
	}
	for _, case in ipairs(reads) do
		helpers.it("reports " .. case.name, function()
			F.run({ candidate = case[1] }, function(_, checker)
				helpers.assert_eq(checker.runtime_pending(), case[2])
			end)
		end)
	end
end)

helpers.describe("Ollama checker reset", function()
	helpers.it("returns a failed bootstrap to pending, keeping the daemon verdict", function()
		F.run(nil, function(state, checker)
			checker.check_and_install_deps(nil)
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(false)
			checker.check_and_install_deps(nil)
			state.tasks[2]:complete(1)
			helpers.assert_true(checker.has_failed())
			helpers.assert_eq(checker.reset_bootstrap_state(), true)
			helpers.assert_eq(checker.get_state(), "pending")
			helpers.assert_eq(checker.get_failure_message(), nil)
			helpers.assert_eq(checker.get_daemon_state(), "failed")
			helpers.assert_eq(checker.get_daemon_failure_message(), "ollama.daemon_fail")
			helpers.assert_true(F.logged(state, "info", "from 'failed' back to 'pending'"))
		end)
	end)

	helpers.it("leaves every other state alone", function()
		F.run(nil, function(state, checker)
			helpers.assert_eq(checker.reset_bootstrap_state(), false)
			checker.check_and_install_deps(nil)
			state.tasks[1]:complete(0)
			helpers.assert_eq(checker.reset_bootstrap_state(), false)
			helpers.assert_eq(checker.get_state(), "ready")
		end)
	end)

	helpers.it("is rejected while paused", function()
		F.run(nil, function(state, checker)
			checker.check_and_install_deps(nil)
			state.tasks[1]:complete(1)
			state.paused = true
			helpers.assert_eq(checker.reset_bootstrap_state(), false)
			helpers.assert_eq(checker.get_state(), "failed")
			helpers.assert_true(F.logged(state, "debug", "rejected by pause admission"))
		end)
	end)
end)

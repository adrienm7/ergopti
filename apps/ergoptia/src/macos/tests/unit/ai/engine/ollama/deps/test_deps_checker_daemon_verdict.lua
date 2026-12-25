--- tests/unit/ai/engine/ollama/deps/test_deps_checker_daemon_verdict.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Daemon Verdict
--- DESCRIPTION:
--- After a successful script the runtime is provisioned whatever the daemon
--- does. The daemon has its own verdict, is never started for another owner's
--- installation, and waits for the runtime metadata within a fixed budget.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

--- Ends a bootstrap with success and hands over with its caller's verdicts.
local function succeeded(options, body)
	F.run(options, function(state, checker)
		local done, verdicts = F.completion()
		helpers.assert_true(checker.check_and_install_deps(done))
		state.tasks[1]:complete(0)
		body(state, checker, verdicts)
	end)
end

helpers.describe("Ollama checker daemon acquisition", function()
	helpers.it("reports provisioning ready while the daemon is still starting", function()
		succeeded(nil, function(state, checker, verdicts)
			helpers.assert_eq(checker.get_state(), "ready")
			helpers.assert_true(checker.is_ready())
			helpers.assert_eq(checker.is_pending(), false)
			helpers.assert_eq(checker.is_missing(), false)
			helpers.assert_eq(checker.get_daemon_state(), "pending")
			helpers.assert_eq(checker.is_daemon_ready(), false)
			helpers.assert_eq(checker.has_daemon_failed(), false)
			helpers.assert_eq(verdicts, {})
			helpers.assert_eq(#state.daemon_requests, 1)
			helpers.assert_true(state.daemon_requests[1].is_authorized())
		end)
	end)

	helpers.it("reports the daemon ready and then answers its caller", function()
		succeeded(nil, function(state, checker, verdicts)
			state.daemon_requests[1].on_settled(true)
			helpers.assert_eq(checker.get_daemon_state(), "ready")
			helpers.assert_true(checker.is_daemon_ready())
			helpers.assert_eq(checker.get_daemon_failure_message(), nil)
			helpers.assert_eq(verdicts, { true })
			helpers.assert_true(F.logged(state, "success", "daemon readiness=true"))
			helpers.assert_eq(state.daemon_requests[1].is_authorized(), false)
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)

	local refusals = {
		{ name = "settles not ready", drive = function(request) request.on_settled(false) end },
		{ name = "settles with anything but true", drive = function(request) request.on_settled("yes") end },
		{ name = "refuses the request", daemon = function() return false end },
		{ name = "answers nothing to the request", daemon = function() return nil end },
		{ name = "raises on the request", daemon = function() error("no daemon") end },
	}
	for _, case in ipairs(refusals) do
		helpers.it("keeps the runtime ready when the daemon owner " .. case.name, function()
			succeeded({ daemon = case.daemon }, function(state, checker, verdicts)
				if case.drive then case.drive(state.daemon_requests[1]) end
				helpers.assert_eq(checker.get_state(), "ready")
				helpers.assert_eq(checker.get_failure_message(), nil)
				helpers.assert_eq(checker.get_daemon_state(), "failed")
				helpers.assert_true(checker.has_daemon_failed())
				helpers.assert_eq(checker.get_daemon_failure_message(), "ollama.daemon_fail")
				helpers.assert_eq(verdicts, { false })
				helpers.assert_true(F.logged(state, "error",
					"Ollama daemon start failed (exit=-1) — ollama.daemon_fail"))
				helpers.assert_eq(F.ui(state, "set_error")[1].args[1], "ollama.daemon_fail")
				helpers.assert_true(checker.check_and_install_deps(nil))
			end)
		end)
	end
end)

helpers.describe("Ollama checker daemon verdict across a pause and a next run", function()
	helpers.it("publishes no daemon verdict for a request refused while pausing", function()
		F.run(nil, function(state, checker)
			local done, verdicts = F.completion()
			state.daemon = function()
				state.paused = true
				return false
			end
			checker.check_and_install_deps(done)
			state.tasks[1]:complete(0)
			helpers.assert_eq(checker.get_daemon_state(), "pending")
			helpers.assert_eq(verdicts, {})
		end)
	end)

	for _, ready in ipairs({ true, false }) do
		helpers.it("ignores a daemon that settles " .. tostring(ready) .. " after a pause", function()
			succeeded(nil, function(state, checker, verdicts)
				state.paused = true
				state.daemon_requests[1].on_settled(ready)
				helpers.assert_eq(checker.get_daemon_state(), "pending")
				helpers.assert_eq(checker.get_daemon_failure_message(), nil)
				helpers.assert_eq(verdicts, {})
				helpers.assert_eq(F.writes(state), "")
			end)
		end)
	end

	helpers.it("clears the previous daemon failure and script failure on the next success", function()
		F.run(nil, function(state, checker)
			checker.check_and_install_deps(nil)
			state.tasks[1]:complete(0)
			state.daemon_requests[1].on_settled(false)
			checker.check_and_install_deps(nil)
			state.tasks[2]:complete(1, "", "broke\n")
			checker.check_and_install_deps(nil)
			state.tasks[3]:complete(0)
			helpers.assert_eq(checker.get_state(), "ready")
			helpers.assert_eq(checker.get_failure_message(), nil)
			helpers.assert_eq(checker.get_daemon_state(), "pending")
			helpers.assert_eq(checker.get_daemon_failure_message(), nil)
		end)
	end)

	for _, source in ipairs({ "app", "user_app", "homebrew", "managed", "path" }) do
		helpers.it("never starts a daemon for another owner's " .. source .. " installation", function()
			succeeded({ resolve = { F.RESOLVED_BIN, nil, source } }, function(state, checker, verdicts)
				helpers.assert_eq(#state.daemon_requests, 0)
				helpers.assert_eq(checker.get_state(), "ready")
				helpers.assert_eq(checker.get_daemon_state(), "pending")
				helpers.assert_eq(verdicts, { true })
				helpers.assert_true(F.logged(state, "success", "daemon readiness=false"))
				helpers.assert_true(checker.check_and_install_deps(nil))
			end)
		end)
	end
end)

helpers.describe("Ollama checker runtime metadata wait", function()
	local pending = { nil, nil, "pending" }

	local function poll_delay()
		return require("core.timing.engine.timings").sec("llm", "ollama_runtime_metadata_poll_ms")
	end

	local function budget()
		return require("ai.engine.bootstrap.retry_generated").admission_seconds
	end

	helpers.it("reads again after the poll delay and starts the daemon once read", function()
		succeeded({ candidate = pending }, function(state)
			helpers.assert_eq(#state.daemon_requests, 0)
			local timer = F.live_timer(state, poll_delay())
			helpers.assert_true(timer ~= nil)
			state.candidate = { F.RESOLVED_BIN, {} }
			timer:fire()
			helpers.assert_eq(state.candidate_reads, 2)
			helpers.assert_eq(#state.daemon_requests, 1)
		end)
	end)

	helpers.it("starts the daemon owner when the metadata read raises", function()
		succeeded({ candidate_hook = function() error("metadata broke") end }, function(state)
			helpers.assert_eq(#state.daemon_requests, 1)
		end)
	end)

	helpers.it("waits until the budget is spent, then fails the daemon only", function()
		succeeded({ candidate = pending }, function(state, checker, verdicts)
			state.now = budget() - 1
			F.live_timer(state, poll_delay()):fire()
			helpers.assert_eq(checker.get_daemon_state(), "pending")
			state.now = budget()
			F.live_timer(state, poll_delay()):fire()
			helpers.assert_eq(checker.get_daemon_state(), "failed")
			helpers.assert_eq(checker.get_daemon_failure_message(), "ollama.daemon_fail")
			helpers.assert_eq(checker.get_state(), "ready")
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(#state.daemon_requests, 0)
			helpers.assert_true(F.logged(state, "error",
				"still pending after " .. budget() .. " s; daemon not started"))
		end)
	end)

	helpers.it("fails the daemon when the next read cannot be scheduled", function()
		local refuse = function(timer)
			return timer.delay == require("core.timing.engine.timings")
				.sec("llm", "ollama_runtime_metadata_poll_ms") and "false" or "true"
		end
		succeeded({ candidate = pending, timer_start_mode = refuse }, function(state, checker, verdicts)
			helpers.assert_eq(checker.get_daemon_state(), "failed")
			helpers.assert_eq(checker.get_daemon_failure_message(), "ollama.daemon_fail")
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(#state.daemon_requests, 0)
		end)
	end)

	helpers.it("reads nothing more once paused", function()
		succeeded({ candidate = pending }, function(state)
			local timer = F.live_timer(state, poll_delay())
			state.paused = true
			timer:fire()
			helpers.assert_eq(state.candidate_reads, 1)
		end)
	end)
end)

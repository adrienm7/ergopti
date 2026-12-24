--- tests/unit/ai/engine/ollama/deps/test_deps_checker_journal.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Journal
--- DESCRIPTION:
--- A field report is read from the log alone. Each decision of the checker is
--- recorded at its level, under the checker's tag, with the facts that decided
--- it, and every owner it asks to act is named so a refusal can be traced.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama_deps_fixture")

local SCRIPT = F.DRIVER .. "/ai/engine/ensure-ollama-deps.sh"
local LIFECYCLE = "core.process.adapters.task_lifecycle"

local function sec(section, key)
	return require("core.timing.engine.timings").sec(section, key)
end

local function wrote(state, level, message, tag)
	helpers.assert_true(F.wrote(state, level, message, tag), level .. " line missing: " .. message)
end

local function pause(state)
	state.epoch = state.epoch + 1
	state.paused = true
	return state.owner.pause()
end

local function running(options, body)
	F.run(options, function(state, checker)
		checker.check_and_install_deps(nil)
		body(state, checker, state.tasks[1])
	end)
end

helpers.describe("Ollama checker journal of admission", function()
	helpers.it("registers its pause owner under one fixed name", function()
		F.run(nil, function(state)
			helpers.assert_eq(state.owner_name, "ollama_dependency_bootstrap")
		end)
	end)

	helpers.it("names each rejection a pause causes", function()
		F.run(nil, function(state, checker)
			state.paused = true
			checker.schedule_initial_check()
			checker.check_and_install_deps(nil)
			checker.reset_bootstrap_state()
			wrote(state, "debug", "Ollama initial bootstrap rejected by pause admission.")
			wrote(state, "debug", "Ollama dependency bootstrap rejected by pause admission.")
			wrote(state, "debug", "reset_bootstrap_state(): rejected by pause admission.")
		end)
	end)

	helpers.it("records the start, the executable found and each queued caller", function()
		running(nil, function(state, checker)
			checker.check_and_install_deps(function() end)
			checker.reset_bootstrap_state()
			wrote(state, "start", "Bootstrapping Ollama backend…")
			wrote(state, "info", "Ollama executable found (native_managed): " .. F.RESOLVED_BIN)
			wrote(state, "debug", "Ollama bootstrap already running; queued on_complete callback (1 total).")
			wrote(state, "debug", "reset_bootstrap_state(): a bootstrap task is already running — ignoring.")
		end)
	end)

	helpers.it("records a held intent and a stale task", function()
		F.run(nil, function(state, checker)
			checker.schedule_initial_check()
			checker.check_and_install_deps(nil)
			wrote(state, "debug", "Ollama dependency bootstrap intent acquisition refused.")
		end)
		running(nil, function(state, checker)
			F.live_timer(state, sec("llm", "dependency_bootstrap_timeout_ms")):fire()
			checker.check_and_install_deps(nil)
			wrote(state, "debug", "Stale Ollama dependency task cannot accept another caller.")
			wrote(state, "error", string.format(
				"Ollama dependency bootstrap timed out after %.1f seconds; terminating the exact child.",
				sec("llm", "dependency_bootstrap_timeout_ms")))
			wrote(state, "debug",
				"Ollama dependency bootstrap timeout termination accepted; awaiting exact completion.")
		end)
	end)

	helpers.it("records why a preflight stopped", function()
		F.run({ missing_files = { [SCRIPT] = true } }, function(state, checker)
			checker.check_and_install_deps(nil)
			wrote(state, "error",
				"The ensure-ollama-deps.sh script is absent at " .. SCRIPT .. " — bootstrap aborted.")
		end)
		running({ wrapper = false }, function(state)
			wrote(state, "error", "Failed to publish the Ollama process-group wrapper: disk refused.")
		end)
		F.run({ keep_root = true, missing_files = {} }, function(state, checker)
			local stat = hs.fs.attributes
			hs.fs.attributes = function() return nil end
			checker.check_and_install_deps(nil)
			hs.fs.attributes = stat
			wrote(state, "error", "Cannot locate the project root from deps_checker.lua — bootstrap aborted.")
		end)
	end)

	helpers.it("records an absent runtime and a reset after a failure", function()
		running({ resolve = { nil, "no runtime" } }, function(state)
			helpers.assert_true(F.logged(state, "warn",
				"own Ollama is not installed (no runtime); nothing is downloaded without the offer."))
			wrote(state, "success", "Ollama bootstrap settled without an install (not installed).")
		end)
		running(nil, function(state, checker, task)
			task:complete(1)
			checker.reset_bootstrap_state()
			wrote(state, "info",
				"Resetting Ollama bootstrap state from 'failed' back to 'pending' — retry now possible.")
		end)
	end)
end)

helpers.describe("Ollama checker journal of a run", function()
	helpers.it("records script lines, markers and the daemon's readiness", function()
		running(nil, function(state, _, task)
			task:chunk("OLLAMA_INSTALLING\nfetching\n", "")
			task:complete(0)
			state.daemon_requests[1].on_settled(true)
			wrote(state, "info", "[script] fetching")
			wrote(state, "info", "Progress marker 'OLLAMA_INSTALLING' observed — updating UI.")
			wrote(state, "success", "Ollama binary provisioned; daemon readiness=true.")
		end)
	end)

	helpers.it("records the evidence and the cause of a failure", function()
		running(nil, function(state, _, task)
			local evidence = "OLLAMA_INSTALL_FAILURE phase=download reason=connect\n"
			task:complete(137, "", evidence)
			wrote(state, "error", "Ollama bootstrap ended with exit=137 (signal SIGKILL, path=python_pty); "
				.. string.format("output received: streamed stdout=0 stderr=0 bytes, final stdout=0 stderr=%d bytes; ",
					#evidence)
				.. "last 1 line(s): " .. evidence:sub(1, -2))
			wrote(state, "error",
				"Ollama install failed with class network (network fact nil): phase=download reason=connect.")
			wrote(state, "error", "Ollama bootstrap failed (exit=137) — ollama.install_error.network")
		end)
	end)

	helpers.it("records a fact it cannot classify under its own tag", function()
		running(nil, function(state, _, task)
			local protocol = package.loaded["core.network.engine.managed_http_protocol"]
			package.loaded["core.network.engine.managed_http_protocol"] = {
				fact_receipt = function() error("contract broken") end,
			}
			task:complete(1, "", "OLLAMA_INSTALL_NETWORK native:offline\n")
			package.loaded["core.network.engine.managed_http_protocol"] = protocol
			helpers.assert_true(F.logged(state, "error", "could not be classified"))
			for _, line in ipairs(state.logs) do
				if line.message:find("could not be classified", 1, true) then
					helpers.assert_eq(line.tag, "ollama_deps")
				end
			end
		end)
	end)
end)

helpers.describe("Ollama checker journal of what a run left behind", function()
	helpers.it("records a daemon it could not start and metadata that never arrived", function()
		running({ candidate = { nil, nil, "pending" } }, function(state, _, task)
			task:complete(0)
			local budget = require("ai.engine.bootstrap.retry_generated").admission_seconds
			state.now = budget + 1
			F.live_timer(state, sec("llm", "ollama_runtime_metadata_poll_ms")):fire()
			wrote(state, "error", "Owned Ollama runtime metadata still pending after "
				.. math.floor(budget) .. " s; daemon not started.")
			wrote(state, "error", "Ollama daemon start failed (exit=-1) — ollama.daemon_fail")
		end)
	end)

	helpers.it("records each window it leaves to another operation", function()
		running(nil, function(state, _, task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			task:complete(0)
			state.daemon_requests[1].on_settled(true)
			state.ui_session = 99
			F.live_timer(state, sec("tooltip", "success_banner_autohide_ms")):fire()
			wrote(state, "debug", "Auto-hide skipped — the progress window now belongs to another operation.")
		end)
		local state_ref
		running({ timer_start_mode = function(timer)
			if timer.delay ~= sec("tooltip", "success_banner_autohide_ms") then return "true" end
			state_ref.ui_session = 99
			return "false"
		end }, function(state, _, task)
			state_ref = state
			task:chunk("OLLAMA_INSTALLING\n", "")
			task:complete(0)
			state.daemon_requests[1].on_settled(true)
			wrote(state, "debug",
				"Immediate hide skipped: the progress window now belongs to another operation.")
			helpers.assert_true(F.logged(state, "error", "Ollama bootstrap auto-hide timer acquisition refused:"))
		end)
	end)

	helpers.it("records a retained native bootstrap", function()
		F.run(nil, function(state, checker)
			state.managed_prepare = function()
				return { executable = "/fixture/guardian", arguments = {},
					rollback = function() return true end, bind_input = function() return true end,
					mark_start_attempted = function() return true end, settle = function() return false end },
					true, { is_current = function() return true end,
						bind_environment = function() return true end }
			end
			checker.install_native_for_selection("decision", F.RESOLVED_BIN, "native_managed",
				F.NATIVE_DIR, "/models")
			state.tasks[1]:complete(0)
			wrote(state, "error",
				"Native Ollama bootstrap retained: physical receipt or cleanup remains unsettled.")
		end)
	end)
end)

helpers.describe("Ollama checker names of its timers", function()
	for _, case in ipairs({
		{ name = "the initial delay", label = "Ollama initial bootstrap",
			delay = function() return 0 end,
			act = function(_, checker) checker.schedule_initial_check() end },
		{ name = "the deadline", label = "Ollama dependency bootstrap deadline",
			delay = function() return sec("llm", "dependency_bootstrap_timeout_ms") end,
			act = function(_, checker) checker.check_and_install_deps(nil) end },
		{ name = "the metadata wait", label = "Ollama runtime metadata wait",
			delay = function() return sec("llm", "ollama_runtime_metadata_poll_ms") end,
			act = function(state, checker)
				state.candidate = { nil, nil, "pending" }
				checker.check_and_install_deps(nil)
				state.tasks[1]:complete(0)
			end },
	}) do
		helpers.it("names " .. case.name .. " when it cannot be armed", function()
			F.run({ timer_start_mode = function(timer)
				return timer.delay == case.delay() and "false" or "true"
			end }, function(state, checker)
				case.act(state, checker)
				helpers.assert_true(F.logged(state, "error", case.label .. " timer acquisition refused:"))
			end)
		end)
	end

	for _, case in ipairs({
		{ label = "Ollama initial bootstrap", delay = function() return 0 end,
			arrange = function(_, checker) checker.schedule_initial_check() end },
		{ label = "Ollama dependency bootstrap deadline",
			delay = function() return sec("llm", "dependency_bootstrap_timeout_ms") end,
			arrange = function(_, checker) checker.check_and_install_deps(nil) end },
		{ label = "Ollama bootstrap auto-hide",
			delay = function() return sec("tooltip", "success_banner_autohide_ms") end,
			arrange = function(state, checker)
				checker.check_and_install_deps(nil)
				state.tasks[1]:chunk("OLLAMA_INSTALLING\n", "")
				state.tasks[1]:complete(0)
				state.daemon_requests[1].on_settled(true)
			end },
	}) do
		helpers.it("names a refused stop of " .. case.label, function()
			F.run({ timer_stop_mode = function(timer)
				return timer.delay == case.delay() and "false" or "true"
			end }, function(state, checker)
				case.arrange(state, checker)
				pause(state)
				helpers.assert_true(F.logged(state, "error",
					case.label .. " timer cancellation refused; exact handle retained"))
			end)
		end)
	end

	helpers.it("names a close cancelled while it was still being armed", function()
		local state_ref
		running({ timer_start_mode = function(timer)
			if timer.delay == sec("tooltip", "success_banner_autohide_ms") then pause(state_ref) end
			return "true"
		end }, function(state, _, task)
			state_ref = state
			task:chunk("OLLAMA_INSTALLING\n", "")
			task:complete(0)
			state.daemon_requests[1].on_settled(true)
			wrote(state, "debug",
				"Ollama bootstrap auto-hide timer cancellation joined an in-flight acquisition.")
		end)
	end)
end)

helpers.describe("Ollama checker names of its task", function()
	local function lifecycle(state, message)
		wrote(state, "error", message, LIFECYCLE)
	end

	helpers.it("names a task that cannot be created or started", function()
		running({ task_refused = true }, function(state)
			lifecycle(state, "Ollama bootstrap task creation returned nil.")
		end)
		running({ start_result = false, terminate_result = false }, function(state)
			lifecycle(state, "Ollama bootstrap task start was refused.")
			lifecycle(state, "Ollama bootstrap start rollback task termination was refused.")
		end)
	end)

	helpers.it("names the owner of a refused termination on a pause", function()
		running({ terminate_result = false }, function(state)
			pause(state)
			lifecycle(state, "Ollama dependency bootstrap task termination was refused.")
		end)
	end)

	helpers.it("names the owner of a refused termination at the deadline", function()
		running({ terminate_result = false }, function(state)
			F.live_timer(state, sec("llm", "dependency_bootstrap_timeout_ms")):fire()
			lifecycle(state, "Ollama dependency bootstrap timeout task termination was refused.")
		end)
	end)

	helpers.it("names the owner of a refused termination when held output is revoked", function()
		F.run({ terminate_result = false }, function(state, checker)
			state.start_hook = function(task) task:chunk("OLLAMA_INSTALLING\n", "") end
			state.hooks.show = function() state.paused = true end
			checker.check_and_install_deps(nil)
			lifecycle(state, "Ollama bootstrap stream rollback task termination was refused.")
		end)
	end)

	helpers.it("names the owner of a refused termination at commit", function()
		F.run({ terminate_result = false }, function(state, checker)
			local queries = 0
			state.managed_prepare = function()
				return { executable = "/fixture/guardian", arguments = {},
					rollback = function() return true end, bind_input = function() return true end,
					mark_start_attempted = function() return true end, settle = function() return true end },
					true, { is_current = function() queries = queries + 1; return queries < 10 end,
						bind_environment = function() return true end }
			end
			checker.install_native_for_selection("decision", F.RESOLVED_BIN, "native_managed",
				F.NATIVE_DIR, "/models")
			lifecycle(state, "Ollama bootstrap commit rollback task termination was refused.")
		end)
	end)

	helpers.it("names itself to the pause owner that reports a refused quiescence", function()
		running(nil, function(state)
			pause(state)
			helpers.assert_true(F.wrote(state, "error", "Ollama dependency bootstrap quiescence refused: false.",
				"llm.dependency_bootstrap_pause_owner"))
		end)
	end)
end)

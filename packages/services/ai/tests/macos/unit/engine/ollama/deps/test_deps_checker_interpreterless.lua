--- tests/unit/ai/engine/ollama/deps/test_deps_checker_interpreterless.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Without An Interpreter
--- DESCRIPTION:
--- How the script is launched: under a Python process-group wrapper, or, on a
--- Mac without Python, under the signed native guardian with an explicit
--- environment.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local SCRIPT = F.DRIVER .. "/ai/engine/ensure-ollama-deps.sh"

local function new_pty(rollback)
	local pty = { executable = "/fixture/guardian", arguments = { "--run" }, rollbacks = 0 }
	pty.rollback = function() pty.rollbacks = pty.rollbacks + 1; return rollback.ok ~= false end
	pty.bind_input = function() return true end
	pty.mark_start_attempted = function() return true end
	pty.settle = function() return true end
	return pty
end

local function without_python(options, body)
	F.run({ python = false, native_arch = options.arch }, function(state, checker)
		local rollback = { ok = options.rollback }
		local pty = new_pty(rollback)
		state.native_pty_prepare = function() return pty, options.prepared ~= false end
		body(state, checker, pty, rollback)
	end)
end

helpers.describe("Ollama checker launch", function()
	helpers.it("runs the script under the Python wrapper with the resolved paths", function()
		F.run(nil, function(state, checker)
			helpers.assert_true(checker.check_and_install_deps(nil))
			local task = state.tasks[1]
			helpers.assert_true(F.logged(state, "start", "Bootstrapping Ollama backend"))
			helpers.assert_eq(state.wrapper_label, "Ollama dependency")
			helpers.assert_eq(task.executable, F.PYTHON)
			helpers.assert_eq(task.args,
				{ "-u", F.WRAPPER, "/bin/bash", SCRIPT, F.RESOLVED_BIN, "", F.PYTHON })
			helpers.assert_eq(task.starts, 1)
			helpers.assert_eq(state.curl_label, nil, "no download, so no downloader check")
			helpers.assert_true(F.logged(state, "info",
				"Ollama executable found (native_managed): " .. F.RESOLVED_BIN))
			task:complete(0)
			helpers.assert_eq(state.wrappers_removed, { F.WRAPPER })
		end)
	end)

	helpers.it("fails when the wrapper cannot be published", function()
		F.run({ wrapper = false }, function(state, checker)
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), false)
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_task_create_failed")
			helpers.assert_true(F.logged(state, "error", "process-group wrapper: disk refused"))
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(#state.tasks, 0)
		end)
	end)

	helpers.it("removes the wrapper when a pause arrives while publishing it", function()
		F.run(nil, function(state, checker)
			state.wrapper_hook = function() state.paused = true end
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), false)
			helpers.assert_eq(state.wrappers_removed, { F.WRAPPER })
			helpers.assert_eq(#state.tasks, 0)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(checker.get_state(), "pending")
			state.paused, state.wrapper_hook = false, nil
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)

	helpers.it("removes the wrapper and fails when no task can be created", function()
		F.run({ task_refused = true }, function(state, checker)
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), false)
			helpers.assert_eq(state.wrappers_removed, { F.WRAPPER })
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_task_create_failed")
			helpers.assert_eq(verdicts, { false })
			helpers.assert_true(checker.provisioning_idle())
		end)
	end)
end)

helpers.describe("Ollama checker launch under the native guardian", function()
	helpers.it("hands the guardian the script, its environment and its deadline", function()
		without_python({ arch = "arm64" }, function(state, checker, pty)
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_eq(state.pty_prepare[1], SCRIPT)
			helpers.assert_eq(state.pty_prepare[2], {
				{ "PROJECT_ROOT", F.DRIVER },
				{ "ERGOPTI_NATIVE_ARCH", "arm64" },
				{ "ERGOPTI_NATIVE_PYTHONS", "/fixture/py-a:/fixture/py-b" },
				{ "ERGOPTI_BOOTSTRAP_OLLAMA_RESOLVED_BIN", F.RESOLVED_BIN },
				{ "ERGOPTI_BOOTSTRAP_OLLAMA_INSTALL_DIR", "" },
				{ "ERGOPTI_BOOTSTRAP_PYTHON", "" },
			})
			helpers.assert_eq(state.pty_prepare[3],
				require("core.timing.engine.timings").sec("llm", "dependency_bootstrap_timeout_ms") * 1000)
			helpers.assert_eq(state.wrapper_label, nil)
			helpers.assert_eq(state.tasks[1].executable, "/fixture/guardian")
			helpers.assert_eq(state.tasks[1].args, { "--run" })
			helpers.assert_eq(pty.rollbacks, 0)
			state.tasks[1]:complete(1)
			helpers.assert_true(F.logged(state, "error", "path=native_pty)"))
		end)
	end)

	helpers.it("sends an empty architecture when none is known", function()
		without_python({}, function(state, checker)
			checker.check_and_install_deps(nil)
			helpers.assert_eq(state.pty_prepare[2][2], { "ERGOPTI_NATIVE_ARCH", "" })
		end)
	end)

	helpers.it("rolls back a refused guardian preparation", function()
		without_python({ prepared = false }, function(state, checker, pty)
			helpers.assert_eq(checker.check_and_install_deps(nil), false)
			helpers.assert_eq(pty.rollbacks, 1)
			helpers.assert_eq(#state.tasks, 0)
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_failed")
			helpers.assert_true(checker.provisioning_idle())
		end)
	end)

	helpers.it("settles a retained guardian before preparing the next one", function()
		without_python({ prepared = false, rollback = false }, function(state, checker, pty, rollback)
			checker.check_and_install_deps(nil)
			state.pty_prepare = nil
			helpers.assert_eq(checker.check_and_install_deps(nil), false)
			helpers.assert_eq(state.pty_prepare, nil)
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_failed")
			helpers.assert_eq(pty.rollbacks, 2)
			rollback.ok = true
			local nxt = new_pty({})
			state.native_pty_prepare = function() return nxt, true end
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_eq(pty.rollbacks, 3)
			state.tasks[1]:complete(0)
			helpers.assert_true(checker.provisioning_idle())
		end)
	end)

	helpers.it("retains a guardian it cannot roll back after a pause", function()
		without_python({ rollback = false }, function(state, checker, pty)
			state.native_pty_prepare = function()
				state.paused = true
				return pty, true
			end
			helpers.assert_eq(checker.check_and_install_deps(nil), false)
			helpers.assert_eq(pty.rollbacks, 1)
			helpers.assert_eq(checker.provisioning_idle(), false)
		end)
	end)
end)

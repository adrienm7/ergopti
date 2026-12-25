--- tests/unit/ai/engine/ollama/deps/test_deps_checker_failure_causes.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Failure Causes
--- DESCRIPTION:
--- Which words a failed bootstrap shows: the install evidence the script
--- printed, a developer app's missing catalogue, a closed exit code, a signal,
--- or the script's own last line, cut to a bounded tail.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

--- Ends one bootstrap with `code` and returns the message it publishes.
--- @param code integer|nil Exit status.
--- @param stderr string|nil Final stderr.
--- @param options table|nil Fixture state.
--- @return string message
--- @return table state
local function failure(code, stderr, options)
	local message, captured
	F.run(options, function(state, checker)
		package.loaded["core.i18n.engine.i18n"].format = function(key, value)
			return key .. "(" .. tostring(value) .. ")"
		end
		helpers.assert_true(checker.check_and_install_deps(nil))
		state.tasks[1].done(code, "", stderr or "")
		helpers.assert_eq(checker.get_state(), "failed")
		message, captured = checker.get_failure_message(), state
	end)
	return message, captured
end

helpers.describe("Ollama checker named failure causes", function()
	local MISSING = "OLLAMA_MANAGED_CATALOGUE_MISSING\n"
	local causes = {
		{ name = "a developer app missing its catalogue", code = 78, output = "stage\n" .. MISSING,
			developer = true, key = "ollama.error_dev_catalogue_missing" },
		{ name = "a developer app refusing the runtime for another reason", code = 78,
			output = "catalogue: " .. MISSING, developer = true, key = "ollama.error_runtime_refused" },
		{ name = "a developer app's refused installer request", code = 64, output = MISSING,
			developer = true, key = "ollama.error_installer_refused" },
		{ name = "a built app printing the missing-catalogue line", code = 78, output = MISSING,
			developer = false, key = "ollama.error_runtime_refused" },
		{ name = "install evidence, ahead of the exit code", code = 78,
			output = "OLLAMA_INSTALL_FAILURE phase=install reason=install_disk_full\n" .. MISSING,
			developer = true, key = "ollama.install_error.disk_full" },
		{ name = "install evidence, ahead of the signal", code = 137,
			output = "OLLAMA_INSTALL_FAILURE phase=download reason=connect\n",
			key = "ollama.install_error.network" },
		{ name = "a signal, ahead of the last line", code = 143, output = "half way\n",
			key = "ollama.error_killed(SIGTERM)" },
		{ name = "a silent ordinary exit", code = 1, output = "", key = "download_window.error_unknown" },
		{ name = "an exit whose only output is progress", code = 1,
			output = "OLLAMA_DOWNLOAD_PROGRESS 4\nOLLAMA_DOWNLOAD_PROGRESS 5\n",
			key = "download_window.error_unknown" },
	}
	for _, case in ipairs(causes) do
		helpers.it("shows the words for " .. case.name, function()
			local message = failure(case.code, case.output, { developer = case.developer == true })
			helpers.assert_eq(message, case.key)
		end)
	end

	helpers.it("forgets the previous run's install evidence and network fact", function()
		F.run(nil, function(state, checker)
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[1]:complete(1, "",
				"OLLAMA_INSTALL_FAILURE phase=download reason=connect\nOLLAMA_INSTALL_NETWORK native:offline\n")
			state.logs = {}
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[2]:complete(1, "", "plain cause\n")
			helpers.assert_eq(checker.get_failure_message(), "plain cause")
			helpers.assert_true(F.logged(state, "error", "exit=1 (no signal"))
		end)
	end)

	helpers.it("logs a status the task could not report as -1", function()
		local _, state = failure(nil, "cause\n")
		helpers.assert_true(F.logged(state, "error", "exit=-1 (no signal"))
		helpers.assert_true(F.logged(state, "error", "bootstrap failed (exit=-1)"))
	end)
end)

helpers.describe("Ollama checker script tail", function()
	local tails = {
		{ name = "shows the last line only", output = "first\nsecond\n", want = "second" },
		{ name = "skips trailing progress lines", output = "no space\nOLLAMA_DOWNLOAD_PROGRESS 12\n",
			want = "no space" },
		{ name = "drops the blank left by a removed progress line",
			output = "stopped \nOLLAMA_DOWNLOAD_PROGRESS 12\n", want = "stopped" },
		{ name = "removes a marker word the line carried", output = "stopped at OLLAMA_STARTING\n",
			want = "stopped at " },
		{ name = "keeps a line of exactly 280 characters whole", output = string.rep("a", 280) .. "\n",
			want = string.rep("a", 280) },
		{ name = "keeps the last 280 characters of a longer line",
			output = "b" .. string.rep("a", 280) .. "\n", want = string.rep("a", 280) },
		{ name = "drops a line the cut left incomplete",
			output = string.rep("a", 300) .. "\nOLLAMA_DOWNLOAD_PROGRESS 5\n",
			want = "download_window.error_unknown" },
	}
	for _, case in ipairs(tails) do
		helpers.it(case.name, function()
			helpers.assert_eq((failure(1, case.output)), case.want)
		end)
	end
end)

helpers.describe("Ollama checker failure log", function()
	local EVIDENCE = "OLLAMA_INSTALL_FAILURE phase=download reason=connect\n"
	local OFFLINE = "OLLAMA_INSTALL_NETWORK native:offline\n"

	helpers.it("records a missing network as information, not as a fault", function()
		local _, state = failure(1, EVIDENCE .. OFFLINE)
		helpers.assert_true(F.logged(state, "info", "Ollama bootstrap ended with exit=1"))
		helpers.assert_true(F.logged(state, "info",
			"install failed with class network (network fact native:offline): phase=download reason=connect."))
		helpers.assert_true(F.logged(state, "info",
			"Ollama bootstrap failed (exit=1) — ollama.install_error.network"))
		for _, line in ipairs(state.logs) do
			helpers.assert_true(line.level ~= "error", line.message)
		end
	end)

	helpers.it("records an install failure with a network as an error", function()
		local _, state = failure(1, EVIDENCE)
		helpers.assert_true(F.logged(state, "error", "Ollama bootstrap ended with exit=1"))
		helpers.assert_true(F.logged(state, "error", "class network (network fact nil)"))
		helpers.assert_true(F.logged(state, "error", "Ollama bootstrap failed (exit=1)"))
	end)

	helpers.it("keeps a failure without install evidence an error even offline", function()
		local _, state = failure(64, OFFLINE)
		helpers.assert_true(F.logged(state, "info", "Ollama bootstrap ended with exit=64"))
		helpers.assert_true(F.logged(state, "error", "Ollama bootstrap failed (exit=64)"))
	end)

	helpers.it("folds a multi-line cause into one log line", function()
		F.run(nil, function(state, checker)
			package.loaded["core.i18n.engine.i18n"].get = function(key) return key .. "\nmore" end
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.tasks[1]:complete(64)
			helpers.assert_true(F.logged(state, "error", "ollama.error_installer_refused | more"))
		end)
	end)

	helpers.it("counts the bytes of each stream while running and at the end", function()
		F.run(nil, function(state, checker)
			helpers.assert_true(checker.check_and_install_deps(nil))
			local task = state.tasks[1]
			task:chunk("abc\n", "de\n")
			task:chunk("f\n", "")
			task:complete(1, "ghijk\n", "lmnopqr\n")
			helpers.assert_true(F.logged(state, "error",
				"path=python_pty); output received: streamed stdout=6 stderr=3 bytes, final stdout=6 stderr=8 bytes"))
		end)
	end)

	helpers.it("leaves protocol markers out of the logged output lines", function()
		local _, state = failure(1, "OLLAMA_STARTING\nlast words\n")
		helpers.assert_true(F.logged(state, "error", "last 1 line(s): last words"))
	end)

	helpers.it("lists the last twelve output lines, oldest first", function()
		local lines = {}
		for index = 1, 14 do lines[index] = "line" .. index end
		local _, state = failure(1, table.concat(lines, "\n") .. "\n")
		helpers.assert_true(F.logged(state, "error",
			"last 12 line(s): " .. table.concat(lines, " | ", 3, 14)))
		helpers.assert_eq(F.logged(state, "error", "line2 |"), false)
	end)
end)

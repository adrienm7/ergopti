--- tests/unit/core/process/test_shell_runner_reveal.lua

--- ==============================================================================
--- MODULE: ShellRunner.reveal
--- DESCRIPTION:
--- The field report's « Afficher dans le Finder » selects the run's report.json
--- (maintainer, 2026-12-21): ShellRunner.reveal runs `open -R` on the file's
--- absolute path as one argv entry and reports the outcome to its caller; a
--- relative path is refused and the caller is told so.
--- ==============================================================================

local helpers = require("tests.helpers")
local ShellRunner = require("core.process.adapters.shell_runner")

--- Runs body with ShellRunner.run recording its calls and answering ok.
--- @param ok boolean The answer of the recorded run.
--- @param body function fn(calls)
local function with_run(ok, body)
	local real = ShellRunner.run
	local calls = {}
	ShellRunner.run = function(executable, args, on_done)
		calls[#calls + 1] = { executable = executable, args = args }
		on_done(ok)
		return true
	end
	local passed, err = pcall(body, calls)
	ShellRunner.run = real
	if not passed then error(err, 0) end
end

helpers.describe("ShellRunner.reveal: a file selected in the Finder", function()
	helpers.it("runs open -R on the file and reports its outcome", function()
		for _, ok in ipairs({ true, false }) do
			with_run(ok, function(calls)
				local answers = {}
				ShellRunner.reveal("/tmp/fr/results/app-1/report.json", function(done) answers[#answers + 1] = done end)
				helpers.assert_eq(calls, { { executable = "/usr/bin/open", args = { "-R", "/tmp/fr/results/app-1/report.json" } } })
				helpers.assert_eq(answers, { ok })
			end)
		end
	end)

	helpers.it("refuses a path that is not absolute and tells its caller", function()
		with_run(true, function(calls)
			local answers = {}
			local started = ShellRunner.reveal("report.json", function(done) answers[#answers + 1] = done end)
			helpers.assert_eq(started, false)
			helpers.assert_eq(#calls, 0, "nothing runs")
			helpers.assert_eq(answers, { false })
		end)
	end)
end)

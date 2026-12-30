--- tests/unit/core/process/contract/test_shell_runner_synchronous.lua

--- ==============================================================================
--- MODULE: Synchronous Shell Answers
--- DESCRIPTION:
--- What a synchronous command answers and logs: its output, its exit, its duration
--- on each kind of clock, and each refusal in its exact words.
---
--- WHY:
--- A caller that takes a cut command or a failed one for a success stores half a
--- result. The line in the log is the only sign the user can send.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.shell_runner_world")

local boom = World.boom

--- Runs a body while the wall clock gives one more second at each reading.
local function with_wall_clock(body)
	local time, seconds = os.time, 100
	os.time = function() seconds = seconds + 1; return seconds end
	local ok, err = xpcall(body, debug.traceback)
	os.time = time
	if not ok then error(err, 0) end
end

helpers.describe("shell runner: a synchronous command", function()
	helpers.it("gives its output and one line with its exit and its duration", function()
		World.with(function(runner, f)
			f.execute = function() f.now = f.now + 5e6; return "out\n", true, "exit", 0 end
			helpers.assert_eq(runner.exec("/bin/mkdir -p /x"), "out\n")
			helpers.assert_eq(f.command, "/bin/mkdir -p /x")
			helpers.assert_eq(f.phases, { { "process.mkdir", 5.0 } })
			helpers.assert_eq(f.log(), { "debug Process 'mkdir' exited (status=0, 5 ms, 0 similar run(s) since the last line)." })
			f.execute = function() return nil, nil, "exit", 1 end
			helpers.assert_eq(runner.exec("/bin/ls"), "")
		end)
	end)

	helpers.it("takes the wall clock when the fine one gives no finite number", function()
		for _, clock in ipairs({ boom, function() end, function() return "text" end, function() return 0 / 0 end, function() return math.huge end }) do
			World.with(function(runner, f)
				_G.hs.timer.absoluteTime = clock
				f.execute = function() return "", true, "exit", 0 end
				with_wall_clock(function() runner.exec("ls") end)
				helpers.assert_eq(f.phases, { { "process.ls", 1000 } })
			end)
		end
	end)

	helpers.it("is refused before the shell when it is empty or cut by a NUL", function()
		World.with(function(runner, f)
			local empty, cut = "command must be a non-empty string", "command contains NUL, which /bin/sh cannot receive"
			for _, case in ipairs({ { nil, "nil", empty }, { 5, "5", empty }, { "", "unknown", empty },
				{ "rm a\0b", "rm", cut }, { "rm\0", "rm", cut }, { "\0rm", "unknown", cut }, { "rm %z\0", "rm", cut } }) do
				helpers.assert_eq(runner.exec(case[1]), "")
				helpers.assert_eq(f.log(), { "error exec() refused for '" .. case[2] .. "': " .. case[3] .. "." })
				helpers.assert_eq({ runner.exec_checked(case[1]) }, { nil, case[3] })
				helpers.assert_eq({ runner.exact_stdin_pipeline(case[1], "x") }, { nil, case[3] })
				helpers.assert_eq({ runner.exec_private_stdin(case[1], "x") }, { nil, case[3] })
			end
			helpers.assert_eq({ f.command, #f.phases, #f.log() }, { nil, 0, 0 })
		end)
	end)

	helpers.it("leaves no exit when the native call raised", function()
		World.with(function(runner, f)
			f.execute = boom
			helpers.assert_eq(runner.exec("/bin/ls"), "")
			helpers.assert_eq(f.log(), { "error exec() failed for 'ls': boom" })
			helpers.assert_eq({ runner.exec_checked("/bin/ls") }, { nil, "the native shell call raised" })
			helpers.assert_eq({ #f.log(), #f.phases }, { 0, 0 })
		end)
	end)

	helpers.it("is checked down to its exit before its output counts", function()
		World.with(function(runner, f)
			for _, case in ipairs({
				{ { "out", true, "exit", 0 }, { "out" } }, { { "", true, "exit", 0 }, { "" } },
				{ { "out", nil, "exit", 2 }, { nil, "the shell ended by exit with status 2" } },
				{ { "out", nil, "signal", 0 }, { nil, "the shell ended by signal with status 0" } },
				{ { "out", nil, "exit", 0 }, { nil, "the shell ended by exit with status 0" } },
				{ { "out", true, "exit", 1 }, { nil, "the shell ended by exit with status 1" } },
				{ { "out" }, { nil, "the shell ended by nil with status nil" } },
				{ { nil, true, "exit", 0 }, { nil, "the shell returned no output string" } },
			}) do
				f.execute = function() return table.unpack(case[1], 1, 4) end
				helpers.assert_eq({ runner.exec_checked("ls") }, case[2])
			end
		end)
	end)

	helpers.it("receives exact bytes through one quoted operand", function()
		World.with(function(runner)
			helpers.assert_eq({ runner.exact_stdin_pipeline("cat -", "-a'b\\c\0" .. "7") },
				{ "set -o pipefail; printf '%b' '-a'\\''b\\\\c\\00007' | cat -" })
			helpers.assert_eq({ runner.exact_stdin_pipeline("cat", nil) }, { nil, "input must be a string" })
		end)
	end)
end)

return true

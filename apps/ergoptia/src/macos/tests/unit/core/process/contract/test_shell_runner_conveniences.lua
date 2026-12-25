--- tests/unit/core/process/contract/test_shell_runner_conveniences.lua

--- ==============================================================================
--- MODULE: Non-blocking Program Shortcuts
--- DESCRIPTION:
--- The four ways to run one system program without waiting: what they run, what
--- they tell their callback on each outcome, and what they log.
---
--- WHY:
--- A callback that never comes leaves a gesture or a menu waiting. A failure the
--- user sees as "nothing happened" is only explained by these lines.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.shell_runner_world")

local EXIT = "debug Process '%s' exited (status=%s, 0 ms, 0 similar run(s) since the last line)."
local CASES = {
	{ label = "open", program = "open", executable = "/usr/bin/open", arguments = { "/a b" }, subject = "Opening '/a b'",
		run = function(runner, on_done) return runner.open("/a b", on_done) end },
	{ label = "run", program = "open", executable = "/usr/bin/open", arguments = { "-R", "/a" }, subject = "open",
		run = function(runner, on_done) return runner.reveal("/a", on_done) end },
	{ label = "applescript", program = "osascript", executable = "/usr/bin/osascript", arguments = { "-e", "beep" }, subject = "AppleScript (4 bytes)",
		run = function(runner, on_done) return runner.applescript("beep", on_done) end },
	{ label = "run", program = "kill", executable = "/bin/kill", arguments = { "-9", "7" }, subject = "kill",
		run = function(runner, on_done) return runner.run("/bin/kill", { "-9", "7" }, on_done) end },
}

--- Runs a body for each shortcut, in its own world.
local function each(body)
	for _, case in ipairs(CASES) do World.with(function(runner, f) body(case, runner, f) end) end
end

helpers.describe("shell runner: a program run without waiting", function()
	helpers.it("is started with its exact arguments, and its end is told with its output", function()
		each(function(case, runner, f)
			local started, handle = case.run(runner, f.on_done)
			helpers.assert_eq({ started, f.made.executable, f.made.arguments, #f.done }, { true, case.executable, case.arguments, 0 })
			helpers.assert_eq({ handle.isSettled(), f.took() }, { false, { "start" } })
			f.exit(0, " out \n\n", "err\n")
			helpers.assert_eq(f.done, { { true, " out", "err\n", n = 3 } })
			helpers.assert_eq(f.log(), { "trace " .. case.subject .. ": starting asynchronously…", EXIT:format(case.program, "0"), "done " .. case.subject .. " completed." })
		end)
	end)

	helpers.it("that fails says why", function()
		each(function(case, runner, f)
			case.run(runner, f.on_done)
			f.exit(1, nil, "not found \n")
			helpers.assert_eq(f.done, { { false, nil, "not found \n", n = 3 } })
			helpers.assert_eq(f.log()[3], "warn " .. case.subject .. " failed (code 1): not found")
			case.run(runner)
			f.exit(nil, nil, nil)
			local lines = f.log()
			helpers.assert_eq(lines[#lines], "warn " .. case.subject .. " failed (code nil): nil")
		end)
	end)

	helpers.it("that cannot be built is told at once, without a handle", function()
		each(function(case, runner, f)
			f.on.new = World.boom
			helpers.assert_eq({ case.run(runner, f.on_done) }, { false })
			helpers.assert_eq({ #f.done, f.done[1][1] }, { 1, false })
			helpers.assert_eq(f.log()[3], "error " .. case.subject .. ": no task could be constructed.")
		end)
	end)

	helpers.it("that cannot start is told at once, with the handle that still holds it", function()
		each(function(case, runner, f)
			f.on.start = function() return false end
			local started, handle = case.run(runner, f.on_done)
			helpers.assert_eq({ started, handle.isSettled(), #f.done, f.done[1][1] }, { false, false, 1, false })
			helpers.assert_eq(f.log()[3], "error " .. case.subject .. ": the task could not start.")
			f.exit(15, "", "")
			helpers.assert_eq(#f.done, 1)
		end)
	end)

	helpers.it("logs a callback that raises, whatever the outcome", function()
		for _, outcome in ipairs({ "done", "construct_failed", "launch_failed" }) do
			each(function(case, runner, f)
				if outcome == "construct_failed" then f.on.new = World.boom end
				if outcome == "launch_failed" then f.on.start = function() return false end end
				case.run(runner, World.boom)
				if outcome == "done" then f.exit(0, "", "") end
				local lines = f.log()
				helpers.assert_eq(lines[#lines], "error " .. case.label .. "." .. outcome .. " callback threw: boom")
			end)
		end
	end)
end)

helpers.describe("shell runner: a request that names nothing to run", function()
	helpers.it("runs nothing, and is told and logged in its own words", function()
		for _, case in ipairs({
			{ "open", "target must be a non-empty string — nothing opened", { "", 5, false } },
			{ "reveal", "path must be absolute — nothing shown", { "", "a/b", 5, false } },
			{ "applescript", "script must be a non-empty string — nothing run", { "", 5, false } },
		}) do
			World.with(function(runner, f)
				for _, value in ipairs(case[3]) do
					local answers = {}
					helpers.assert_eq({ runner[case[1]](value, function(...) answers[#answers + 1] = { ... } end) }, { false })
					helpers.assert_eq({ answers, f.made, f.log() }, { { { false } }, nil, { "error " .. case[1] .. "(): " .. case[2] .. "." } })
				end
				helpers.assert_eq({ runner[case[1]]("", World.boom) }, { false })
				helpers.assert_eq(f.log()[2], "error " .. case[1] .. ".reject callback threw: boom")
			end)
		end
	end)

	helpers.it("is refused by the check of the arguments when it runs a program", function()
		World.with(function(runner, f)
			helpers.assert_eq({ runner.run("/bin/kill", { 9 }, f.on_done) }, { false })
			helpers.assert_eq({ #f.done, f.done[1][1], f.made }, { 1, false, nil })
			helpers.assert_eq(f.log()[2], "error spawn(): refused for '/bin/kill' — argument 1 must be a string, got number.")
		end)
	end)
end)

helpers.describe("shell runner: a private program", function()
	helpers.it("goes to its owner, with the way to spawn it", function()
		World.with(function(runner)
			local owner, given = package.loaded["core.process.adapters.owned_program_runner"], nil
			owner.spawn = function(...) given = table.pack(...); return "handle" end
			owner.available = function() return "answer" end
			helpers.assert_eq({ runner.spawn_private("/bin/x", 1, 2, 3, 4), runner.private_program_available() }, { "handle", "answer" })
			helpers.assert_eq(given, { runner.spawn, "/bin/x", 1, 2, 3, 4, n = 6 })
		end)
	end)
end)

return true

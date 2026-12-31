--- tests/unit/core/process/test_shell_runner_commands.lua

--- ==============================================================================
--- MODULE: Commands Run by the Shell Runner
--- DESCRIPTION:
--- What each way of running a command answers for each way the system can end
--- it, what is recorded of the child, and that no message carries the command.
--- ==============================================================================

local h = require("tests.helpers")
local World = require("tests.support.core.shell_world")
local Errors = require("diagnostics._generated.adapter_errors")

local COMPLETE = "\nERGOPTI_CAPTURE_COMPLETE\n"

--- A capture as the framed command writes it.
local function framed(status, text, count, trailer) return status .. " " .. (count or #text) .. "\n" .. text .. (trailer or COMPLETE) end

--- What the runner records of one child.
local function recorded(status, name) return { "count shell.spawns", "process." .. (name or "xclip") .. " 7", "exit " .. (name or "xclip") .. " " .. status .. " 7" } end

h.describe("shell runner: a command run for its status", function()
	h.it("(shell-commands) succeeds on either interpreter's zero, and only then", function()
		for index, case in ipairs({ { { 0 }, true, "0" }, { { true, "exit", 0 }, true, "0" }, { { 256 }, false, "256" }, { { nil, "exit", 3 }, false, "3" }, { { nil }, false, "nil" }, { { false }, false, "false" }, { { 1 }, false, "1" } }) do
			World.run({ execute = function() return (table.unpack or unpack)(case[1], 1, 3) end }, function(runner, w)
				h.assert_eq({ runner.run("xclip -o"), w.commands, w.records, w.logs }, { case[2], { "xclip -o" }, recorded(case[3]), {} }, "case " .. index)
			end)
		end
	end)

	h.it("(shell-commands) fails when the system raises, and names only the program", function()
		World.run({ execute = function() error("no memory", 0) end }, function(runner, w)
			h.assert_eq({ runner.run("xclip 'private text'"), w.records, w.logs }, { false, {}, { "error: run(): os.execute failed for 'xclip' — no memory" } })
		end)
	end)

	h.it("(shell-commands) records a program it cannot name", function()
		World.run({ execute = function() return 0 end }, function(runner, w)
			runner.run("( : )")
			h.assert_eq(w.records, recorded("0", "unknown"))
		end)
	end)

	h.it("(shell-commands) refuses what the system would shorten, in the caller's name", function()
		World.run({ execute = function() return 0 end, popen = function() return nil end }, function(runner, w)
			for _, name in ipairs({ "run", "exec", "exec_checked" }) do
				local refused = ({ run = { false }, exec = { "" }, exec_checked = { false, "", "empty command" } })[name]
				for _, command in ipairs({ "", 7, false }) do h.assert_eq({ runner[name](command) }, refused, name) end
				if name == "exec_checked" then refused = { false, "", "argument 2 must not contain NUL" } end
				h.assert_eq({ runner[name]("a\0b") }, refused, name)
				local empty = "warn: " .. name .. "(): empty command — ignored."
				h.assert_eq(w.logs, { empty, empty, empty, "error: " .. name .. "(): argument 2 must not contain NUL." })
				w.logs = {}
			end
			h.assert_eq({ w.commands, w.records }, { {}, {} })
		end)
	end)
end)

h.describe("shell runner: a command run for its text", function()
	h.it("(shell-commands) answers what it wrote, whatever its status", function()
		for index, case in ipairs({ { { true, "exit", 0 }, "0" }, { { nil, "exit", 4 }, "4" }, { { true }, "true" }, { {}, "nil" } }) do
			World.run({ popen = function(_, w) return World.pipe(w, "two\nlines\n", case[1]) end }, function(runner, w)
				h.assert_eq({ runner.exec("xclip -o"), w.mode, w.closed, w.records }, { "two\nlines\n", "r", 1, recorded(case[2]) }, "case " .. index)
			end)
		end
	end)

	h.it("(shell-commands) is empty when there is no text to have", function()
		World.run({ popen = function() return nil end }, function(runner, w)
			h.assert_eq({ runner.exec("xclip -o"), w.records, w.logs }, { "", recorded("nil"), {} })
			h.assert_nil(runner.exec_line("xclip -o"))
		end)
		World.run({ popen = function() error("no pipe", 0) end }, function(runner, w)
			h.assert_eq({ runner.exec("xclip 'private'"), w.records, w.logs }, { "", {}, { "error: exec(): io.popen failed for 'xclip' — no pipe" } })
		end)
	end)

	h.it("(shell-commands) gives the first line alone", function()
		for text, line in pairs({ ["one\ntwo"] = "one", ["one\r\ntwo"] = "one", ["one"] = "one", [" one \n"] = " one ", ["\ntwo"] = false }) do
			World.run(nil, function(runner)
				runner._set_runner(function() return text end)
				h.assert_eq(runner.exec_line("x") or false, line)
			end)
		end
	end)
end)

h.describe("shell runner: a checked capture", function()
	--- One capture over a pipe that holds a text.
	local function capture(text, changes, closing)
		local answer
		local world = { commands_module = { path = function(name) return "/bin/" .. name end } }
		for name, value in pairs(changes or {}) do world[name] = value end
		world.popen = world.popen or function(_, w) return World.pipe(w, text, closing) end
		World.run(world, function(runner, w)
			answer = { { runner.exec_checked("xclip 'private text'") }, w }
		end)
		return answer[1], answer[2]
	end

	h.it("(shell-commands) answers the text and the status that came with it", function()
		local answer, w = capture(framed(0, "text\n"))
		h.assert_eq({ answer, w.records, w.closed, w.mode }, { { true, "text\n" }, recorded("0"), 1, "r" })
		h.assert_eq(capture(framed(0, "")), { true, "" })
		h.assert_eq(capture(framed(0, "x"), nil, { 0 }), { true, "x" })
		answer, w = capture(framed(3, "half"))
		h.assert_eq({ answer, w.records }, { { false, "half", "command exited with status 3", Errors.COMMAND_EXITED_NONZERO, 3 }, recorded("command exited with status 3") })
	end)

	h.it("(shell-commands) trusts no text it did not get whole", function()
		for reason, case in pairs({
			["checked command did not return a status frame"] = { "" , "" }, ["checked command output was truncated"] = { framed(0, "ab", 90, ""), "ab" }, ["checked command capture did not complete"] = { framed(0, "ab", nil, ""), "ab" },
		}) do
			h.assert_eq(capture(case[1]), { false, case[2], reason })
		end
		h.assert_eq(capture(framed(0, "ab", nil, COMPLETE .. "more")), { false, "ab", "checked command capture did not complete" })
		h.assert_eq(capture(" " .. framed(0, "ab")), { false, "", "checked command did not return a status frame" })
		for _, closing in ipairs({ { nil, "exit", 1 }, { 256 }, { false } }) do
			h.assert_eq(capture(framed(0, "ab"), nil, closing), { false, "ab", "native pipe close failed" })
		end
	end)

	h.it("(shell-commands) says which native step failed, never what was asked", function()
		local cases = {
			{ { popen = function() return nil, "sh: private text", 12 end }, "pipe open failed (errno 12)" }, { { popen = function() return nil, "private text" end }, "pipe open failed (errno unavailable)" },
			{ { on_read = function() error("private text") end }, "native pipe read failed" }, { { on_read = function() return "0 0\n", "private text" end }, "native pipe read failed" }, { { on_read = function() return nil end }, "native pipe read failed" },
			{ { on_close = function() error("private text") end }, "native pipe close failed" },
		}
		for index, case in ipairs(cases) do
			local answer, w = capture(framed(0, "ab"), case[1])
			h.assert_eq({ answer, w.logs, w.records }, { { false, "", case[2] }, {}, recorded(case[2]) }, "case " .. index)
			h.assert_eq(w.closed, index > 2 and 1 or 0, "case " .. index)
		end
		local answer, w = capture("", { popen = function() error("private text") end })
		h.assert_eq({ answer, w.logs, w.records }, { { false, "", "native command capture raised" }, { "error: exec_checked(): native capture raised for 'xclip'." }, {} })
	end)

	h.it("(shell-commands) takes only options it understands", function()
		World.run({ popen = function() error("never asked") end }, function(runner, w)
			h.assert_eq({ runner.exec_checked("x", 7) }, { false, "", "invalid checked command options" })
			for _, folder in ipairs({ 7, "", "a\0b", false }) do h.assert_eq({ runner.exec_checked("x", { output_dir = folder }) }, { false, "", "invalid checked output directory" }) end
			h.assert_eq(w.commands, {})
		end)
	end)
end)

h.describe("shell runner: a checked capture by a real shell", function()
	--- The files a folder holds.
	local function files(folder)
		local pipe = assert(io.popen("/bin/ls -A '" .. folder .. "'", "r"))
		local text = pipe:read("*a")
		pipe:close()
		return text
	end

	h.it("(shell-commands) keeps every byte, stages where it is told, and leaves nothing there", function()
		local folder = os.tmpname()
		os.remove(folder)
		folder = folder .. " a'b"
		assert(os.execute("mkdir \"" .. folder .. "\"") ~= false)
		World.run(nil, function(runner)
			local quoted = runner.quote(folder)
			h.assert_eq({ runner.exec_checked("printf 'a\\0b\\n\\n'", { output_dir = folder }) }, { true, "a\0b\n\n" })
			local ok, listed = runner.exec_checked("ls -A " .. quoted, { output_dir = folder })
			h.assert_eq({ ok, select(2, listed:gsub("\n", "")) }, { true, 1 }, "the staged receipt was in that folder")
			h.assert_eq({ runner.exec_checked("printf x; exit 9", { output_dir = folder }) }, { false, "x", "command exited with status 9", Errors.COMMAND_EXITED_NONZERO, 9 })
			h.assert_eq({ runner.exec_checked("printf x", { output_dir = folder .. "/absent" }) }, { false, "", "checked command did not return a status frame" })
			local left = runner.exec("ls -A " .. quoted)
			runner.run("rm -r " .. quoted)
			h.assert_eq(left, "", "no receipt stays")
			h.assert_eq({ runner.exec_checked("printf x") }, { true, "x" })
		end)
		h.assert_eq(files("/nonexistent-folder"), "")
	end)

	h.it("(shell-commands) hands the exact input to the command", function()
		World.run(nil, function(runner)
			h.assert_eq({ runner.exec_stdin("cat", "a $HOME\nb\n\n"), runner.exec_exact_stdin("cat", "a $HOME\n\n"), runner.exec_exact_stdin("cat", "") }, { "a $HOME\nb\n", "a $HOME\n\n", "" })
			h.assert_eq({ runner.heredoc_token("x"), runner.heredoc_token("x\nERGOPTI_STDIN\n"), runner.heredoc_token("x", "END") }, { "ERGOPTI_STDIN", "ERGOPTI_STDIN_X", "END" })
			h.assert_eq(runner.with_stdin("cat", "END", "END"), "cat <<'END_X'\nEND\nEND_X\n")
			h.assert_contains(runner.with_exact_stdin("cat", "ab", "END"), "/head -c 2 <<'END' | cat\nab\nEND\n")
		end)
	end)
end)

h.describe("shell runner: programs and tests", function()
	h.it("(shell-commands) vouches for a file it may run", function()
		local asked = {}
		local native = { fs_access = function(path, mode) asked[#asked + 1] = path .. " " .. mode; return path ~= "/locked" end,
			
			-- As the C library reads a path: up to its NUL.
			fs_stat = function(path) return ({ ["/tool"] = { type = "file" }, ["/folder"] = { type = "directory" } })[path:gsub("%z.*", "")] end }
		World.run({ luv = native, commands_module = { has = function(name) return name == "grim" end } }, function(runner)
			h.assert_eq({ runner.has_command("/tool"), runner.has_command("/folder"), runner.has_command("/gone"), runner.has_command("/locked") }, { true, false, false, false })
			h.assert_eq(asked, { "/tool X", "/folder X", "/gone X", "/locked X" })
			h.assert_eq({ runner.has_command("grim"), runner.has_command("maim") }, { true, false })
			for _, name in ipairs({ "", "-x", "a b", "./grim", "grim;ls", "grim\0", "/tool\0x", 7, false }) do h.assert_eq(runner.has_command(name), false) end
		end)
		for _, missing in ipairs({ "fs_access", "fs_stat" }) do
			local partial = { fs_access = native.fs_access, fs_stat = native.fs_stat }
			partial[missing] = nil
			World.run({ luv = partial }, function(runner) h.assert_eq(runner.has_command("/tool"), false, missing) end)
		end
		World.run({ luv = false }, function(runner) h.assert_eq({ runner.has_command("/bin/sh"), runner.HAS_ASYNC }, { false, false }) end)
		World.run({ luv = native }, function(runner) h.assert_eq(runner.HAS_ASYNC, true) end)
	end)

	h.it("(shell-commands) quotes any value into one word", function()
		World.run(nil, function(runner)
			h.assert_eq({ runner.quote(nil), runner.quote(""), runner.quote("a'b $x"), runner.quote(7), runner.quote(false) }, { "''", "''", "'a'\\''b $x'", "'7'", "'false'" })
		end)
	end)

	h.it("(shell-commands) hands a test the command and takes its answer", function()
		World.run({ execute = function() return 256 end, popen = function() return nil end }, function(runner, w)
			local answer
			local heard = {}
			runner._set_runner(function(command) heard[#heard + 1] = command; return answer end)
			h.assert_eq({ runner.run("a"), runner.exec("b"), { runner.exec_checked("c") } }, { true, "", { false, "", "simulated command failure" } })
			answer = false
			h.assert_eq({ runner.run("a"), runner.exec("b"), { runner.exec_checked("c") } }, { false, "", { false, "", "simulated command failure" } })
			answer = true
			h.assert_eq({ runner.run("a"), { runner.exec_checked("c") } }, { true, { true, "" } })
			answer = "text"
			h.assert_eq({ runner.run("a"), runner.exec("b"), { runner.exec_checked("c") } }, { true, "text", { true, "text" } })
			answer = { ok = false, output = "half", error = "why", reason = "id", status = 4 }
			h.assert_eq({ { runner.exec_checked("c") }, runner.exec("b") }, { { false, "half", "why", "id", 4 }, "" })
			answer = { ok = 1, output = 7 }
			h.assert_eq({ runner.exec_checked("c") }, { false, "" })
			h.assert_eq({ #heard, w.commands, w.records }, { 14, {}, {} })
			for _, reset in ipairs({ function() runner._reset_runner() end, function() runner._set_runner(nil) end, function() runner._set_runner("x") end }) do
				runner._set_runner(function() return true end)
				reset()
				h.assert_eq(runner.run("real"), false)
			end
		end)
	end)
end)

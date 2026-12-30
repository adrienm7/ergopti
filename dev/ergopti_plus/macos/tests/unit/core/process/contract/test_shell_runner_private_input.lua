--- tests/unit/core/process/contract/test_shell_runner_private_input.lua

--- ==============================================================================
--- MODULE: Private Shell Input Answers
--- DESCRIPTION:
--- Each native step of a command that receives a private input: its file, its
--- pipe, its exit, its output and the removal of the file, one refusal at a time.
---
--- WHY:
--- The file holds what the cipher just decrypted. A step whose refusal goes unseen
--- leaves it on the disk, or gives the caller half of a plaintext.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.shell_runner_world")

local boom = World.boom
local PATH = "/tmp/lua_a-b.C9"
local PENDING = "private output cleanup remains pending"

--- A native boundary whose steps all succeed. steps is what each call received.
local function native_double(f)
	local steps = {}
	local native = { steps = steps }
	local function note(...) steps[#steps + 1] = table.concat({ ... }, " ") end
	native.pipe = { write = function(self, data) note("write", data); return self end,
		close = function() note("close"); f.now = f.now + 5e6; return true, "exit", 0 end }
	native.file = { read = function(_, format) note("read", format); return "secret" end, close = function() note("close file"); return true end }
	native.tmpname = function() return PATH end
	native.popen = function(command, mode) note("popen", command, mode); return native.pipe end
	native.open = function(path, mode) note("open", path, mode); return native.file end
	native.remove = function(path) note("remove", path); return true end
	native.classify_no_follow = function(path) note("classify", path); return nil, "ok" end
	return native
end

--- Runs a body over a runner whose native boundary is the double.
local function with_native(body)
	World.with(function(runner, f)
		local native = native_double(f)
		runner._set_private_stdin_native(native)
		body(runner, native, f)
	end)
end

helpers.describe("shell runner: a private input", function()
	helpers.it("goes through the pipe, and its output is read then removed", function()
		with_native(function(runner, native, f)
			helpers.assert_eq({ runner.exec_private_stdin("openssl enc", "in") }, { "secret" })
			helpers.assert_eq(native.steps, { "popen openssl enc > " .. PATH .. " w", "write in", "close", "open " .. PATH .. " rb", "read a",
				"close file", "remove " .. PATH })
			helpers.assert_eq(f.phases, { { "process.openssl", 5.0 } })
			helpers.assert_eq(f.log(), { "debug Process 'openssl' exited (status=0, 5 ms, 0 similar run(s) since the last line)." })
			local first = table.move(native.steps, 1, #native.steps, 1, {})
			runner.exec_private_stdin("openssl enc", "in")
			helpers.assert_eq({ table.unpack(native.steps, #first + 1) }, first)
			helpers.assert_eq({ runner.exec_private_stdin("openssl", 5) }, { nil, "input must be a string" })
		end)
	end)

	helpers.it("uses no output file but a plain one", function()
		for _, answer in ipairs({ boom, function() error(PATH, 0) end, function() end, function() return "" end, function() return "tmp/a" end,
			function() return "/tmp/a b" end, function() return "/tmp/a\0" end, function() return "/" end }) do
			with_native(function(runner, native)
				native.tmpname = answer
				helpers.assert_eq({ runner.exec_private_stdin("openssl", "in") }, { nil, "no private output file could be created" })
				helpers.assert_eq(native.steps, {})
			end)
		end
	end)

	helpers.it("names the step that failed, and still removes the file", function()
		local function ended(...) local answer = table.pack(...); return function() return table.unpack(answer, 1, answer.n) end end
		local undelivered, unread = "standard input was not fully delivered", "the command output could not be read"
		for _, case in ipairs({
			{ "popen", boom, "the native shell pipe could not be opened" }, { "popen", ended(nil), "the native shell pipe could not be opened" },
			{ "write", boom, undelivered }, { "write", ended(nil), undelivered },
			{ "close", boom, "the shell ended by nil with status nil" }, { "close", ended(nil, "exit", 3), "the shell ended by exit with status 3" },
			{ "open", boom, unread }, { "open", ended(nil), unread }, { "read", boom, unread }, { "read", ended(nil), unread },
		}) do
			with_native(function(runner, native, f)
				local owner = native[case[1]] and native or case[1] == "read" and native.file or native.pipe
				owner[case[1]] = case[2]
				helpers.assert_eq({ runner.exec_private_stdin("openssl", "in") }, { nil, case[3] })
				helpers.assert_eq(native.steps[#native.steps], "remove " .. PATH, case[1])
				local exited = case[1] ~= "popen" and not (case[1] == "close" and case[2] == boom)
				helpers.assert_eq(#f.phases, exited and 1 or 0)
			end)
		end
	end)
end)

helpers.describe("shell runner: the file of a private output", function()
	--- Asserts one refused step: reported once, retried by the next call, then settled.
	local function assert_retained(line, refuse, accept)
		with_native(function(runner, native, f)
			refuse(native)
			helpers.assert_eq({ runner.exec_private_stdin("openssl", "in") }, { nil, PENDING })
			helpers.assert_eq(f.log()[2], line)
			helpers.assert_eq({ runner.exec_private_stdin("openssl", "in") }, { nil, PENDING })
			helpers.assert_eq(f.log(), {})
			accept(native)
			helpers.assert_eq({ runner.exec_private_stdin("openssl", "in") }, { "secret" })
			helpers.assert_eq(f.log(), { "debug Retained private output cleanup settled." })
			helpers.assert_eq({ runner.exec_private_stdin("openssl", "in") }, { "secret" })
			helpers.assert_eq(f.log(), {})
		end)
	end

	helpers.it("is retained while its handle refuses to close", function()
		local line = "error exec_private_stdin() private output close refused; the handle is retained for retry."
		for _, answer in ipairs({ boom, function() return false end, function() end }) do
			local close
			assert_retained(line, function(native) close = native.file.close; native.file.close = answer end,
				function(native) native.file.close = close end)
		end
	end)

	helpers.it("is retained while it can be neither removed nor proved absent", function()
		local line = "error exec_private_stdin() private output unlink refused; the pathname is retained for retry."
		for _, remove in ipairs({ boom, function() return nil, "denied" end }) do
			for _, classify in ipairs({ boom, function() return nil, "ok" end }) do
				assert_retained(line, function(native) native.remove, native.classify_no_follow = remove, classify end,
					function(native) native.classify_no_follow = function() return nil, "absent" end end)
			end
		end
	end)

	helpers.it("is closed once when only its removal is tried again", function()
		with_native(function(runner, native)
			local remove, closes = native.remove, 0
			native.file.close = function() closes = closes + 1; return true end
			native.remove = function() end
			runner.exec_private_stdin("openssl", "in")
			runner.exec_private_stdin("openssl", "in")
			native.remove = remove
			runner.exec_private_stdin("openssl", "in")
			helpers.assert_eq(closes, 2, "one for each output read")
		end)
	end)

	helpers.it("is read without following a link by default", function()
		helpers.with_stub_scope({ "core.fs.adapters.file_system" }, function()
			local asked
			package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function(path) asked = path; return nil, "absent" end }
			World.with(function(runner)
				local tmpname, popen, remove = os.tmpname, io.popen, os.remove
				os.tmpname, os.remove = function() return PATH end, function() end
				io.popen = function() end
				package.loaded[World.MODULE] = nil
				local ok, answer, reason = pcall(function() return require(World.MODULE).exec_private_stdin("openssl", "in") end)
				os.tmpname, io.popen, os.remove = tmpname, popen, remove
				helpers.assert_eq({ ok, answer, reason, asked }, { true, nil, "the native shell pipe could not be opened", PATH })
			end)
		end)
	end)
end)

helpers.describe("shell runner: a private transaction that raises", function()
	helpers.it("logs its frames without the value it raised, and frees the next one", function()
		with_native(function(runner, native, f)
			local add = package.loaded["metrics.engine.perf.phase_stats"]
			local add_ms = add.add_ms
			local nested
			add.add_ms = function()
				nested = { runner.exec_private_stdin("openssl", "other") }
				error("the input itself", 0)
			end
			helpers.assert_eq({ runner.exec_private_stdin("openssl", "in") }, { nil, "the private shell transaction failed" })
			helpers.assert_eq(nested, { nil, "a private shell operation is already active" })
			helpers.assert_eq(f.log(), { "error exec_private_stdin() failed without publishing private output: stack traceback:" })
			helpers.assert_eq(native.steps[#native.steps], "remove " .. PATH)
			add.add_ms = add_ms
			helpers.assert_eq({ runner.exec_private_stdin("openssl", "in") }, { "secret" })
		end)
	end)
end)

return true

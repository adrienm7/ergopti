--- tests/unit/platform/system/test_screen_capture_lifecycle.lua

--- ==============================================================================
--- MODULE: Who Owns A Private Screenshot, And Until When
--- DESCRIPTION:
--- A capture asks for a fresh private directory, runs one bounded child, and
--- answers once. Its files stay until that child can no longer write, are then
--- deleted, and a deletion that failed is kept, logged and tried again at the
--- driver's stop.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.system_session")
local Errors = require("diagnostics._generated.adapter_errors")
local Shell = require("core.process.adapters.shell_runner")
local uv = require("luv")

local EDGE = 1568
local PRIVATE = tonumber("700", 8)

--- Whether a path exists.
local function exists(path) return uv.fs_lstat(path) ~= nil end

--- Writes a small file.
local function touch(path)
	local file = assert(io.open(path, "wb"))
	file:write("private")
	file:close()
end

--- Runs a body over a private capture module and a scripted child.
--- @param machine table { start = function(call) -> what the child runner answers }
--- @param body function (Capture, call, log): call holds { base, command, output_dir, program, args,
---   options, finish = the completion callback, settle = the settlement listener, cancels, observed }.
local function with_capture(machine, body)
	local Capture, log = Session.load_with_log("platform.system.screen_capture")
	local base = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-lifecycle-XXXXXX"))
	local call = { base = base, dir = base .. "/ergopti-screen.AAAAAAAA", cancels = 0, observed = 0 }
	local checked = Shell.exec_checked
	Shell.exec_checked = function(command, options)
		call.command, call.output_dir = command, options.output_dir
		if machine.no_directory then return false, "", "no space left" end
		assert(uv.fs_mkdir(call.dir, PRIVATE))
		return true, call.dir .. "\n"
	end
	Shell._set_async_runner(function(program, args, options, callback)
		call.program, call.args, call.options, call.finish = program, args, options, callback
		return machine.start(call)
	end)
	local ok, failure = xpcall(body, debug.traceback, Capture, call, log)
	Shell._reset_async_runner()
	Shell.exec_checked = checked
	for _, path in ipairs({ call.dir .. "/screen.png", call.dir .. "/screen.png.scaled.png", call.dir .. "/other", call.dir, base }) do
		os.remove(path)
	end
	if not ok then error(failure, 0) end
end

--- A child that starts, records its cancellation and lets the case settle it.
local function starts(call)
	return {
		cancel = function() call.cancels = call.cancels + 1; return true end,
		on_settled = function(listener) call.observed = call.observed + 1; call.settle = listener; return true end,
	}
end

helpers.describe("private capture: what it runs", function()
	helpers.it("makes the directory where the session keeps private files", function()
		local cases = {
			{ { XDG_RUNTIME_DIR = "/run/user/7", TMPDIR = "/var/tmp" }, "/run/user/7" },
			{ { XDG_RUNTIME_DIR = "", TMPDIR = "/var/tmp" }, "/var/tmp" }, { { XDG_RUNTIME_DIR = false, TMPDIR = "/var/tmp" }, "/var/tmp" },
			{ { XDG_RUNTIME_DIR = false, TMPDIR = "" }, "/tmp" }, { { XDG_RUNTIME_DIR = false, TMPDIR = false }, "/tmp" },
		}
		for _, case in ipairs(cases) do
			with_capture({ no_directory = true }, function(Capture, call)
				local handle, reason
				Session.with_environment(case[1], function() handle, reason = Capture.capture("full", EDGE, function() end) end)
				helpers.assert_nil(handle, "no private directory, no capture")
				helpers.assert_eq(reason, "no private directory could be created")
				helpers.assert_eq(call.command, helpers.program("mktemp") .. " -d '" .. case[2] .. "/ergopti-screen.XXXXXXXX'")
				helpers.assert_eq(call.output_dir, case[2])
				helpers.assert_nil(call.program, "nothing is captured outside a private directory")
				helpers.assert_eq(Capture.cleanup_pending(), false)
			end)
		end
	end)

	helpers.it("runs one bounded shell, longer when the user draws", function()
		for mode, timeout_ms in pairs({ region = 120000, full = 15000 }) do
			with_capture({ start = starts }, function(Capture, call, log)
				local handle, reason = Capture.capture(mode, EDGE, function() end)
				helpers.assert_nil(reason)
				helpers.assert_eq(handle.dir, call.dir)
				helpers.assert_eq(handle.path, call.dir .. "/screen.png")
				helpers.assert_eq(call.program, "/bin/sh")
				helpers.assert_eq({ call.args[1], call.args[3], call.args[4], call.args[5], call.args[6] },
					{ "-c", "sh", handle.path, "1568", mode }, "every value is a positional argument")
				helpers.assert_eq(call.args[2]:find("@{", 1, true), nil, "every program is named by its trusted path")
				helpers.assert_eq(call.options, { timeout_ms = timeout_ms }, mode)
				helpers.assert_eq(log.levels(), "debug")
				handle.discard()
				call.settle()
			end)
		end
	end)

	helpers.it("refuses a request that is not one", function()
		with_capture({ start = starts }, function(Capture, call)
			local function done() end
			for index, case in ipairs({ { "window", EDGE, done, "unknown mode window" }, { "full", 0, done, "positive integer" },
				{ "full", 1.5, done, "positive integer" }, { "full", "9", done, "positive integer" }, { "full", EDGE, nil, "on_done" } }) do
				local refusal = helpers.assert_throws(function() Capture.capture(case[1], case[2], case[3]) end, "request " .. index)
				helpers.assert_contains(tostring(refusal), case[4])
			end
			helpers.assert_nil(call.command, "nothing was created")
			local handle = Capture.capture("full", 1, done)
			helpers.assert_true(handle ~= nil, "one pixel is a positive edge")
			handle.discard()
			call.settle()
		end)
	end)
end)

helpers.describe("private capture: its outcome", function()
	helpers.it("answers what the child did, and logs what a failed tool said", function()
		local said = ("x"):rep(300)
		local cases = {
			{ { ok = true, code = 0, stdout = "" }, { status = "ok", scaled = true } },
			{ { ok = true, code = 0, stdout = "ergopti-unscaled\n", stderr = said }, { status = "ok", scaled = false } },
			{ { ok = false, code = 3, error = "exit code 3", stderr = said }, { status = "cancelled", scaled = false } },
			{ { ok = false, code = 9, error = "exit code 9", stderr = said }, { status = "failed", scaled = false,
				reason = Errors.SCREEN_CAPTURE_TOOL_FAILED, detail = 9 }, said },
			{ { ok = false, code = 9, error = "exit code 9", stderr = "" }, { status = "failed", scaled = false,
				reason = Errors.SCREEN_CAPTURE_TOOL_FAILED, detail = 9 } },
			{ { ok = false, error = "timeout" }, { status = "failed", scaled = false,
				reason = Errors.SCREEN_CAPTURE_DID_NOT_FINISH, detail = "timeout" } },
			{ { ok = false, code = 0, stdout = "" }, { status = "failed", scaled = false,
				reason = Errors.SCREEN_CAPTURE_TOOL_FAILED, detail = "capture completion was not acknowledged" } },
			{ { ok = false, code = 0, stdout = "", error = "read failed" }, { status = "failed", scaled = false,
				reason = Errors.SCREEN_CAPTURE_TOOL_FAILED, detail = "read failed" } },
		}
		for index, case in ipairs(cases) do
			with_capture({ start = starts }, function(Capture, call, log)
				local outcomes = {}
				local handle = Capture.capture("full", EDGE, function(outcome) outcomes[#outcomes + 1] = outcome end)
				call.finish(case[1])
				helpers.assert_eq(outcomes, { case[2] }, "result " .. index)
				helpers.assert_eq(log.levels(), case[3] and "debug,debug" or "debug", "result " .. index)
				if case[3] then
					helpers.assert_eq(select(2, log[2].text:gsub("x", "")), 200, "a long complaint is cut")
				end
				handle.discard()
				call.settle()
			end)
		end
	end)

	helpers.it("reads each exit code for its mode", function()
		local Capture = require("platform.system.screen_capture")
		helpers.assert_eq({ Capture.EXIT_CANCELLED, Capture.EXIT_NO_TOOL, Capture.EXIT_NO_FILE }, { 3, 4, 5 })
		helpers.assert_eq(Capture.MODES, { region = true, full = true })
		local function failed(reason, detail) return { status = "failed", scaled = false, reason = reason, detail = detail } end
		local cancelled = { status = "cancelled", scaled = false }
		helpers.assert_eq(Capture.classify("region", 3), cancelled)
		helpers.assert_eq(Capture.classify("region", 5), cancelled, "a tool closed without a region wrote nothing")
		helpers.assert_eq(Capture.classify("full", 5, nil, "exit code 5"), failed(Errors.SCREEN_CAPTURE_NO_IMAGE))
		helpers.assert_eq(Capture.classify("region", 4, nil, "exit code 4"), failed(Errors.SCREEN_CAPTURE_NO_TOOL))
		helpers.assert_eq(Capture.classify("region", nil, nil, "timeout"), failed(Errors.SCREEN_CAPTURE_DID_NOT_FINISH, "timeout"))
		helpers.assert_eq(Capture.classify("region", 1), failed(Errors.SCREEN_CAPTURE_TOOL_FAILED, 1))
		helpers.assert_eq(Capture.classify("full", 0), { status = "ok", scaled = true }, "a child that printed nothing resized")
	end)
end)

helpers.describe("private capture: the end of its files", function()
	helpers.it("deletes them once the child settled, and only its own", function()
		with_capture({ start = starts }, function(Capture, call, log)
			local handle = Capture.capture("full", EDGE, function() end)
			touch(handle.path)
			touch(handle.path .. ".scaled.png")
			helpers.assert_eq(handle.discard(), true)
			helpers.assert_eq(handle.discard(), true, "a second discard")
			helpers.assert_eq(call.observed, 1, "listens once")
			helpers.assert_true(exists(handle.path), "the child may still write")
			helpers.assert_eq(Capture.cleanup_pending(), true)
			call.settle()
			helpers.assert_eq(exists(call.dir), false)
			helpers.assert_eq(Capture.cleanup_pending(), false)
			helpers.assert_eq(log.levels(), "debug", "a file that never existed is no failure")
			assert(uv.fs_mkdir(call.dir, PRIVATE))
			call.settle()
			helpers.assert_eq(handle.discard(), true)
			helpers.assert_true(exists(call.dir), "a later directory of that name is not this capture's")
			helpers.assert_eq(call.observed, 1)
		end)
	end)

	helpers.it("cancels each running child once at the driver's stop, and waits for it", function()
		with_capture({ start = starts }, function(Capture, call)
			helpers.assert_eq(Capture.shutdown(), true, "nothing to stop")
			Capture.capture("full", EDGE, function() end)
			helpers.assert_eq(Capture.shutdown(), false)
			helpers.assert_eq(Capture.shutdown(), false)
			helpers.assert_eq(call.cancels, 1)
			helpers.assert_eq(call.observed, 1)
			call.settle()
			helpers.assert_eq(Capture.shutdown(), true)
			helpers.assert_eq(exists(call.dir), false)
		end)
		local function cancel_raises(call)
			local handle = starts(call)
			handle.cancel = function() call.cancels = call.cancels + 1; error("already gone") end
			return handle
		end
		with_capture({ start = cancel_raises }, function(Capture, call)
			Capture.capture("full", EDGE, function() end)
			helpers.assert_eq(Capture.shutdown(), false, "a cancellation that raises stops nothing else")
			helpers.assert_eq(call.observed, 1, "the child is still observed")
			call.settle()
		end)
	end)

	helpers.it("keeps, logs and retries a deletion the system refused", function()
		with_capture({ start = starts }, function(Capture, call, log)
			local handle = Capture.capture("full", EDGE, function() end)
			touch(call.dir .. "/other")
			handle.discard()
			call.settle()
			helpers.assert_eq(log.levels(), "debug,error", "the directory is not empty")
			helpers.assert_eq(Capture.shutdown(), false)
			helpers.assert_eq(call.cancels, 0, "a settled child is not cancelled")
			os.remove(call.dir .. "/other")
			helpers.assert_eq(Capture.shutdown(), true)
			helpers.assert_eq(exists(call.dir), false)
		end)
	end)
end)

helpers.describe("private capture: the end of its files, part 2", function()
	helpers.it("does not take an unreadable path for a deleted one", function()
		local name = "core.fs.engine.native_directory"
		local original = package.loaded[name]
		for index, target_kind in ipairs({ function() error("no libuv") end, function() return nil, "permission denied", "EACCES" end }) do
			with_capture({ start = starts }, function(Capture, call, log)
				local handle = Capture.capture("full", EDGE, function() end)
				handle.discard()
				package.loaded[name] = { target_kind = target_kind }
				local ok, failure = pcall(call.settle)
				package.loaded[name] = original
				helpers.assert_true(ok, tostring(failure))
				helpers.assert_eq(log.levels(), "debug,error,error", "both pictures are in doubt, case " .. index)
				helpers.assert_eq(Capture.cleanup_pending(), true)
				helpers.assert_eq(Capture.shutdown(), true, "the next try sees that they are gone")
			end)
		end
	end)
end)

helpers.describe("private capture: the driver's stop while a child starts", function()
	helpers.it("waits for it, and names its module in the log", function()
		local Module
		with_capture({ start = function(call)
			call.stopped = Module.shutdown()
			return starts(call)
		end }, function(Capture, call, log)
			Module = Capture
			local handle = Capture.capture("full", EDGE, function() end)
			helpers.assert_eq(call.stopped, false)
			helpers.assert_true(handle ~= nil, "the stop finds nothing to cancel yet")
			helpers.assert_eq(log[1].tag, "platform.system.screen_capture")
			handle.discard()
			call.settle()
			helpers.assert_eq(Capture.shutdown(), true)
		end)
	end)
end)

helpers.describe("private capture: a child it cannot observe", function()
	helpers.it("deletes at once after a start that left no child", function()
		for _, case in ipairs({ { function() return nil, "no libuv" end, "no libuv" }, { function() error("refused", 0) end, "refused" } }) do
			with_capture({ start = case[1] }, function(Capture, call, log)
				local handle, reason = Capture.capture("full", EDGE, function() end)
				helpers.assert_nil(handle)
				helpers.assert_eq(reason, "the capture could not start: " .. case[2])
				helpers.assert_eq(exists(call.dir), false)
				helpers.assert_eq(Capture.cleanup_pending(), false)
				helpers.assert_eq(#log, 0)
			end)
		end
	end)

	helpers.it("keeps the files of a refused child until it is seen to settle", function()
		local answers = { function() error("gone") end, function() return false end, function() return true end }
		local listener
		local function refused(call)
			return nil, "pipe activation failed", { on_settled = function(fn)
				call.observed = call.observed + 1
				listener = fn
				return answers[call.observed]()
			end }
		end
		with_capture({ start = refused }, function(Capture, call, log)
			helpers.assert_nil((Capture.capture("full", EDGE, function() end)))
			helpers.assert_eq(log.levels(), "error", "a cleanup nobody watches is logged")
			for expected = 2, 3 do
				helpers.assert_eq(Capture.shutdown(), false)
				helpers.assert_eq(call.observed, expected, "asks again until the child accepts a listener")
			end
			Capture.shutdown()
			helpers.assert_eq(call.observed, 3, "accepted once")
			helpers.assert_true(exists(call.dir), "the child may still write")
			listener()
			helpers.assert_eq(Capture.shutdown(), true)
			helpers.assert_eq(exists(call.dir), false)
		end)
	end)

	helpers.it("takes a settlement told during the request, whatever the request then answers", function()
		for index, answer in ipairs({ function() return true end, function() return false end, function() error("late") end }) do
			local function settled_already(call)
				local handle = starts(call)
				handle.on_settled = function(fn) fn(); return answer() end
				return handle
			end
			with_capture({ start = settled_already }, function(Capture, call)
				local handle = Capture.capture("full", EDGE, function() end)
				helpers.assert_eq(handle.discard(), true, "case " .. index)
				helpers.assert_eq(exists(call.dir), false)
			end)
		end
	end)

	helpers.it("says that a child without a settlement signal is not observed", function()
		with_capture({ start = function() return { cancel = function() return true end } end }, function(Capture, call)
			local handle = Capture.capture("full", EDGE, function() end)
			helpers.assert_eq(handle.discard(), false)
			helpers.assert_eq(Capture.shutdown(), false)
			helpers.assert_true(exists(call.dir), "its files are not deleted under it")
		end)
	end)
end)

--- tests/unit/core/ui/webview/test_async_dialog_arguments.lua

--- ==============================================================================
--- MODULE: Asynchronous Dialog Arguments And Answers
--- DESCRIPTION:
--- The whole command line of each asynchronous dialog, what is reported as a
--- failure, the private file of a secret and the paths a chooser accepts. Over
--- the shell runner's asynchronous seam: no dialog starts.
--- ==============================================================================

local h = require("tests.helpers")
local Dialog = h.load_module("core.ui.ui.async_dialog")
local Shell = require("core.process.adapters.shell_runner")
local NativeDialog = require("core.ui.ui.native_dialog")
local Logger = require("core.logger.engine.shim")
local PrivateFile = require("core.fs.engine.private_file")
local Paths = require("settings.engine.paths")
local WindowTitles = require("core.ui._generated.window_titles")

local TITLE = "--title=" .. WindowTitles.compose("Caption")

--- Runs a case over a scripted asynchronous runner.
--- @param answer table|nil The child's result; nil leaves it open, false refuses it.
--- @param body function Receives the world.
local function with_runner(answer, body)
	local world = { started = {}, errors = 0 }
	local argv, held_error = NativeDialog.argv, Logger.error
	NativeDialog.argv = function() return "/lua", "/host" end
	Logger.error = function(source)
		assert(source == "core.ui.ui.async_dialog", "the log names its module")
		world.errors = world.errors + 1
	end
	Shell._set_async_runner(function(executable, args, options, callback)
		world.started[#world.started + 1] = { executable = executable, args = args, options = options,
			callback = callback }
		if answer == false then return nil, "refused" end
		if answer then callback(answer) end
		return {}
	end)
	local ok, failure = pcall(body, world)
	Shell._reset_async_runner()
	NativeDialog.argv, Logger.error = argv, held_error
	if not ok then error(failure, 0) end
end

--- Records every call of a callback.
local function recorder()
	local calls = {}
	return calls, function(...) calls[#calls + 1] = { n = select("#", ...), ... } end
end

h.describe("asynchronous dialogs: a question with two answers", function()
	h.it("asks which of two things to do, the first being the default", function()
		local function ask(on_answer) Dialog.choose_among("Caption", "How?", { "Safe", "All" }, "Cancel", on_answer) end
		for _, row in ipairs({ { { ok = true, stdout = "" }, 1 }, { { ok = false, stdout = "All\n" }, 2 },
			{ { ok = false, stdout = "" } }, { { ok = false, stdout = "All\nAll\n" } }, { false } }) do
			with_runner(row[1], function(world)
				local answers, on_answer = recorder()
				ask(on_answer)
				h.assert_eq(#answers, 1)
				h.assert_eq(answers[1][1], row[2])
				h.assert_eq(world.started[1].args, { "/host", TITLE, "--question", "--no-markup", "--text=How?", "--ok-label=Safe",
					"--extra-button=All", "--cancel-label=Cancel" })
			end)
		end
		h.assert_eq((pcall(Dialog.choose_among, "Caption", "How?", { "Same", "Same" }, "Cancel", function() end)), false)
	end)
end)

h.describe("asynchronous dialogs: command line and answer", function()
	h.it("asks a question that defaults to no and lives a day at most", function()
		with_runner(nil, function(world)
			local answers, on_answer = recorder()
			Dialog.confirm("Caption", "Really?", "Yes", "No", on_answer)
			local child = world.started[1]
			h.assert_eq(child.executable, "/lua")
			h.assert_eq(child.args, { "/host", TITLE, "--question", "--no-markup", "--default-cancel", "--text=Really?",
				"--ok-label=Yes", "--cancel-label=No" })
			h.assert_eq(child.options, { timeout_ms = NativeDialog.UNATTENDED_DIALOG_TIMEOUT_MS })
			h.assert_eq(#answers, 0)
			child.callback({ ok = true, code = 0 })
			h.assert_eq(answers[1][1], true)
			h.assert_eq(world.errors, 0)
		end)
	end)

	h.it("reports a failed dialog but not a cancelled one", function()
		local cases = {
			{ { ok = false, code = 1 }, 0 },
			{ { ok = false, code = 69, error = "exit code 69" }, 1 },
			{ { ok = false, error = "timeout" }, 1 },
			{ false, 1 },
		}
		for index, case in ipairs(cases) do
			with_runner(case[1], function(world)
				local answers, on_answer = recorder()
				Dialog.confirm("Caption", "?", "Yes", "No", on_answer)
				h.assert_eq(#answers, 1, "case " .. index)
				h.assert_eq(answers[1][1], false, "case " .. index)
				h.assert_eq(world.errors, case[2], "case " .. index)
			end)
		end
	end)

	h.it("shows each kind of message and no other", function()
		for _, kind in ipairs({ "info", "warning", "error" }) do
			with_runner({ ok = true, code = 0 }, function(world)
				Dialog.message(kind, "Caption", "Body")
				h.assert_eq(world.started[1].args, { "/host", TITLE, "--" .. kind, "--no-markup", "--text=Body" })
			end)
		end
		with_runner(nil, function(world)
			local ok, failure = pcall(Dialog.message, "question", "Caption", "Body")
			h.assert_eq(ok, false)
			h.assert_contains(tostring(failure), "unknown message kind")
			h.assert_eq(#world.started, 0)
		end)
	end)

	h.it("asks a chooser for what its options say", function()
		local cases = {
			{ {}, {} },
			{ { folder = true }, { "--directory" } },
			{ { save = true }, { "--save", "--confirm-overwrite" } },
			{ { filter = "*.json", start = "/a/b" }, { "--file-filter=*.json", "--filename=/a/b" } },
		}
		for _, case in ipairs(cases) do
			with_runner(nil, function(world)
				Dialog.choose_path("Caption", case[1], function() end)
				local expected = { "/host", TITLE, "--file-selection" }
				for _, word in ipairs(case[2]) do expected[#expected + 1] = word end
				h.assert_eq(world.started[1].args, expected)
			end)
		end
	end)
end)

h.describe("asynchronous dialogs: command line and answer (2)", function()
	h.it("answers no path when the chooser did not open or printed nothing", function()
		for index, answer in ipairs({ false, { ok = true, code = 0 }, { ok = false, code = 1 } }) do
			with_runner(answer, function()
				local answers, on_answer = recorder()
				Dialog.choose_path("Caption", {}, on_answer)
				h.assert_eq(answers, { { n = 1 } }, "case " .. index)
			end)
		end
	end)

	h.it("answers only an accepted absolute path free of control characters", function()
		local cases = {
			{ true, "/a b/c\n", "/a b/c" },
			{ true, "/a", "/a" },
			{ true, "/a\127\n", "/a\127" },
			{ false, "/a\n" },
			{ true, "a\n" },
			{ true, "" },
			{ true, "/a\n\n" },
			{ true, "/a\0b" },
			{ true, "/a\1b" },
			{ true, "/a\31b" },
		}
		for index, case in ipairs(cases) do
			with_runner({ ok = case[1], code = case[1] and 0 or 1, stdout = case[2] }, function()
				local answers, on_answer = recorder()
				Dialog.choose_path("Caption", {}, on_answer)
				h.assert_eq(#answers, 1, "case " .. index)
				h.assert_eq(answers[1][1], case[3], "case " .. index)
			end)
		end
	end)
end)

--- The private file a secret question names among its arguments.
local function secret_path(args)
	h.assert_eq(args[#args - 3]:sub(1, 1), "-")
	return assert(args[6]:match("^%-%-text%-file=(.*)$"), "the text travels in a file")
end

--- A folder of this case, removed afterwards.
local function in_folder(body)
	local made, folder = Shell.exec_checked(h.program("mktemp") .. " -d")
	assert(made)
	folder = folder:gsub("[\r\n]+$", "")
	local ok, failure = pcall(body, folder)
	Shell.run(h.program("rm") .. " -rf " .. Shell.quote(folder))
	if not ok then error(failure, 0) end
end

h.describe("asynchronous dialogs: a secret question", function()
	h.it("hands the text over in a fresh private file, removed once answered", function()
		in_folder(function(folder)
			with_runner(nil, function(world)
				local answers, on_answer = recorder()
				Dialog.confirm_secret("Caption", "SECRET", "Copy", "Close", on_answer, folder)
				Dialog.confirm_secret("Caption", "OTHER", "Copy", "Close", on_answer, folder)
				local path, other = secret_path(world.started[1].args), secret_path(world.started[2].args)
				h.assert_eq(path:sub(1, #folder + 16), folder .. "/ergopti-dialog-")
				h.assert_eq(#path, #folder + 16 + 32)
				h.assert_not_nil(path:sub(-32):match("^%x+$"))
				h.assert_true(path ~= other, "each question has its own file")
				h.assert_eq(world.started[1].args, { "/host", TITLE, "--question", "--no-markup", "--default-cancel",
					"--text-file=" .. path, "--ok-label=Copy", "--cancel-label=Close" })
				local file = assert(io.open(path, "rb"))
				h.assert_eq(file:read("*a"), "SECRET")
				file:close()
				world.started[1].callback({ ok = true, code = 0 })
				h.assert_nil(io.open(path, "rb"))
				h.assert_eq(answers[1][1], true)
				world.started[2].callback({ ok = false, code = 1 })
				h.assert_nil(io.open(other, "rb"))
				h.assert_eq(answers[2][1], false)
			end)
		end)
	end)

	h.it("keeps no descriptor on the random source", function()
		local luv = require("luv")
		--- Descriptors of this process open on the random source.
		local function open_on_random()
			local scan, count = assert(luv.fs_scandir("/proc/self/fd")), 0
			for name in function() return luv.fs_scandir_next(scan) end do
				if luv.fs_readlink("/proc/self/fd/" .. name) == "/dev/urandom" then count = count + 1 end
			end
			return count
		end
		local create = PrivateFile.create
		PrivateFile.create = function() return false, "not written" end
		-- A collection would close a leaked handle and hide it
		collectgarbage("collect")
		collectgarbage("stop")
		local before = open_on_random()
		local ok, failure = pcall(with_runner, nil, function()
			Dialog.confirm_secret("Caption", "s", "o", "c", function() end, "/owned")
		end)
		local after = open_on_random()
		collectgarbage("restart")
		PrivateFile.create = create
		if not ok then error(failure, 0) end
		h.assert_eq(after, before)
	end)

	h.it("answers no without a dialog when the file cannot be written", function()
		local create = PrivateFile.create
		PrivateFile.create = function() return false, "read-only" end
		local ok, failure = pcall(with_runner, nil, function(world)
			local answers, on_answer = recorder()
			Dialog.confirm_secret("Caption", "SECRET", "Copy", "Close", on_answer, "/owned")
			h.assert_eq(#world.started, 0)
			h.assert_eq(#answers, 1)
			h.assert_eq(answers[1][1], false)
			h.assert_eq(world.errors, 1)
		end)
		PrivateFile.create = create
		if not ok then error(failure, 0) end
	end)
end)

h.describe("asynchronous dialogs: a secret question (2)", function()
	h.it("uses the session's private folder, else the driver's state folder", function()
		local cases = {
			{ env = "/run/session", folder = "/run/session" },
			{ env = nil, folder = "/state/fixture" },
			{ env = "relative", folder = "/state/fixture" },
			{ env = "", folder = "/state/fixture" },
			{ given = "relative", env = "/run/session", folder = "/state/fixture" },
			{ given = 4, env = "/run/session", folder = "/state/fixture" },
		}
		local getenv, create, state_home = os.getenv, PrivateFile.create, Paths.state_home
		local written
		PrivateFile.create = function(path) written = path; return false, "recorded" end
		Paths.state_home = function() return "/state/fixture" end
		local ok, failure = pcall(with_runner, nil, function()
			for index, case in ipairs(cases) do
				os.getenv = function(name)
					if name == "XDG_RUNTIME_DIR" then return case.env end
					return getenv(name)
				end
				Dialog.confirm_secret("Caption", "s", "o", "c", function() end, case.given)
				os.getenv = getenv
				h.assert_eq(written:match("^(.*)/ergopti%-dialog%-"), case.folder, "case " .. index)
			end
		end)
		os.getenv, PrivateFile.create, Paths.state_home = getenv, create, state_home
		if not ok then error(failure, 0) end
	end)
end)

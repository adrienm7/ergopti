--- tests/unit/core/logger/test_sink_paths.lua

--- ==============================================================================
--- MODULE: Logger Sink Folders And Handles
--- DESCRIPTION:
--- The names other modules ask the sink for, the folder probe the paths editor
--- runs, the move to a new folder, the line clock and the captured redactor.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.logger_sink_world")

local MAIN, ERRORS, DIR = World.MAIN, World.ERRORS, World.DIR
local NEW_MAIN, NEW_ERRORS = World.main_file("/moved"), World.errors_file("/moved")
local PROBE = "/probe/.ergopti-log-probe-a1B2c3"

--- Runs a case with mktemp answered by the case.
--- @param answer table|string|nil { completed, path }, or "raise".
--- @param body function Receives (Sink, W, calls).
local function with_mktemp(answer, body)
	World.run(function(Sink, W)
		local previous = package.loaded["core.process.adapters.shell_runner"]
		local calls = {}
		package.loaded["core.process.adapters.shell_runner"] = { exec_checked = function(command, options)
			calls[#calls + 1] = { command = command, options = options }
			if answer == "raise" then error("capture raised") end
			return answer[1], answer[2]
		end }
		local ok, err = pcall(body, Sink, W, calls)
		package.loaded["core.process.adapters.shell_runner"] = previous
		if not ok then error(err, 0) end
	end)
end




-- =================================
-- =================================
-- ======= 1/ Names ================
-- =================================
-- =================================

helpers.describe("linux-logger-sink-names", function()
	helpers.it("before install the configured folder is named, after it the folder being written", function()
		World.run(function(Sink, W)
			W.logs_dir = "/configured"
			helpers.assert_eq(Sink.log_dir(), "/configured")
			helpers.assert_eq(Sink.crash_reports_dir(), "/configured/crash_reports")
			helpers.assert_eq(Sink.main_log_path(), World.main_file("/configured"))
			helpers.assert_eq(Sink.errors_log_path(), World.errors_file("/configured"))
			World.install(Sink, W)
			helpers.assert_eq(Sink.log_dir(), DIR)
			helpers.assert_eq(Sink.main_log_path(), MAIN)
			helpers.assert_eq(Sink.errors_log_path(), ERRORS)
			Sink.uninstall(W.logger)
			helpers.assert_eq(Sink.log_dir(), "/configured", "a released sink names no folder of its own")
		end)
	end)

	helpers.it("shell_quote makes one word of anything, nil being the empty one", function()
		World.run(function(Sink)
			helpers.assert_eq(Sink.shell_quote(nil), "''")
			helpers.assert_eq(Sink.shell_quote(false), "'false'")
			helpers.assert_eq(Sink.shell_quote("a b'c"), "'a b'\\''c'")
		end)
	end)

	helpers.it("the line clock formats seconds once and truncates to milliseconds", function()
		World.run(function(Sink)
			local seconds, micro = 1000000, 999999
			local stamp = Sink.timestamp_provider(function() return seconds, micro end)
			local face = os.date("%Y-%m-%d %H:%M:%S", seconds)
			helpers.assert_eq(stamp(), face .. ":999")
			micro = 7000
			helpers.assert_eq(stamp(), face .. ":007")
			seconds = seconds + 3661
			helpers.assert_eq(stamp(), os.date("%Y-%m-%d %H:%M:%S", seconds) .. ":007")
		end)
	end)

	helpers.it("without a usable luv clock the core keeps its own", function()
		for label, double in pairs({ ["no clock"] = {}, ["not a table"] = 1 }) do
			World.run(function(Sink)
				local previous = package.loaded["luv"]
				package.loaded["luv"] = double
				local ok, result = pcall(Sink.timestamp_provider)
				package.loaded["luv"] = previous
				helpers.assert_true(ok, label)
				helpers.assert_nil(result, label)
			end)
		end
		World.run(function(Sink)
			local previous = package.loaded["luv"]
			package.loaded["luv"] = { gettimeofday = function() return 0, 5000 end }
			local ok, result = pcall(function() return Sink.timestamp_provider()() end)
			package.loaded["luv"] = previous
			helpers.assert_true(ok)
			helpers.assert_eq(result, os.date("%Y-%m-%d %H:%M:%S", 0) .. ":005")
		end)
	end)
end)




-- =================================
-- =================================
-- ======= 2/ Folder probe =========
-- =================================
-- =================================

helpers.describe("linux-logger-sink-prepare", function()
	helpers.it("only an absolute path without NUL reaches the filesystem", function()
		for _, dir in ipairs({ "relative", "", "/a\0b", 42, false }) do
			with_mktemp({ true, PROBE .. "\n" }, function(Sink, W, calls)
				local ready, reason = Sink.prepare_dir(dir)
				helpers.assert_eq(ready, false, tostring(dir))
				helpers.assert_contains(reason, "absolute")
				helpers.assert_eq(#calls, 0)
				helpers.assert_eq(#W.commands, 0)
			end)
		end
	end)

	helpers.it("a folder that cannot be created is named and probed no further", function()
		with_mktemp({ true, PROBE .. "\n" }, function(Sink, W, calls)
			W.dir_kind, W.mkdir_result = nil, false
			local ready, reason = Sink.prepare_dir("/probe")
			helpers.assert_eq(ready, false)
			helpers.assert_eq(reason, "the logs folder '/probe' could not be created")
			helpers.assert_eq(#calls, 0)
			helpers.assert_eq(#W.opens, 0)
		end)
	end)

	helpers.it("the probe is made by mktemp in that folder, appended to and removed", function()
		with_mktemp({ true, PROBE .. "\n" }, function(Sink, W, calls)
			helpers.assert_eq(Sink.prepare_dir("/probe"), true)
			helpers.assert_eq(calls[1].command,
				helpers.program("mktemp") .. " -- '/probe/.ergopti-log-probe-XXXXXXXXXX' 2>/dev/null")
			helpers.assert_eq(calls[1].options, { output_dir = "/probe" })
			helpers.assert_eq(W.opens, { { path = PROBE, mode = "a" } })
			helpers.assert_eq(W.removed, { PROBE })
		end)
	end)

	helpers.it("an answer that does not name a probe of this folder is never opened or removed", function()
		for label, answer in pairs({
			["failed capture"] = { false, PROBE .. "\n" },
			["no text"] = { true, nil },
			["no final newline"] = { true, PROBE },
			["another folder"] = { true, "/etc/.ergopti-log-probe-a1B2c3\n" },
			["another name"] = { true, "/probe/passwd\n" },
			["a suffix with a separator"] = { true, PROBE .. "/x\n" },
			["an empty suffix"] = { true, "/probe/.ergopti-log-probe-\n" },
			["a raise"] = "raise",
		}) do
			with_mktemp(answer, function(Sink, W)
				local ready, reason = Sink.prepare_dir("/probe")
				helpers.assert_eq(ready, false, label)
				helpers.assert_eq(reason, "the logs folder '/probe' is not writable", label)
				helpers.assert_eq(#W.opens, 0, label)
				helpers.assert_eq(#W.removed, 0, label)
			end)
		end
	end)

	helpers.it("a probe that cannot be opened, written, closed or removed fails the folder", function()
		for _, case in ipairs({ "open", "raise", "write", "flush", "close", "remove", "remove raise" }) do
			with_mktemp({ true, PROBE .. "\n" }, function(Sink, W)
				if case == "open" or case == "raise" then W.refuse[PROBE] = case == "raise" and "raise" or true
				elseif case == "remove" then W.remove_refused = true
				elseif case == "remove raise" then W.remove_raises = true
				else W.fail[PROBE] = case end
				local ready, reason = Sink.prepare_dir("/probe")
				helpers.assert_eq(ready, false, case)
				helpers.assert_eq(reason, "the logs folder '/probe' could not complete a write probe", case)
				helpers.assert_eq(#W.removed, 1, case)
			end)
		end
	end)
end)




-- =================================
-- =================================
-- ======= 3/ Repoint ==============
-- =================================
-- =================================

--- Runs a case on a sink installed in DIR whose configured folder then moved.
--- @param body function Receives (Sink, W).
local function moved(body)
	World.run(function(Sink, W)
		World.install(Sink, W)
		W.logs_dir, W.listed = "/moved", nil
		body(Sink, W)
	end)
end

helpers.describe("linux-logger-sink-repoint", function()
	helpers.it("an uninstalled sink has nothing to move", function()
		World.run(function(Sink, W)
			W.logs_dir = "/moved"
			helpers.assert_eq(Sink.repoint(), true)
			helpers.assert_eq(#W.opens, 0)
		end)
	end)

	helpers.it("the same healthy folder is left alone", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			helpers.assert_eq(Sink.repoint(), true)
			helpers.assert_eq(#W.opens, 2)
		end)
	end)

	helpers.it("a moved folder receives the next lines, both old files are closed and it is swept", function()
		moved(function(Sink, W)
			local main, errors = W.on(MAIN)[1], W.on(ERRORS)[1]
			helpers.assert_eq(Sink.repoint(), true)
			helpers.assert_eq(main.closes, 1)
			helpers.assert_eq(errors.closes, 1)
			helpers.assert_eq(Sink.log_dir(), "/moved")
			helpers.assert_eq(W.listed, "/moved")
			W.logger.emit(World.line("after", "ERROR"), "error")
			helpers.assert_eq(W.text(NEW_MAIN), World.line("after", "ERROR") .. "\n")
			helpers.assert_eq(W.text(NEW_ERRORS), World.line("after", "ERROR") .. "\n")
			helpers.assert_eq(#W.on(NEW_MAIN), 1, "the line does not reopen the moved files")
			helpers.assert_eq(#W.stderr, 0)
		end)
	end)

end)

helpers.describe("linux-logger-sink-repoint-refusals", function()
	helpers.it("a folder that cannot be created or written keeps the sink where it was", function()
		for _, case in ipairs({
			{ "could not be created", function(W) W.dir_kind, W.mkdir_result = nil, false end },
			{ "is not writable", function(W) W.refuse[NEW_MAIN] = true end },
			{ "is not writable", function(W) W.refuse[NEW_MAIN] = "raise" end },
		}) do
			moved(function(Sink, W)
				case[2](W)
				local ok, reason = Sink.repoint()
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, "the logs folder '/moved' " .. case[1])
				for _, handle in ipairs(W.on(NEW_ERRORS)) do helpers.assert_eq(handle.closes, 1, "no candidate leaks") end
				helpers.assert_eq(Sink.log_dir(), DIR)
				helpers.assert_eq(W.on(MAIN)[1].closes, 0)
				W.logger.emit(World.line("stays"), "info")
				helpers.assert_eq(W.text(MAIN), World.line("stays") .. "\n")
			end)
		end
	end)

	helpers.it("a moved folder without a mirror is reported and retried after one interval", function()
		for _, refusal in ipairs({ true, "raise" }) do
			moved(function(Sink, W)
				W.refuse[NEW_ERRORS] = refusal
				helpers.assert_eq(Sink.repoint(), true)
				helpers.assert_eq(#W.stderr, 1)
				helpers.assert_contains(W.stderr[1], NEW_ERRORS)
				helpers.assert_contains(W.stderr[1], refusal == "raise" and "open raised" or "open refused")
				W.refuse[NEW_ERRORS] = nil
				W.clock = W.clock + 499
				W.logger.emit(World.line("one", "ERROR"), "error")
				helpers.assert_eq(#W.on(NEW_ERRORS), 0)
				W.clock = W.clock + 1
				W.logger.emit(World.line("two", "ERROR"), "error")
				helpers.assert_eq(#W.on(NEW_ERRORS), 1)
			end)
		end
	end)

	helpers.it("a stdout-only sink moved to a writable folder becomes durable and retries at once", function()
		World.run(function(Sink, W)
			W.refuse[MAIN] = true
			World.install(Sink, W)
			W.logs_dir = "/moved"
			helpers.assert_eq(Sink.repoint(), true)
			helpers.assert_eq(Sink.is_file_sink_active(), true)
			W.logger.emit(World.line("durable"), "info")
			helpers.assert_eq(W.text(NEW_MAIN), World.line("durable") .. "\n")
		end)
	end)
end)




-- =================================
-- =================================
-- ======= 4/ Captured redactor ====
-- =================================
-- =================================

helpers.describe("linux-logger-sink-capture", function()
	helpers.it("answers only while this admission is the live one", function()
		World.run(function(Sink, W)
			helpers.assert_eq(Sink.capture_redactor(), nil)
			World.install(Sink, W)
			local redact, current = Sink.capture_redactor()
			helpers.assert_eq(redact(World.USER .. " here"), "<user> here")
			helpers.assert_eq(current(), true)
			helpers.assert_eq(redact(42), nil)
			Sink.uninstall(W.logger)
			helpers.assert_eq(current(), false)
			helpers.assert_eq(redact("plain"), nil)
			World.install(Sink, W)
			helpers.assert_eq(current(), false, "a reinstall does not revive an old capture")
			helpers.assert_eq(redact("plain"), nil)
		end)
	end)

	helpers.it("a replaced module or capture function retires the capture", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			local redact, current = Sink.capture_redactor()
			package.loaded["core.logger.engine.sink"] = {}
			helpers.assert_eq(current(), false)
			helpers.assert_eq(redact("plain"), nil)
			package.loaded["core.logger.engine.sink"] = Sink
			helpers.assert_eq(current(), true)
			local factory = Sink.capture_redactor
			Sink.capture_redactor = function() end
			helpers.assert_eq(current(), false)
			Sink.capture_redactor = factory
		end)
	end)

	helpers.it("a redaction that raises answers nil", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			local redact = Sink.capture_redactor()
			Sink.follow_config_dir("/cfg")
			local Redact = require("diagnostics.engine.reports.redact")
			local apply = Redact.apply
			Redact.apply = function() error("redaction failed") end
			local ok, result = pcall(redact, "plain")
			Redact.apply = function() return 7 end
			local ok_number, number = pcall(redact, "plain")
			Redact.apply = apply
			helpers.assert_true(ok and ok_number)
			helpers.assert_nil(result)
			helpers.assert_nil(number)
		end)
	end)
end)

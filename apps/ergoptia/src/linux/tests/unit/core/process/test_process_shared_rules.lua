--- tests/unit/core/process/test_process_shared_rules.lua

--- ==============================================================================
--- MODULE: Process Rules Both Lua Drivers Share
--- DESCRIPTION:
--- The heredoc that carries user text, the interpreter a driver was started
--- with, the argument vector a child may be given, the callback lists and the
--- breaker of a helper that keeps exiting.
--- ==============================================================================

local h = require("tests.helpers")
local Heredoc = require("core.process.shell_heredoc")

--- The error a call raises.
local function raised(call, ...)
	local ok, err = pcall(call, ...)
	h.assert_eq(ok, false)
	return err
end

h.describe("shared process rules: text on standard input", function()
	h.it("(process-rules) ends at a token no line of the text equals", function()
		for text, token in pairs({ [""] = "ERGOPTI_STDIN", ["ERGOPTI_STDIN"] = "ERGOPTI_STDIN_X", ["a\nERGOPTI_STDIN\nb"] = "ERGOPTI_STDIN_X", ["ERGOPTI_STDIN_X\nERGOPTI_STDIN"] = "ERGOPTI_STDIN_X_X",
			[" ERGOPTI_STDIN"] = "ERGOPTI_STDIN", ["ERGOPTI_STDIN \nxERGOPTI_STDIN"] = "ERGOPTI_STDIN", ["ERGOPTI_STDIN_X"] = "ERGOPTI_STDIN" }) do
			h.assert_eq(Heredoc.token(text), token, text)
		end
		h.assert_eq({ Heredoc.token("END", "END"), Heredoc.token(nil, "END"), Heredoc.token(7), Heredoc.token("x", ""), Heredoc.token("x", 7) }, { "END_X", "END", "ERGOPTI_STDIN", "ERGOPTI_STDIN", "ERGOPTI_STDIN" })
	end)

	h.it("(process-rules) is a quoted document with one line end", function()
		for text, body in pairs({ [""] = "", ["a"] = "a", ["a\n\n\n"] = "a", ["\n a $x\n"] = "\n a $x" }) do
			h.assert_eq(Heredoc.with_stdin("cat -", text), "cat - <<'ERGOPTI_STDIN'\n" .. body .. "\nERGOPTI_STDIN\n")
		end
		h.assert_eq({ Heredoc.with_stdin("cat", nil, "END"), Heredoc.with_stdin("cat", 7, "END") }, { "cat <<'END'\n\nEND\n", "cat <<'END'\n\nEND\n" })
	end)

	h.it("(process-rules) can be cut back to its exact bytes, by a program named in full", function()
		h.assert_eq(Heredoc.with_exact_stdin("wc -c", "é\n", "END", "/bin/head -c"), "/bin/head -c 3 <<'END' | wc -c\né\n\nEND\n")
		h.assert_eq(Heredoc.with_exact_stdin("wc -c", 7, nil, "/bin/head -c"), "/bin/head -c 0 <<'ERGOPTI_STDIN' | wc -c\n\nERGOPTI_STDIN\n")
		for _, truncation in ipairs({ "head -c", "", 7, false }) do
			local err = raised(function() return (Heredoc.with_exact_stdin("wc", "x", nil, truncation)) end)
			h.assert_contains(err, "test_process_shared_rules.lua")
			h.assert_contains(err, "shell_heredoc.with_exact_stdin: truncate_command must name an absolute program")
		end
	end)
end)

h.describe("shared process rules: what is started, and with what", function()
	h.it("(process-rules) finds the interpreter before all its options", function()
		local from = require("core.process.interpreter").from_arguments
		h.assert_eq({ from({ [0] = "x.lua", [-1] = "luajit" }), from({ [0] = "x.lua", [-1] = "-e", [-2] = "-l", [-3] = "/bin/lua", [-5] = "far" }), from({ [-1] = "-i", [-2] = "/bin/lua" }) }, { "luajit", "/bin/lua", "/bin/lua" })
		for _, arguments in ipairs({ {}, { [0] = "x.lua" }, { [-1] = "" }, { [-1] = 7 }, "luajit", false }) do h.assert_nil(from(arguments)) end
	end)

	h.it("(process-rules) admits an array of texts, and says which one is not", function()
		local validate = require("core.process.engine.spawn_args").validate
		h.assert_eq({ validate("/x"), validate("x", {}), validate("x", { "a", "" }) }, { "", "", "" })
		for _, case in ipairs({ { "executable must be a non-empty string", "" }, { "executable must be a non-empty string", 7 }, { "executable must not contain NUL", "a\0" }, { "args must be a table, got string", "x", "a" }, { "args must be a table, got boolean", "x", false },
			{ "args must be a pure array, not a keyed or sparse table", "x", { "a", key = "b" } }, { "argument 2 must be a string, got number", "x", { "a", 7 } }, { "argument 3 must not contain NUL", "x", { "a", "b", "\0" } } }) do
			h.assert_eq(validate(case[2], case[3]), case[1])
		end
	end)

	h.it("(process-rules) lists only what can be called back", function()
		local add = require("core.process.engine.lifecycle_callbacks").add
		local logs, list = {}, {}
		local logger = { warn = function(tag, text, ...) logs[#logs + 1] = tag .. " " .. string.format(text, ...) end }
		local function first() end
		local function second() end
		h.assert_eq({ add(list, first, logger, "tag", "onQuit"), add(list, second, logger, "tag", "onQuit"), logs }, { true, true, {} })
		h.assert_eq({ add(list, nil, logger, "tag", "onQuit"), add(list, "x", logger, "tag", "onQuit") }, { false, false })
		h.assert_eq({ list[1] == first, list[2] == second, #list }, { true, true, 2 })
		h.assert_eq(logs, { "tag onQuit(): argument is not a function — ignored.", "tag onQuit(): argument is not a function — ignored." })
	end)
end)

h.describe("shared process rules: a helper that keeps exiting", function()
	local Breaker = require("core.process.engine.relaunch_breaker")

	--- A breaker over a clock and a journal of the case.
	local built
	local function breaker_of(changes)
		local w = { now = 0, logs = {}, trips = {} }
		built = w
		local options = { label = "The icon", max_attempts = 3, backoff_ms = 100, stable_ms = 50, tag = "tag", now_ms = function() return w.now end,
			logger = { error = function(tag, text, ...) w.logs[#w.logs + 1] = tag .. " " .. string.format(text, ...) end }, on_trip = function(...) w.trips[#w.trips + 1] = { ... } end }
		for name, value in pairs(changes or {}) do options[name] = value end
		if options.on_trip == false then options.on_trip = nil end
		w.line = debug.getinfo(1, "l").currentline + 1
		local breaker = Breaker.new(options)
		return breaker, w
	end

	h.it("(process-rules) waits twice as long after each early exit, then stops for good", function()
		local breaker, w = breaker_of()
		h.assert_eq({ { breaker.admit() }, { breaker.admit() }, breaker.launches(), breaker.tripped() }, { { true }, { false, "running" }, 1, false })
		w.now = 49
		h.assert_eq(breaker.exited(false, "a"), false)
		w.now = 148
		h.assert_eq({ breaker.admit() }, { false, "backing_off" })
		w.now = 149
		h.assert_eq({ breaker.admit() }, { true })
		h.assert_eq(breaker.exited(nil, "b"), false)
		w.now = 348
		h.assert_eq({ breaker.admit() }, { false, "backing_off" })
		w.now = 349
		h.assert_eq({ breaker.admit(), w.logs }, { true, {} })
		h.assert_eq({ breaker.exited(false, "code 7"), breaker.tripped(), { breaker.admit() }, breaker.exited(false) }, { true, true, { false, "tripped" }, false })
		h.assert_eq({ w.logs, w.trips, breaker.launches() }, { { "tag The icon exited early 3 times in a row; it is not relaunched again: code 7." }, { { 3, "code 7" } }, 3 })
		breaker.reset()
		h.assert_eq({ breaker.tripped(), breaker.launches(), { breaker.admit() }, breaker.launches() }, { false, 0, { true }, 1 })
		h.assert_eq({ breaker.exited(false), { breaker.admit() } }, { false, { false, "backing_off" } })
		h.assert_eq({ Breaker.RUNNING, Breaker.BACKING_OFF, Breaker.TRIPPED }, { "running", "backing_off", "tripped" })
		for _, trips in ipairs({ false, true }) do
			w.now = w.now + 1000
			breaker.admit()
			h.assert_eq(breaker.exited(false), trips, "a new request counts from nothing")
		end
	end)

	h.it("(process-rules) forgives a run that lasted, was asked to end, or never began", function()
		local breaker, w = breaker_of({ max_attempts = 2, on_trip = false })
		local function early() breaker.admit(); return breaker.exited(false) end
		h.assert_eq({ early(), breaker.exited(false) }, { false, false })
		w.now = 100
		breaker.admit(); w.now = 150
		h.assert_eq({ breaker.exited(false), { breaker.admit() } }, { false, { true } }, "a run of exactly the stable time")
		h.assert_eq({ breaker.exited(true), { breaker.admit() } }, { false, { true } }, "an end that was asked for")
		breaker.abandon()
		h.assert_eq({ breaker.exited(false), early(), breaker.tripped() }, { false, false, false })
		w.now = 1000
		h.assert_eq({ early(), breaker.tripped(), w.logs[1] }, { true, true, "tag The icon exited early 2 times in a row; it is not relaunched again: nil." })
	end)

	h.it("(process-rules) is told exactly what it needs", function()
		local line = debug.getinfo(1, "l").currentline + 1
		h.assert_contains(raised(function() return (Breaker.new(7)) end), "test_process_shared_rules.lua:" .. line .. ": relaunch_breaker.new: options table required")
		local text = { label = "label must be a non-empty string", tag = "tag must be a string", now_ms = "now_ms must be a function", on_trip = "on_trip must be a function", logger = "logger must have an error method",
			max_attempts = "max_attempts must be a positive integer", backoff_ms = "backoff_ms must be a finite duration in milliseconds", stable_ms = "stable_ms must be a finite duration in milliseconds" }
		local bad = { label = { "", 7 }, tag = { 7 }, now_ms = { 7 }, on_trip = { 7 }, logger = { 7, {}, { error = 7 } }, max_attempts = { 0, -1, 1.5, "3" }, backoff_ms = { -1, 0 / 0, math.huge, "5" }, stable_ms = { -1, 0 / 0, math.huge, "5" } }
		for name, values in pairs(bad) do
			for _, value in ipairs(values) do
				local err = raised(function() return (breaker_of({ [name] = value })) end)
				h.assert_contains(err, "test_process_shared_rules.lua:" .. built.line .. ":", name)
				h.assert_contains(err, "relaunch_breaker.new: " .. text[name], name)
			end
		end
		local breaker = breaker_of({ max_attempts = 1, backoff_ms = 0, stable_ms = 0 })
		breaker.admit()
		h.assert_eq({ breaker.exited(false), breaker.admit() }, { false, true }, "no time is a time")
	end)
end)

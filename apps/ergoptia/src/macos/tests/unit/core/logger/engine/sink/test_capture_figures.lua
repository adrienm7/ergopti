--- tests/unit/core/logger/engine/sink/test_capture_figures.lua

--- ==============================================================================
--- MODULE: Logger Runtime Capture Figure Tests
--- DESCRIPTION:
--- The runtime capture names the timer callback that delayed the user's keys. Its
--- thresholds, its once-a-minute silence and what it subtracts decide whether a
--- report blames the right callback, so each is pinned at its bound here, with
--- what a guarded constructor, a shell command and a teed print hand back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Capture = require("tests.support.core.logger.runtime_capture_fixture")

local MS, with_capture = Capture.MS, Capture.with_capture

--- The "path:line" of a function, as the reports name it.
local function site_of(fn)
	local info = debug.getinfo(fn, "S")
	return info.short_src .. ":" .. info.linedefined
end

helpers.describe("logger guarded timer constructors", function()
	helpers.it("forwards every argument and result of each constructor", function()
		with_capture(function(_, f)
			for _, case in ipairs({
				{ f.timer.doAfter, "doAfter" }, { f.timer.new, "new" }, { f.timer.doEvery, "doEvery" },
				{ f.timer.delayed.new, "delayed" },
			}) do
				local received = nil
				local handle, extra = case[1](7, function(...) received = { ... } end, true)
				helpers.assert_eq({ handle, extra }, { "handle " .. case[2], case[2] })
				local built = f.built[#f.built]
				helpers.assert_eq({ built.name, built[1], built[3] }, { case[2], 7, true })
				built[2]("timer", 2)
				helpers.assert_eq(received, { "timer", 2 })
				case[1](7, "not a function")
				helpers.assert_eq(f.built[#f.built][2], "not a function", "hs reports its own argument error")
			end
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("names the constructor whose callback raised, with its traceback", function()
		with_capture(function(_, f)
			for _, case in ipairs({
				{ f.timer.doAfter, "doAfter" }, { f.timer.new, "new" }, { f.timer.doEvery, "doEvery" },
				{ f.timer.delayed.new, "delayed" },
			}) do
				case[1](7, function() error("boom", 0) end)
				f.built[#f.built][2]()
				local lines = f.take()
				helpers.assert_eq(#lines, 1)
				helpers.assert_eq(lines[1]:match("^[^\n]*"),
					"[ERROR] [runtime] Uncaught error in hs.timer." .. case[2] .. " callback: boom")
				helpers.assert_contains(lines[1], "stack traceback")
			end
		end)
	end)

	helpers.it("installs once, whatever the runtime offers", function()
		with_capture(function(logger, f)
			helpers.assert_eq(f.installed, { "[INFO] [logger] Runtime error capture installed "
				.. "(hs.timer guards with slow-callback reports, shell timing + console tee)." })
			local guarded, teed, shell = f.timer.doAfter, _G.print, f.native.execute
			logger.install_runtime_error_capture()
			helpers.assert_eq({ f.timer.doAfter == guarded, _G.print == teed, f.native.execute == shell },
				{ true, true, true })
			helpers.assert_eq(f.take(), {})
		end)
		for _, timer in ipairs({ {}, { delayed = {} }, false }) do
			with_capture(function(_, f)
				helpers.assert_eq(#f.installed, 1)
				local offered = f.native.timer or { delayed = {} }
				helpers.assert_eq({ offered.doAfter, offered.new, offered.doEvery, (offered.delayed or {}).new,
					f.native.execute }, {}, "a constructor the runtime lacks is not invented")
			end, function(native)
				native.timer = timer or nil
				native.execute = nil
			end)
		end
	end)
end)

helpers.describe("logger main-thread holds", function()
	helpers.it("counts and names a hold from 250 ms, and warns from one second", function()
		for _, case in ipairs({
			{ 249.999, {}, nil }, { 250, { "runtime.timer_hold_over_250ms" }, "evidence" },
			{ 999.999, { "runtime.timer_hold_over_250ms" }, "evidence" },
			{ 1000, { "runtime.timer_hold_over_1000ms" }, "warn" },
		}) do
			with_capture(function(logger, f)
				f.recent = "toml.parse=700 ms"
				local callback = function() f.heap_kb = 5120 f.now = f.now + math.floor(case[1] * MS) end
				f.timer.doEvery(1, callback)
				local started = f.now
				f.built[1][2]()
				helpers.assert_eq(f.phases, case[2])
				local held, site = math.floor(case[1]), site_of(callback)
				local tail = " Phases inside the hold: toml.parse=700 ms. Lua heap 2->5 MB."
				helpers.assert_eq(f.take(), ({
					evidence = { "[INFO] [runtime] Main-thread hold of " .. held .. " ms in an hs.timer.doEvery callback ("
						.. site .. ")." .. tail },
					warn = { "[WARNING] [runtime] An hs.timer.doEvery callback (" .. site .. ") held the main thread for "
						.. held .. " ms; event taps, the Karabiner lease heartbeat and typed keys waited meanwhile." .. tail },
				})[case[3]] or {})
				helpers.assert_eq(f.asked_since, case[3] and started or nil)
				helpers.assert_eq(logger.worst_timer_hold(), case[3] and { ms = case[1] * 1.0, site = site } or nil)
			end)
		end
	end)

	helpers.it("repeats one site after a whole minute, and never silences another one", function()
		with_capture(function(_, f)
			local function first() f.now = f.now + 300 * MS end
			local function second() f.now = f.now + 300 * MS end
			f.timer.new(1, first)
			f.timer.new(1, second)
			local function run(index) f.built[index][2]() return #f.take() end
			helpers.assert_eq(run(1), 1)
			local reported_at = f.now
			helpers.assert_eq(run(2), 1)
			f.now = reported_at + 59999 * MS - 300 * MS
			helpers.assert_eq(run(1), 0)
			f.now = reported_at + 60000 * MS - 300 * MS
			helpers.assert_eq(run(1), 1)
			helpers.assert_eq(#f.phases, 4, "a silenced hold is still counted")
		end)
	end)

	helpers.it("keeps the longest hold, the first of equals, and hands out a copy", function()
		with_capture(function(logger, f)
			local function shorter() f.now = f.now + 400 * MS end
			local function longest() f.now = f.now + 700 * MS end
			local function equal() f.now = f.now + 700 * MS end
			for _, fn in ipairs({ shorter, longest, equal, shorter }) do
				f.timer.new(1, fn)
				f.built[#f.built][2]()
			end
			local worst = logger.worst_timer_hold()
			helpers.assert_eq(worst, { ms = 700.0, site = site_of(longest) })
			worst.ms = 1
			helpers.assert_eq(logger.worst_timer_hold().ms, 700.0)
		end)
	end)
end)

helpers.describe("logger hold measurement and site", function()
	helpers.it("measures nothing when the clock fails at either end", function()
		for _, failure in ipairs({ function() error("clock") end, function() return "late" end }) do
			for failing = 1, 2 do
				with_capture(function(logger, f)
					local reads, ran = 0, false
					f.clock = function()
						reads = reads + 1
						if reads == failing then return failure() end
						return f.now
					end
					f.hold(5000, function() ran = true end)
					helpers.assert_eq(ran, true)
					helpers.assert_eq(f.take(), {})
					helpers.assert_nil(logger.worst_timer_hold())
				end)
			end
		end
	end)

	helpers.it("names the owner's function behind the scheduler's own closure", function()
		with_capture(function(_, f)
			local owner = function() f.now = f.now + 300 * MS end
			local build = assert(load("local wrapped, helper = ...\nlocal function log() end\n"
				.. "return function() log() if helper then helper() end wrapped() end",
				"@core/events/timer_scheduler.lua"))
			f.timer.new(1, build(owner))
			f.built[#f.built][2]()
			helpers.assert_contains(f.take()[1], "callback (" .. site_of(owner) .. ").")
			local own = assert(load("local text = ...\nreturn function() return text end",
				"@core/events/timer_scheduler.lua"))("no function upvalue")
			f.timer.new(1, own)
			f.clock = function() f.now = f.now + 300 * MS return f.now end
			f.built[#f.built][2]()
			f.clock = nil
			helpers.assert_contains(f.take()[1], "callback (core/events/timer_scheduler.lua:2).")
		end)
	end)
end)

helpers.describe("logger modal wait", function()
	helpers.it("returns every result, raises the same error, and refuses a missing function", function()
		with_capture(function(logger)
			local result = table.pack(logger.run_modal(function(...) return nil, ..., nil end, "a"))
			helpers.assert_eq({ result.n, result[2] }, { 3, "a" })
			local raised = {}
			local ok, err = pcall(logger.run_modal, function() error(raised) end)
			helpers.assert_eq({ ok, err == raised }, { false, true })
			ok, err = pcall(function() logger.run_modal("dialog") end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err:match("([%w_]+%.lua):%d+: (.*)$"), "test_capture_figures.lua", err)
			helpers.assert_contains(err, "Logger.run_modal: a function is required")
		end)
	end)

	helpers.it("subtracts exactly the wait, also when the dialog raises", function()
		with_capture(function(logger, f)
			f.hold(200, function()
				logger.run_modal(function() f.now = f.now + 3000 * MS end)
				pcall(logger.run_modal, function() f.now = f.now + 4000 * MS error("closed") end)
				f.now = f.now + 49 * MS
			end)
			helpers.assert_eq(f.take(), {})
			f.hold(200, function()
				logger.run_modal(function() f.now = f.now + 3000 * MS end)
				f.now = f.now + 50 * MS
			end)
			helpers.assert_contains(f.take()[1], "Main-thread hold of 250 ms", "earlier waits are not subtracted again")
		end)
	end)

	helpers.it("subtracts nothing when the clock fails, stops or runs backwards", function()
		for _, readings in ipairs({ { "raise", 1 }, { "x", 1 }, { 1, "raise" }, { 1, "x" }, { 2, 1 } }) do
			with_capture(function(logger, f)
				f.hold(300, function()
					local reads = 0
					f.clock = function()
						reads = reads + 1
						if readings[reads] == "raise" then error("clock") end
						return type(readings[reads]) == "number" and f.now + readings[reads] * 1000 * MS or "x"
					end
					helpers.assert_eq(logger.run_modal(function() return "answer" end), "answer")
					f.clock = nil
				end)
				helpers.assert_contains(f.take()[1], "Main-thread hold of 300 ms")
			end)
		end
	end)
end)

helpers.describe("logger callback accounting", function()
	helpers.it("sums each site, most time first, then by name", function()
		with_capture(function(logger, f)
			local function busy() f.now = f.now + 30 * MS end
			local function tied_a() f.now = f.now + 10 * MS end
			local function tied_b() f.now = f.now + 5 * MS end
			local function waiting()
				logger.run_modal(function() f.now = f.now + 900 * MS end)
				f.now = f.now + 2 * MS
			end
			local function run(fn)
				f.timer.new(1, fn)
				f.built[#f.built][2]()
			end
			run(busy)
			logger.begin_callback_accounting()
			for _, fn in ipairs({ tied_a, tied_b, tied_b, waiting, busy }) do run(fn) end
			local sites = logger.end_callback_accounting()
			run(busy)
			helpers.assert_eq(sites, {
				{ site = site_of(busy), count = 1, ms = 30.0 }, { site = site_of(tied_a), count = 1, ms = 10.0 },
				{ site = site_of(tied_b), count = 2, ms = 10.0 }, { site = site_of(waiting), count = 1, ms = 2.0 },
			})
			logger.begin_callback_accounting()
			run(tied_b)
			helpers.assert_eq(logger.end_callback_accounting(), { { site = site_of(tied_b), count = 1, ms = 5.0 } },
				"a second window starts from nothing")
		end)
	end)

	helpers.it("never counts a negative time, nor a callback whose end cannot be read", function()
		with_capture(function(logger, f)
			logger.begin_callback_accounting()
			local function backwards() f.now = f.now - 10 * MS end
			f.timer.new(1, backwards)
			f.built[1][2]()
			for _, failure in ipairs({ function() error("clock") end, function() return "x" end }) do
				f.hold(1, function() f.clock = failure end)
				f.clock = nil
			end
			helpers.assert_eq(logger.end_callback_accounting(), { { site = site_of(backwards), count = 1, ms = 0.0 } })
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("refuses a second window and a close without one, at the caller's line", function()
		with_capture(function(logger)
			local ok, err = pcall(function() logger.end_callback_accounting() end)
			helpers.assert_eq({ ok, err:match("([%w_]+%.lua):%d+: (.*)$") }, { false, "test_capture_figures.lua",
				"Logger.end_callback_accounting: no accounting window is open" })
			logger.begin_callback_accounting()
			ok, err = pcall(function() logger.begin_callback_accounting() end)
			helpers.assert_eq({ ok, err:match("([%w_]+%.lua):%d+: (.*)$") }, { false, "test_capture_figures.lua",
				"Logger.begin_callback_accounting: an accounting window is already open" })
			helpers.assert_eq(logger.end_callback_accounting(), {})
		end)
	end)

	helpers.it("logs its own failure instead of losing the timer", function()
		with_capture(function(logger, f)
			logger.begin_callback_accounting()
			f.recent = {}
			f.hold(300, function() logger.end_callback_accounting() logger.begin_callback_accounting() end)
			local lines = f.take()
			helpers.assert_eq(#lines, 1)
			helpers.assert_contains(lines[1], "[ERROR] [runtime] Slow timer callback report failed: ")
		end)
	end)
end)

helpers.describe("logger shell timing", function()
	helpers.it("returns the native results, trailing values included, and times the fork", function()
		with_capture(function(_, f)
			local result = table.pack(f.native.execute("/bin/ls /Users/zoe", true))
			helpers.assert_eq(result.n, 4)
			helpers.assert_eq({ result[1], result[3], result[4] }, { "out", "exit", 3 })
			helpers.assert_eq(f.executed, { "/bin/ls /Users/zoe", true })
			helpers.assert_eq(f.phases, { { "shell.ls", 45.0 } })
		end)
		with_capture(function(_, f)
			helpers.assert_eq(select("#", f.native.execute("ls")), 4)
			helpers.assert_eq(f.phases, {}, "no clock, no phase")
		end, function(native) native.timer = {} end)
	end)

	helpers.it("names a plain program only", function()
		with_capture(function(_, f)
			for _, case in ipairs({
				{ "uname", "uname" }, { "  /usr/bin/uname -m", "uname" }, { "LC_ALL=C sort x", "sort" },
				{ "A=1 B=2 /bin/date", "date" }, { "A=1", "other" }, { "", "other" }, { "   ", "other" }, { nil, "other" },
				{ "'/opt/my tool' x", "other" }, { "$HOME/run", "other" }, { "a-b_c.d2", "a-b_c.d2" }, { "/bin/", "other" },
				{ string.rep("a", 24), string.rep("a", 24) }, { string.rep("a", 25), "other" },
			}) do
				f.phases = {}
				f.native.execute(case[1])
				helpers.assert_eq(f.phases[1][1], "shell." .. case[2], tostring(case[1]))
			end
		end)
	end)
end)

helpers.describe("logger console tee", function()
	helpers.it("prints unchanged and saves each non-empty line, without the logger's own", function()
		with_capture(function(logger, f)
			f.writes = {}
			print("a", nil, 3)
			print("one\n\ntwo")
			print()
			print("")
			helpers.assert_eq({ f.printed[1].n, f.printed[1][1], f.printed[1][3] }, { 3, "a", 3 })
			helpers.assert_eq({ #f.printed, f.printed[3].n }, { 4, 0 })
			local saved = {}
			for index, text in ipairs(f.writes) do saved[index] = text:sub(25) end
			helpers.assert_eq(saved, { "[CONSOLE] [console] a\tnil\t3\n", "[CONSOLE] [console] one\n",
				"[CONSOLE] [console] two\n" })
			f.writes = {}
			logger.info("t", "own line")
			helpers.assert_eq(#f.writes, 1)
			print("after")
			helpers.assert_eq(#f.writes, 2)
		end)
	end)

	helpers.it("saves the first foreign line even when the logger has written nothing yet", function()
		with_capture(function(_, f)
			print("early traceback")
			helpers.assert_eq(f.installed, {})
			helpers.assert_eq(f.writes[#f.writes]:sub(25), "[CONSOLE] [console] early traceback\n")
		end, function(native) native.initial_level = "ERROR" end)
	end)

	helpers.it("queues the line once the native worker owns the file", function()
		with_capture(function(logger, f)
			logger.start_async_sink({})
			f.writes = {}
			print("traceback /Users/PrivateUser/x")
			helpers.assert_eq(f.enqueued, { "info [CONSOLE] [console] traceback /Users/PrivateUser/x" })
			helpers.assert_eq(f.writes, {})
			helpers.assert_nil(logger.async_sink_status().last_error)
			for _, case in ipairs({
				{ function() return nil, "queue full" end, "queue full" }, { function() error("raised", 0) end, "raised" },
			}) do
				f.enqueue = case[1]
				print("lost")
				helpers.assert_eq(logger.async_sink_status().last_error, case[2])
			end
		end)
	end)

	helpers.it("stamps a teed line like every other one", function()
		with_capture(function(_, f)
			f.writes = {}
			print("x")
			helpers.assert_eq(f.writes[1]:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d:%d%d%d %[CONSOLE%]") ~= nil, true)
		end)
	end)
end)

return true

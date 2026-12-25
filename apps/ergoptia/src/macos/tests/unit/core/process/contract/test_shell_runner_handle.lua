--- tests/unit/core/process/contract/test_shell_runner_handle.lua

--- ==============================================================================
--- MODULE: Spawned Program Handle
--- DESCRIPTION:
--- What the handle of a spawned program answers in each state, for each answer of
--- the native task: refused, prepared, started, stopping, ended.
---
--- WHY:
--- A program nobody holds any more keeps running, and one that is held for ever
--- blocks the feature that waits for it. The handle is the only proof of either.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.shell_runner_world")

local boom = World.boom
local function refuse() return false end
local function nothing() end

--- Counts the settlements a handle tells.
local function watch(handle)
	local told = { count = 0 }
	helpers.assert_eq(handle.onSettled(function() told.count = told.count + 1 end), true)
	return told
end

helpers.describe("shell runner: a refused spawn", function()
	--- Asserts the whole contract of a handle that never had a program.
	local function assert_inert(handle, f, observer_line)
		helpers.assert_eq({ handle.start(), handle.set_input("x"), handle.close_input(), handle.wasStartAttempted(), handle.isSettled() },
			{ false, false, false, false, true })
		helpers.assert_eq({ handle.terminate() }, { true, "settled" })
		helpers.assert_eq({ handle.onSettled(5), watch(handle).count }, { false, 1 })
		helpers.assert_eq(f.log(), {})
		helpers.assert_eq(handle.onSettled(boom), true)
		helpers.assert_eq({ f.log(), f.took() }, { { observer_line }, {} })
	end
	local OBSERVER = "error spawn.onSettled() observer raised: boom"

	helpers.it("says why, and gives a handle that is already settled", function()
		for _, case in ipairs({
			{ function() end, "error spawn(): refused for 'nil' — executable must be a non-empty string.", "none" },
			{ function(f) f.on.new = boom end, "error spawn(): hs.task.new('/bin/x') returned no task — boom" },
			{ function(f) f.on.new = nothing end, "error spawn(): hs.task.new('/bin/x') returned no task — nil" },
			{ function(f) f.refusal = "no reader" end, "error spawn(): child environment sanitization failed for '/bin/x' — no reader." },
		}) do
			World.with(function(runner, f)
				case[1](f)
				local handle = runner.spawn(not case[3] and "/bin/x" or nil, {})
				helpers.assert_eq(f.log(), { case[2] })
				assert_inert(handle, f, OBSERVER)
				helpers.assert_eq(next(runner._active_tasks), nil)
			end)
		end
	end)

	helpers.it("asks the check of the system curl for that program only", function()
		World.with(function(runner, f)
			assert_inert(runner.spawn("/usr/bin/curl", {}), f, OBSERVER)
			helpers.assert_eq({ f.asked, f.made }, { { "a spawned transfer" }, nil })
			f.curl = true
			helpers.assert_eq(runner.spawn("/usr/bin/curl", {}).start(), true)
			helpers.assert_eq(runner.spawn("/bin/x", {}).start(), true)
			helpers.assert_eq(#f.asked, 2)
		end)
	end)

	helpers.it("admits only a whole frame budget for a protocol", function()
		World.with(function(runner, f)
			local private = "error Private user program native operation refused."
			for _, case in ipairs({ { true, 511 }, { true, 90001 }, { true, 512.5 }, { true, "600" }, { nil, 600 }, { false, 600 } }) do
				local handle = runner.spawn("/bin/x", {}, nil, f.on_chunk, nil, true, case[1], case[2])
				assert_inert(handle, f, private)
				helpers.assert_eq(f.made, nil)
			end
			for _, budget in ipairs({ 512, 513, 90000 }) do
				helpers.assert_eq(runner.spawn("/bin/x", {}, nil, f.on_chunk, nil, true, true, budget).start(), true)
			end
		end)
	end)
end)

helpers.describe("shell runner: the start of a program", function()
	helpers.it("happens once, with the arguments and the environment given", function()
		World.with(function(runner, f)
			local arguments, environment = { "a" }, { HOME = "/h" }
			local handle = runner.spawn("/bin/x", arguments, nil, nil, environment)
			helpers.assert_eq({ f.made.executable, f.made.streaming }, { "/bin/x", false })
			helpers.assert_true(rawequal(f.made.arguments, arguments))
			helpers.assert_true(rawequal(f.sanitized[1], f.task) and rawequal(f.sanitized[2], environment))
			helpers.assert_eq({ handle.wasStartAttempted(), handle.isSettled(), runner._active_tasks[f.task] }, { false, false, true })
			local nested
			f.on.start = function() nested = handle.start(); return 2 end
			helpers.assert_eq({ handle.start(), nested, handle.start(), handle.wasStartAttempted() }, { true, true, true, true })
			helpers.assert_eq({ f.took(), f.log(), handle.isSettled() }, { { "start" }, {}, false })
		end)
	end)

	helpers.it("admits a private program on true or its own task only", function()
		for _, case in ipairs({ { function() return true end, true }, { false, true }, { function() return 2 end, false } }) do
			World.with(function(runner, f)
				f.on.start = case[1] or nil
				helpers.assert_eq(runner.spawn("/bin/x", {}, nil, nil, nil, true).start(), case[2])
				helpers.assert_eq(f.log()[1], not case[2] and "error Private user program native operation refused." or nil)
			end)
		end
	end)

	helpers.it("that is refused lets a program go only once it is proved not to run", function()
		for label, start in pairs({ ["refused to launch /bin/x"] = refuse, ["refused to launch /bin/x "] = nothing, ["failed — boom"] = boom }) do
			World.with(function(runner, f)
				f.on.start, f.on.isRunning = start, refuse
				local handle = runner.spawn("/bin/x", {}, f.on_done)
				local told = watch(handle)
				helpers.assert_eq({ handle.start(), handle.isSettled(), told.count, handle.wasStartAttempted() }, { false, true, 1, true })
				helpers.assert_eq(f.log(), { "error spawn.start(): hs.task:start() " .. label:gsub(" $", "") })
				helpers.assert_eq({ f.took(), next(runner._active_tasks) }, { { "start", "isRunning" }, nil })
				helpers.assert_eq({ handle.start(), f.log() },
					{ false, { "error spawn.start(): exact task is not startable in lifecycle 'terminated' for /bin/x" } })
			end)
		end
		for _, running in ipairs({ boom, nothing, function() return true end, function() return 0 end }) do
			World.with(function(runner, f)
				f.on.start, f.on.isRunning = refuse, running
				local handle = runner.spawn("/bin/x", {}, f.on_done)
				local told = watch(handle)
				helpers.assert_eq({ handle.start(), handle.isSettled(), told.count }, { false, false, 0 })
				helpers.assert_eq({ f.took(), runner._active_tasks[f.task] }, { { "start", "isRunning", "terminate" }, true })
				f.exit(15, "", "")
				helpers.assert_eq({ handle.isSettled(), told.count, #f.done }, { true, 1, 0 })
			end)
		end
	end)

	helpers.it("that is refused takes no input, and says so on the next start", function()
		World.with(function(runner, f)
			f.on.start, f.on.terminate = refuse, refuse
			local handle = runner.spawn("/bin/x", {}, nil, f.on_chunk)
			handle.start()
			f.log()
			f.took()
			helpers.assert_eq({ handle.set_input("x"), handle.close_input(), handle.start(), f.took() }, { false, true, false, {} })
			helpers.assert_eq(f.log(), { "error spawn.set_input(): no writable task exists for /bin/x.",
				"error spawn.start(): exact task is not startable in lifecycle 'start_failed' for /bin/x" })
		end)
	end)
end)

helpers.describe("shell runner: the end of a program", function()
	helpers.it("needs no signal before its start", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {})
			local told = watch(handle)
			helpers.assert_eq({ handle.terminate() }, { true, "settled" })
			helpers.assert_eq({ handle.isSettled(), told.count, f.took(), next(runner._active_tasks) }, { true, 1, {}, nil })
			helpers.assert_eq({ handle.terminate() }, { true, "settled" })
			helpers.assert_eq({ handle.start(), told.count, f.log() },
				{ false, 1, { "error spawn.start(): exact task is not startable in lifecycle 'terminated' for /bin/x" } })
		end)
	end)

	helpers.it("is asked once, then awaited until the exit", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {}, f.on_done, f.on_chunk)
			local told = watch(handle)
			handle.start()
			f.took()
			helpers.assert_eq({ handle.terminate() }, { true, "pending" })
			helpers.assert_eq({ handle.terminate() }, { true, "pending" })
			helpers.assert_eq({ f.took(), handle.isSettled(), told.count, f.write("late", "") }, { { "terminate" }, false, 0, true })
			helpers.assert_eq({ handle.set_input("x"), handle.close_input(), f.took(), #f.chunks }, { false, true, {}, 0 })
			helpers.assert_eq(handle.start(), false)
			helpers.assert_eq(f.log(), { "error spawn.set_input(): no writable task exists for /bin/x.",
				"error spawn.start(): exact task is not startable in lifecycle 'terminating' for /bin/x" })
			f.exit(15, "", "")
			helpers.assert_eq({ handle.isSettled(), told.count, #f.done, next(runner._active_tasks) }, { true, 1, 1, nil })
			helpers.assert_eq({ handle.start(), f.log()[2] },
				{ false, "error spawn.start(): exact task is not startable in lifecycle 'completed' for /bin/x" })
		end)
	end)

	helpers.it("keeps a program that refused the signal, for another try", function()
		for _, case in ipairs({ { refuse, "false" }, { nothing, "nil" }, { boom, "boom" } }) do
			World.with(function(runner, f)
				local handle = runner.spawn("/bin/x", {}, nil, f.on_chunk)
				handle.start()
				f.on.terminate = case[1]
				helpers.assert_eq({ handle.terminate() }, { false, "refused" })
				helpers.assert_eq(f.log(), { "error spawn.terminate(): native task stop failed; retained for retry — " .. case[2] })
				helpers.assert_eq({ handle.isSettled(), runner._active_tasks[f.task], handle.set_input("x") }, { false, true, true })
				f.on.terminate = nil
				helpers.assert_eq({ handle.terminate() }, { true, "pending" })
			end)
		end
	end)
end)

helpers.describe("shell runner: the settlement of a program", function()
	helpers.it("wins over what the signal answers after it", function()
		for _, answer in ipairs({ refuse, boom, function() return true end }) do
			World.with(function(runner, f)
				local handle = runner.spawn("/bin/x", {})
				handle.start()
				f.on.terminate = function() f.exit(15); return answer() end
				helpers.assert_eq({ handle.terminate() }, { true, "settled" })
				helpers.assert_eq(#f.log(), 1, "its exit")
				helpers.assert_eq(handle.start(), false)
				helpers.assert_eq(f.log(), { "error spawn.start(): exact task is not startable in lifecycle 'completed' for /bin/x" })
			end)
		end
	end)

	helpers.it("is told once to each observer, even one that raises or comes meanwhile", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {})
			local order = {}
			handle.onSettled(function() order[#order + 1] = "first"; handle.onSettled(function() order[#order + 1] = "nested" end) end)
			handle.onSettled(boom)
			handle.onSettled(function() order[#order + 1] = "last" end)
			helpers.assert_eq(handle.onSettled("text"), false)
			f.on.start = function() f.exit(0); return { handle.isSettled(), #order } end
			helpers.assert_eq({ handle.start(), order }, { true, { "first", "nested", "last" } })
			helpers.assert_eq(f.log()[2], "error spawn.onSettled() observer raised: boom")
			helpers.assert_eq({ watch(handle).count, #order }, { 1, 3 })
		end)
	end)

	helpers.it("is not settled while its start is still running", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {})
			local told, meanwhile = watch(handle), nil
			f.on.start = function() f.exit(0); meanwhile = { handle.isSettled(), told.count }; return true end
			handle.start()
			helpers.assert_eq({ meanwhile, handle.isSettled(), told.count }, { { false, 0 }, true, 1 })
		end)
	end)
end)

return true

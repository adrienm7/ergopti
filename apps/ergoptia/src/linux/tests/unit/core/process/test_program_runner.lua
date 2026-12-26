--- tests/unit/core/process/test_program_runner.lua

--- ==============================================================================
--- MODULE: One Program And Its Process Group
--- DESCRIPTION:
--- A program the user binds to a gesture or a key: what may start, when it is
--- over (its exit, no process of its group left and its handle closed), and who
--- learns its status. Over a scripted native port: no program starts.
--- ==============================================================================

local h = require("tests.helpers")
local Runner = require("core.process.adapters.program_runner")

local PROGRAM = "/bin/sh"
local ABSENT = "/" .. PROGRAM:reverse()

--- A native port holding one program.
--- @param changes table|nil Fields of the world replaced for the case.
--- @return table world { port, spawns, kills, closes, done, exit = fn(code, signal), alive }
local function native(changes)
	local world = { spawns = {}, kills = {}, closes = 0, alive = true, close_answer = 0 }
	world.process = { close = function(process, callback)
		assert(process == world.process, "its own handle")
		world.closes = world.closes + 1
		world.closed = callback
		if world.on_close then world.on_close(callback) end
		return world.close_answer, world.close_error
	end }
	world.port = {
		fs_stat = function(path) if path == PROGRAM then return { type = "file", mode = 493 } end end,
		kill = function(pid, signal)
			world.kills[#world.kills + 1] = { pid, signal }
			if world.refused then return nil, "EPERM: refused", "EPERM" end
			if not world.alive then return nil, "ESRCH: gone", "ESRCH" end
			return 0
		end,
		spawn = function(executable, options, exited)
			world.spawns[#world.spawns + 1] = { executable, options.args, options.detached, next(options.stdio) }
			world.exit = exited
			if world.on_spawn then world.on_spawn(exited) end
			if world.spawn then return world.spawn() end
			return world.process, 40
		end,
	}
	for name, value in pairs(changes or {}) do world[name] = value end
	return world
end

--- A handle over a world, with what its owner learned.
--- @return table handle, table told { statuses, settled }
local function handle_of(world, options)
	options = options or {}
	local told = { statuses = {}, settled = 0 }
	local handle = Runner.spawn(options.executable or PROGRAM, options.arguments or { "a b", "" }, options.completed or function(...)
		told.statuses[#told.statuses + 1] = { ... }
	end, options.admitted or function() return world.admitted ~= false end, world.port)
	handle.onSettled(function() end)
	return handle, told
end

--- A started handle.
local function started(world, options)
	local handle, told = handle_of(world, options)
	h.assert_eq(handle.start(), true)
	handle.onSettled(function() told.settled = told.settled + 1 end)
	h.assert_eq(told.settled, 0, "a running program is not over")
	return handle, told
end

--- Ends the program and its group, closing at once.
local function finish(world, code, signal)
	world.alive = false
	world.on_close = function(callback) callback() end
	world.exit(code, signal)
end

h.describe("program runner: what may start", function()
	h.it("(program-runner) is an executable file named by its whole path", function()
		local function available(mode, kind, path)
			return Runner.available(path or PROGRAM, { spawn = print, kill = print, fs_stat = function() return { type = kind or "file", mode = mode } end })
		end
		for mode, expected in pairs({ [73] = true, [64] = true, [8] = true, [1] = true, [493] = true, [420] = false, [0] = false, [438] = false, [128] = false, [192] = true, [16] = false, [24] = true, [2] = false, [3] = true }) do
			h.assert_eq(available(mode), expected, "mode " .. mode)
		end
		h.assert_eq({ available(493, "directory"), available("493"), available(nil) }, { false, false, false })
		for _, path in ipairs({ "sh", "", "/bin/s\0h" }) do h.assert_eq(available(493, "file", path), false) end
		h.assert_eq({ Runner.available(nil, native().port), Runner.available(7, native().port) }, { false, false })
		h.assert_eq(Runner.available(PROGRAM, { spawn = print, kill = print, fs_stat = function() error("denied") end }), false)
		h.assert_eq(Runner.available(ABSENT, native().port), false)
	end)

	h.it("(program-runner) needs each native call it makes", function()
		for _, name in ipairs({ "spawn", "fs_stat", "kill" }) do
			local world = native()
			world.port[name] = nil
			h.assert_eq(Runner.available(PROGRAM, world.port), false, name)
			local calls = { spawn = print, fs_stat = print, kill = print }
			h.assert_eq(h.load_module_with_dependency("core.process.adapters.program_runner", "luv", calls).supported(), true)
			calls[name] = nil
			h.assert_eq(h.load_module_with_dependency("core.process.adapters.program_runner", "luv", calls).supported(), false, name)
		end
		local bare = h.load_module_with_dependency("core.process.adapters.program_runner", "luv", false)
		h.assert_eq({ bare.supported(), bare.available("/bin/sh") }, { false, false })
		package.loaded["core.process.adapters.program_runner"] = Runner
		h.assert_eq({ Runner.supported(), Runner.available("/bin/sh") }, { true, true }, "luv itself, without a port")
	end)

	h.it("(program-runner) starts with its exact arguments, a group of its own and no output", function()
		local world, arguments = native(), { "a b", "" }
		started(world, { arguments = arguments })
		h.assert_eq(world.spawns, { { PROGRAM, { "a b", "" }, true } })
		h.assert_true(world.spawns[1][2] ~= arguments, "the caller keeps its own list")
	end)

	h.it("(program-runner) starts and settles with more arguments than unpack can return", function()
		local world, arguments = native(), {}
		for index = 1, 9000 do arguments[index] = "a" .. index end
		h.assert_eq(pcall(unpack, arguments), false, "the list is past the limit")
		local handle, told = started(world, { arguments = arguments })
		h.assert_eq(world.spawns[1][2], arguments)
		finish(world, 0, 0)
		h.assert_eq({ handle.isSettled(), told.settled, #told.statuses }, { true, 1, 1 })
	end)

	h.it("(program-runner) starts nothing for a request it cannot pass on", function()
		for name, options in pairs({ hole = { arguments = { "a", nil, "c" } }, named = { arguments = { x = "a" } }, number = { arguments = { 1 } },
			nul = { arguments = { "a\0" } }, text = { arguments = "a" }, ["no callback"] = { completed = "x" }, absent = { executable = ABSENT },
			refused = { admitted = function() return 1 end }, raising = { admitted = function() error("gone") end } }) do
			local world = native()
			local handle, told = handle_of(world, options)
			h.assert_eq({ handle.start(), #world.spawns, handle.isSettled(), told.settled }, { false, 0, true, 0 }, name)
		end
		local world = native()
		h.assert_eq(Runner.spawn(PROGRAM, nil, print, function() return true end, world.port).start(), false)
	end)

	h.it("(program-runner) starts once, and not after it was ended", function()
		local world = native()
		local handle = started(world)
		h.assert_eq({ handle.start(), #world.spawns }, { false, 1 })
		world = native()
		handle = handle_of(world)
		h.assert_eq({ handle.terminate() }, { true, "settled" })
		h.assert_eq({ handle.start(), #world.spawns, #world.kills }, { false, 0, 0 })
	end)
end)

h.describe("program runner: when it is over", function()
	h.it("(program-runner) tells its status once its group is gone and its handle closed", function()
		for _, case in ipairs({ { 0, 0, 0 }, { 3, 0, 3 }, { 0, 15, 143 } }) do
			local world = native()
			local handle, told = started(world)
			h.assert_eq({ handle.isSettled(), world.closes }, { false, 0 })
			finish(world, case[1], case[2])
			h.assert_eq({ told.statuses, told.settled, handle.isSettled() }, { { { case[3] } }, 1, true })
			h.assert_eq(world.kills, { { -40, 0 } }, "the group is only asked for")
			world.exit(9, 0)
			world.closed()
			h.assert_eq({ #told.statuses, told.settled, world.closes, handle.isSettled() }, { 1, 1, 1, true })
			h.assert_eq({ handle.terminate() }, { true, "settled" })
			h.assert_eq(#world.kills, 1)
		end
	end)

	h.it("(program-runner) waits for the processes the program left", function()
		local world = native()
		local handle, told = started(world)
		world.exit(0, 0)
		h.assert_eq({ handle.isSettled(), world.closes, #told.statuses }, { false, 0, 0 })
		world.alive = false
		h.assert_eq({ handle.isSettled(), world.closes }, { false, 1 })
		h.assert_eq({ handle.isSettled(), world.closes, #world.kills }, { false, 1, 3 }, "one close at a time, one last question")
		world.closed()
		h.assert_eq({ handle.isSettled(), #told.statuses, told.settled }, { true, 1, 1 })
	end)
end)

h.describe("program runner: what the system refuses", function()
	h.it("(program-runner) asks the group again while the system refuses to tell", function()
		local world = native({ refused = true })
		local handle = started(world)
		world.exit(0, 0)
		h.assert_eq({ handle.isSettled(), world.closes }, { false, 0 })
		world.refused = false
		finish(world, 0, 0)
		h.assert_eq(handle.isSettled(), true)
	end)

	h.it("(program-runner) closes again after a refusal, and hears only the last attempt", function()
		for name, refuse in pairs({ answer = function(world) world.close_answer = false end, reason = function(world) world.close_error = "EBUSY" end,
			raise = function(world) world.on_close = function() error("busy") end end }) do
			local world = native({ alive = false })
			local handle, told = started(world)
			refuse(world)
			world.exit(0, 0)
			h.assert_eq({ handle.isSettled(), world.closes, #told.statuses }, { false, 2, 0 }, name)
			local stale = world.closed
			world.close_answer, world.close_error, world.on_close = nil, nil, nil
			h.assert_eq({ handle.isSettled(), world.closes }, { false, 3 }, name)
			stale()
			h.assert_eq(handle.isSettled(), false, name .. ": a refused attempt closes nothing")
			world.closed()
			h.assert_eq({ handle.isSettled(), #told.statuses }, { true, 1 }, name)
		end
	end)

	h.it("(program-runner) admits each success a close answers", function()
		for _, answer in ipairs({ 0, true, "none" }) do
			local world = native({ alive = false, close_answer = answer ~= "none" and answer or nil })
			local handle = started(world)
			world.exit(0, 0)
			world.closed()
			h.assert_eq({ handle.isSettled(), world.closes }, { true, 1 }, tostring(answer))
		end
		local world = native({ alive = false, close_answer = false, on_close = function(callback) callback() end })
		local handle = started(world)
		world.exit(0, 0)
		h.assert_eq(handle.isSettled(), false, "a close that says no closed nothing, whatever it called")
	end)

	h.it("(program-runner) keeps the first exit it was told", function()
		local world = native()
		local handle, told = started(world)
		world.exit(3, 0)
		world.exit(4, 0)
		finish(world, 5, 0)
		h.assert_eq({ handle.isSettled(), told.statuses }, { true, { { 3 } } })
	end)
end)

h.describe("program runner: the program it started", function()
	h.it("(program-runner) names the smallest process there can be", function()
		local world = native()
		world.spawn = function() return world.process, 2 end
		local handle = started(world)
		handle.terminate()
		h.assert_eq(world.kills, { { -2, "sigterm" } })
	end)

	h.it("(program-runner) hears an exit that comes before the start returns", function()
		local world = native({ alive = false, on_spawn = function(exited) exited(5, 0) end, on_close = function(callback) callback() end })
		local handle, told = handle_of(world)
		h.assert_eq({ handle.start(), #told.statuses }, { true, 1 }, "without being asked")
		h.assert_eq({ told.statuses, handle.isSettled() }, { { { 5 } }, true })
	end)

	h.it("(program-runner) starts one program when it is asked again meanwhile", function()
		local handle, again
		local world = native({ on_spawn = function() again = { handle.start(), handle.isSettled() } end })
		handle = handle_of(world)
		h.assert_eq({ handle.start(), again, #world.spawns }, { true, { false, false }, 1 })
	end)

	h.it("(program-runner) takes any whole process id", function()
		for _, pid in ipairs({ 2, 3, 41 }) do
			local world = native()
			world.spawn = function() return world.process, pid end
			h.assert_eq(handle_of(world).start(), true, tostring(pid))
		end
	end)
end)

h.describe("program runner: ending it", function()
	h.it("(program-runner) signals the whole group, politely unless asked otherwise", function()
		local world = native()
		local handle, told = started(world)
		h.assert_eq({ handle.terminate() }, { false, "pending" })
		h.assert_eq({ handle.terminate(1) }, { false, "pending" })
		h.assert_eq({ handle.terminate(true) }, { false, "pending" })
		h.assert_eq(world.kills, { { -40, "sigterm" }, { -40, "sigterm" }, { -40, "sigkill" } })
		finish(world, 0, 15)
		h.assert_eq({ told.statuses, told.settled }, { {}, 1 }, "an ended program reports no status")
	end)

	h.it("(program-runner) knows at once that a group was already gone", function()
		local world = native({ alive = false, on_close = function(callback) callback() end })
		local handle = started(world)
		h.assert_eq({ handle.terminate() }, { false, "pending" }, "its exit is still to come")
		local kills = #world.kills
		world.exit(0, 0)
		h.assert_eq({ handle.isSettled(), #world.kills }, { true, kills })
		world = native({ refused = true })
		handle = started(world)
		h.assert_eq({ handle.terminate() }, { false, "refused" })
	end)

	h.it("(program-runner) settles in the call that finds the group gone", function()
		local world = native({ on_close = function(callback) callback() end })
		local handle = started(world)
		world.exit(0, 0)
		world.port.kill = function(_, signal)
			if signal == 0 then return 0 end
			return nil, "ESRCH: gone", "ESRCH"
		end
		h.assert_eq({ handle.terminate() }, { true, "settled" })
	end)

	h.it("(program-runner) ends a program whose binding went away while it started", function()
		local world = native()
		world.on_spawn = function() world.admitted = false end
		local handle = handle_of(world)
		h.assert_eq({ handle.start(), world.kills }, { false, { { -40, "sigterm" } } })
		world = native()
		handle = handle_of(world)
		world.on_spawn = function() handle.terminate() end
		h.assert_eq({ handle.start(), world.kills }, { false, { { -40, "sigterm" } } })
	end)

	h.it("(program-runner) tells nobody the status of a binding that went away", function()
		local world = native()
		local _, told = started(world)
		world.admitted = false
		finish(world, 0, 0)
		h.assert_eq({ told.statuses, told.settled }, { {}, 1 })
		world = native()
		local handle = started(world, { completed = function() error("late") end })
		finish(world, 0, 0)
		h.assert_eq(handle.isSettled(), true, "an owner that raises holds nothing back")
	end)
end)

h.describe("program runner: a start that fails", function()
	h.it("(program-runner) is over when the system refused it", function()
		for _, answer in ipairs({ "nil", false }) do
			local world = native({ spawn = function() if answer == "nil" then return nil, "ENOENT" end; return false end })
			local handle, told = handle_of(world)
			h.assert_eq({ handle.start(), handle.isSettled(), told.statuses }, { false, true, {} })
			h.assert_eq({ handle.start(), #world.spawns }, { false, 1 })
			h.assert_eq({ handle.terminate() }, { true, "settled" })
		end
	end)

	h.it("(program-runner) tells an observer that came during the refused start", function()
		local world, told = native(), 0
		local handle = handle_of(world)
		world.spawn = function()
			h.assert_eq(handle.isSettled(), false, "neither started nor refused yet")
			handle.onSettled(function() told = told + 1 end)
			return nil
		end
		handle.start()
		h.assert_eq(told, 1)
	end)

	h.it("(program-runner) stays unknown when it raised or gave no process id", function()
		local world = native({ spawn = function() error("denied") end })
		local handle = handle_of(world)
		h.assert_eq({ handle.start(), handle.isSettled() }, { false, false })
		h.assert_eq({ handle.terminate() }, { false, "pending" })
		for _, pid in ipairs({ "40", 1.5, 0, 1, -3, "none" }) do
			world = native()
			world.spawn = function() return world.process, pid ~= "none" and pid or nil end
			handle = handle_of(world)
			h.assert_eq({ handle.start(), handle.isSettled(), #world.kills }, { false, false, 0 }, "process id " .. tostring(pid))
			h.assert_eq({ handle.terminate() }, { false, "pending" })
		end
	end)

	h.it("(program-runner) tells each observer once, and one that is late at once", function()
		local world, order = native(), {}
		local handle = started(world)
		h.assert_eq(handle.onSettled("x"), false)
		h.assert_eq(handle.onSettled(function() order[#order + 1] = "first"; error("late") end), true)
		handle.onSettled(function() order[#order + 1] = "second" end)
		finish(world, 0, 0)
		handle.isSettled()
		h.assert_eq(order, { "first", "second" })
		h.assert_eq(handle.onSettled(function() order[#order + 1] = "after" end), true)
		h.assert_eq(order[3], "after")
	end)
end)

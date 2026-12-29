--- tests/unit/gestures/engine/programs/test_program_owner_emitting.lua

--- ==============================================================================
--- MODULE: A Private User Program Run by a Gesture
--- DESCRIPTION:
--- The program policy of the gestures: a POSIX command line is run with its
--- arguments, watched every retry period, stopped after the deadline and its
--- failure is logged.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.shim"
local RUNNER = "core.process.adapters.program_runner"

--- Runs a body against the program owner over controlled native ports.
--- @param stubs table { runner_module, luv } replacing the production ones.
--- @param body function Receives the module and the world.
local function with_owner(stubs, body)
	local world = { logs = {}, spawned = {}, timers = {} }
	local log = helpers.make_logger_stub()
	log.error = function(tag, pattern, ...)
		world.logs[#world.logs + 1] = tag .. ": " .. string.format(pattern, ...)
	end
	world.ports = {
		runner = { spawn = function(executable, arguments, completed)
			local handle = { settled = false, terminated = 0 }
			function handle.start() return true end
			function handle.isSettled() return handle.settled end
			function handle.terminate() handle.terminated = handle.terminated + 1 end
			function handle.onSettled(callback) handle.notify = callback; return true end
			handle.executable, handle.arguments, handle.completed = executable, arguments, completed
			world.spawned[#world.spawned + 1] = handle
			return handle
		end },
		native = {
			new_timer = function() return {} end,
			timer_start = function(_, delay, repeating, callback)
				world.timers[#world.timers + 1] = { delay = delay, repeating = repeating, tick = callback }
				return 0
			end,
			timer_stop = function() return 0 end,
			close = function(_, callback) callback(); return 0 end,
		},
	}
	local names = { LOGGER, RUNNER, "luv", "gestures.engine.program_owner" }
	local saved, saved_preload = {}, package.preload.luv
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	package.loaded[LOGGER] = log
	if stubs.runner then package.loaded[RUNNER] = stubs.runner end
	if stubs.luv ~= nil then
		package.loaded.luv = stubs.luv or nil
		if not stubs.luv then package.preload.luv = function() error("no luv here") end end
	end
	local ok, err = pcall(function()
		body(helpers.load_module("gestures.engine.program_owner"), world)
	end)
	package.preload.luv = saved_preload
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- A capture answering the persisted binding of one program.
local function capture(executable, arguments)
	local value = require("core.text.engine.json").encode({ version = 1, executable = executable,
		arguments = arguments or { "--flag" } })
	return function() return value, function() return true end end
end

helpers.describe("gesture programs: when they can run (program-owner)", function()
	local supported = { supported = function() return true end }
	local timers = { new_timer = function() end }

	helpers.it("needs a native process runner and native timers", function()
		local cases = {
			{ supported, timers, true },
			{ { supported = function() return false end }, timers, false },
			{ supported, false, false },
			{ supported, {}, false },
		}
		for index, case in ipairs(cases) do
			with_owner({ runner = case[1], luv = case[2] }, function(programs)
				helpers.assert_eq(programs.available(), case[3], "case " .. index)
			end)
		end
	end)
end)

helpers.describe("gesture programs: one bounded run (program-owner)", function()
	helpers.it("is built over the native runner and timers when no ports are given", function()
		with_owner({}, function(programs)
			local owner = programs.new(capture("/opt/tool"))
			helpers.assert_eq(owner.has_pending(), false)
			helpers.assert_eq(owner.stop(), true)
		end)
	end)

	helpers.it("runs the bound program and watches it every retry period", function()
		with_owner({}, function(programs, world)
			local owner = programs.new(capture("/opt/tool", { "--flag", "two words" }), world.ports)
			helpers.assert_eq(owner.run("swipe"), true)
			local handle = world.spawned[1]
			helpers.assert_eq(handle.executable, "/opt/tool")
			helpers.assert_eq(handle.arguments, { "--flag", "two words" })
			helpers.assert_eq(world.timers[1].delay, 500)
			helpers.assert_eq(world.timers[1].repeating, 500)
		end)
	end)

	helpers.it("stops the program once its deadline has passed, not before", function()
		with_owner({}, function(programs, world)
			programs.new(capture("/opt/tool"), world.ports).run("swipe")
			local handle, timer = world.spawned[1], world.timers[1]
			for _ = 1, 19 do timer.tick() end
			helpers.assert_eq(handle.terminated, 0, "9.5 s is inside the 10 s deadline")
			timer.tick()
			helpers.assert_eq(handle.terminated, 1)
		end)
	end)

	helpers.it("logs a program that exits with a failure, and only that", function()
		for _, status in ipairs({ 0, 7 }) do
			with_owner({}, function(programs, world)
				local owner = programs.new(capture("/opt/tool"), world.ports)
				owner.run("swipe")
				local handle = world.spawned[1]
				handle.completed(status)
				handle.settled = true
				handle.notify()
				helpers.assert_eq(owner.has_pending(), false)
				helpers.assert_eq(world.logs, status == 0 and {}
					or { "gestures.engine.program_owner: Private user program exited with status 7." })
			end)
		end
	end)

	helpers.it("refuses a program named by a Windows path", function()
		with_owner({}, function(programs, world)
			helpers.assert_eq(programs.new(capture("C:\\tool.exe"), world.ports).run("swipe"), false)
			helpers.assert_eq(#world.spawned, 0)
		end)
	end)
end)

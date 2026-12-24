--- tests/unit/ai/adapters/test_native_python_probe_retirement_answers.lua

--- ==============================================================================
--- MODULE: Retained Python Header Probe Retirement Answers And Admission Edges
--- DESCRIPTION:
--- Pins what the probe answers while its task or timer is not yet retired, and
--- the exact limits of its admission.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAMESPACE = "/home/me/python/cpython/"
local CANDIDATE = NAMESPACE .. "bin/python3.12"
local ARM_HEADER = "cf fa ed fe 0c 00 00 01 00 00 00 00 02 00 00 00"

local SCOPE = { "ai.adapters.native_python_probe", "ai.adapters.python_interpreter", "core.fs.adapters.file_system",
	"core.process.adapters.shell_runner", "core.process.adapters.task_lifecycle", "core.events.timer_scheduler",
	"ai.engine.bootstrap.retry_generated", "core.logger.engine.logger" }

--- Runs body over a probe whose native ports are scripted by `world`.
local function with_probe(body, options)
	helpers.with_stub_scope(SCOPE, function()
		local world = { clock = 100, spawns = {}, started = 0, terminated = 0, timers = {}, resolved = {},
			resolutions = 0, errors = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function() world.errors = world.errors + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		if options and options.budget then
			package.loaded["ai.engine.bootstrap.retry_generated"] = { admission_seconds = options.budget }
		end
		package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function()
			if world.vanished then return nil, "absent" end
			return { mode = "file", permissions = "rwxr-xr-x", dev = 1, ino = world.ino or 2,
				size = world.size or 100, modification = 3, change = 4 }, "ok"
		end }
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, _, done)
			local handle = { done = done, settled = world.born_settled == true }
			handle.isSettled = function() return handle.settled end
			handle.onSettled = function(observer)
				handle.observer = observer
				if world.observe_at_once then observer() end
				return true
			end
			world.spawns[#world.spawns + 1] = handle
			if world.spawn_hook then world.spawn_hook() end
			return handle
		end }
		package.loaded["core.process.adapters.task_lifecycle"] = {
			start = function()
				world.started = world.started + 1
				if world.start_hook then world.start_hook() end
				return true
			end,
			terminate = function()
				world.terminated = world.terminated + 1
				return true
			end,
		}
		package.loaded["core.events.timer_scheduler"] = {
			now_ns = function()
				if world.first_reading then
					local reading = world.first_reading
					world.first_reading = nil
					return reading
				end
				return world.clock and world.clock * 1e9
			end,
			after = function(delay, fn)
				local timer = { delay = delay, fn = fn, cancels = 0 }
				world.timers[#world.timers + 1] = timer
				if world.after_hook then world.after_hook() end
				if world.after_result then return world.after_result, true end
				return timer, true
			end,
			onSettled = function(timer, observer)
				timer.observer = observer
				return true
			end,
			cancel = function(timer)
				if world.cancel_refused then return false end
				timer.cancels = timer.cancels + 1
				if world.cancel_notifies and timer.cancels < 3 then timer.observer() end
				return true
			end,
		}
		package.loaded["ai.adapters.native_python_probe"] = nil
		helpers.load_with_stubs("ai.adapters.native_python_probe")
		hs.fs.pathToAbsolute = function(path)
			world.resolutions = world.resolutions + 1
			if world.resolve_hook then world.resolve_hook() end
			return world.resolved[path] or path
		end
		body(require("ai.adapters.native_python_probe"), world)
	end)
end

local function get(probe, remaining, deadline)
	return probe.get(CANDIDATE, NAMESPACE, "arm64", remaining, deadline)
end

local function finish(world, index)
	local handle = world.spawns[index or #world.spawns]
	handle.settled = true
	handle.done(0, ARM_HEADER, "")
end

helpers.describe("native header probe retirement answers", function()
	helpers.it("answers unretired while the start is still dispatching", function()
		with_probe(function(probe, world)
			local answer
			world.start_hook = function() answer = probe.cancel() end
			get(probe)
			helpers.assert_eq(answer, false)
		end)
	end)

	helpers.it("answers unretired while the timer refuses to cancel", function()
		with_probe(function(probe, world)
			get(probe)
			world.cancel_refused = true
			world.spawns[1].settled = true
			helpers.assert_eq(probe.cancel(), false)
			world.cancel_refused = false
			helpers.assert_eq(probe.cancel(), true)
		end)
	end)

	helpers.it("releases a settled task when only the deadline timer reports", function()
		with_probe(function(probe, world)
			get(probe)
			world.spawns[1].settled = true
			world.timers[1].fn()
			helpers.assert_nil(next(probe._active_tasks))
		end)
	end)

	helpers.it("does not keep a non table answer as its timer", function()
		with_probe(function(probe, world)
			world.after_result = 5
			get(probe)
			world.spawns[1].settled = true
			helpers.assert_eq(probe.cancel(), true)
		end)
	end)

	helpers.it("refuses a non function observer while pending", function()
		with_probe(function(probe, world)
			get(probe)
			helpers.assert_eq(probe.onSettled("x"), false)
			finish(world)
			helpers.assert_eq(world.errors, 0)
		end)
	end)

	helpers.it("logs nothing for an observer that succeeds", function()
		with_probe(function(probe, world)
			get(probe)
			probe.onSettled(function() end)
			finish(world)
			helpers.assert_eq(world.errors, 0)
		end)
	end)
end)

helpers.describe("native header probe admission edges", function()
	helpers.it("admits a sub second remainder", function()
		with_probe(function(probe, world)
			get(probe, 0.5)
			helpers.assert_eq(world.timers[1].delay, 0.5)
		end)
	end)

	helpers.it("admits nothing when the entry clock is infinite", function()
		with_probe(function(probe, world)
			world.first_reading = math.huge
			helpers.assert_nil(get(probe))
			helpers.assert_eq(#world.spawns, 0)
		end)
	end)

	helpers.it("does not read the file once the deadline is reached", function()
		for _, deadline in ipairs({ 100, 99 }) do
			with_probe(function(probe, world)
				helpers.assert_nil(get(probe, nil, deadline))
				helpers.assert_eq(world.resolutions, 0, tostring(deadline))
			end)
		end
	end)

	helpers.it("accepts odd inode and size numbers and a zero inode", function()
		for _, case in ipairs({ { 3, 101 }, { 0, 100 } }) do
			with_probe(function(probe, world)
				world.ino, world.size = case[1], case[2]
				get(probe)
				helpers.assert_eq(#world.spawns, 1, "inode " .. case[1])
			end)
		end
	end)

	helpers.it("drops the previous proof when it starts probing a changed file", function()
		with_probe(function(probe, world)
			get(probe)
			finish(world)
			world.size = 200
			helpers.assert_eq(select(2, get(probe)), "pending")
			world.timers[2].fn()
			finish(world)
			world.size = 100
			helpers.assert_eq(select(2, get(probe)), "pending", "the first proof must not come back")
			helpers.assert_eq(#world.spawns, 3)
		end)
	end)
end)

return true

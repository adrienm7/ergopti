--- tests/unit/ai/adapters/test_native_python_probe_ownership.lua

--- ==============================================================================
--- MODULE: Retained Python Header Probe Ownership
--- DESCRIPTION:
--- Drives the probe over controlled task, timer, clock and file ports and pins
--- its input admission, snapshot, header parsing, deadline arithmetic, caching,
--- retirement and observer behaviour.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAMESPACE = "/home/me/python/cpython/"
local CANDIDATE = NAMESPACE .. "bin/python3.12"
local ARM_HEADER = "cf fa ed fe 0c 00 00 01 00 00 00 00 02 00 00 00"

local SCOPE = { "ai.adapters.native_python_probe", "ai.adapters.python_interpreter", "core.fs.adapters.file_system",
	"core.process.adapters.shell_runner", "core.process.adapters.task_lifecycle", "core.events.timer_scheduler",
	"core.logger.engine.logger" }

--- Runs body over a probe whose every native port is scripted by `world`.
local function with_probe(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { clock = 100, spawns = {}, started = {}, terminated = {}, timers = {}, errors = 0,
			attributes = { mode = "file", permissions = "rwxr-xr-x", dev = 1, ino = 2, size = 100,
				modification = 3, change = 4 }, status = "ok", absolute = CANDIDATE,
			start_result = true, terminate_result = true, committed = true, cancel_result = true,
			handle_observed = true, timer_observed = true }
		local logger = helpers.make_logger_stub()
		logger.error = function() world.errors = world.errors + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function(path)
			if world.classify_raise then error("refused") end
			world.classified = path
			local copy = {}
			for key, value in pairs(world.attributes) do copy[key] = value end
			return copy, world.status
		end }
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(path, args, done, chunk, env, private)
			if world.spawn_raise then error("refused") end
			if world.spawn_result then return world.spawn_result end
			local handle = { path = path, args = args, done = done, private = private, settled = false,
				observers = {} }
			handle.isSettled = function()
				if world.settled_raise then error("refused") end
				return handle.settled
			end
			handle.onSettled = function(observer)
				if world.handle_register_raise then error("refused") end
				handle.observers[#handle.observers + 1] = observer
				return world.handle_observed
			end
			world.spawns[#world.spawns + 1] = handle
			return handle
		end }
		package.loaded["core.process.adapters.task_lifecycle"] = {
			start = function(handle, label)
				world.started[#world.started + 1] = { handle, label }
				if world.start_hook then world.start_hook(handle) end
				if world.start_raise then error("refused") end
				return world.start_result
			end,
			terminate = function(handle, label)
				world.terminated[#world.terminated + 1] = { handle, label }
				if world.terminate_raise then error("refused") end
				return world.terminate_result
			end,
		}
		package.loaded["core.events.timer_scheduler"] = {
			now_ns = function()
				if world.clock_raise then error("refused") end
				return world.clock and world.clock * 1e9
			end,
			after = function(delay, fn)
				if world.after_raise then error("refused") end
				if world.after_result ~= nil then return world.after_result, world.committed end
				local timer = { delay = delay, fn = fn, cancels = 0 }
				world.timers[#world.timers + 1] = timer
				return timer, world.committed
			end,
			onSettled = function(timer, observer)
				timer.observer = observer
				return world.timer_observed
			end,
			cancel = function(timer)
				timer.cancels = timer.cancels + 1
				if world.cancel_raise then error("refused") end
				return world.cancel_result
			end,
		}
		package.loaded["ai.adapters.native_python_probe"] = nil
		helpers.load_with_stubs("ai.adapters.native_python_probe")
		hs.fs.pathToAbsolute = function()
			if world.absolute_raise then error("refused") end
			return world.absolute
		end
		body(require("ai.adapters.native_python_probe"), world)
	end)
end

local function get(probe, remaining, deadline)
	return probe.get(CANDIDATE, NAMESPACE, "arm64", remaining, deadline)
end

--- Physically settles the latest spawned probe with the given completion.
local function finish(world, status, stdout, stderr)
	local handle = world.spawns[#world.spawns]
	handle.settled = true
	handle.done(status or 0, stdout or ARM_HEADER, stderr or "")
end

helpers.describe("native header probe admission", function()
	helpers.it("refuses every malformed candidate, namespace or architecture without probing", function()
		with_probe(function(probe, world)
			local cases = {
				{ 5, NAMESPACE, "arm64" }, { CANDIDATE, 5, "arm64" }, { CANDIDATE, "home/me/", "arm64" },
				{ "home/me/x", "home/me/", "arm64" }, { CANDIDATE, NAMESPACE:sub(1, -2), "arm64" },
				{ "/other/python", NAMESPACE, "arm64" }, { CANDIDATE .. "\0", NAMESPACE, "arm64" },
				{ NAMESPACE .. "\0/python", NAMESPACE .. "\0/", "arm64" }, { CANDIDATE, NAMESPACE, "i386" },
				{ CANDIDATE, NAMESPACE, nil },
			}
			for index, case in ipairs(cases) do
				local results = table.pack(probe.get(case[1], case[2], case[3]))
				helpers.assert_eq(results.n, 1, "case " .. index)
				helpers.assert_nil(results[1])
			end
			helpers.assert_eq(#world.spawns, 0)
		end)
	end)

	helpers.it("accepts x86_64 as an architecture", function()
		with_probe(function(probe, world)
			probe.get(CANDIDATE, NAMESPACE, "x86_64")
			helpers.assert_eq(#world.spawns, 1)
		end)
	end)

	helpers.it("arms the timer with the smallest of budget, caller remainder and original deadline", function()
		for _, case in ipairs({ { nil, nil, 30 }, { 5, nil, 5 }, { 100, nil, 30 }, { nil, 110, 10 },
			{ nil, 1000, 30 }, { 5, 103, 3 }, { 2, 110, 2 } }) do
			with_probe(function(probe, world)
				get(probe, case[1], case[2])
				helpers.assert_eq(world.timers[1].delay, case[3])
			end)
		end
	end)

	helpers.it("refuses an unusable remainder, original deadline or clock", function()
		local cases = { { 0 }, { -1 }, { math.huge }, { 0 / 0 }, { "5" }, { nil, 0 }, { nil, -1 }, { nil, math.huge },
			{ nil, "x" }, { nil, 100 }, { nil, 99 } }
		for index, case in ipairs(cases) do
			with_probe(function(probe, world)
				helpers.assert_nil(get(probe, case[1], case[2]), "case " .. index)
				helpers.assert_eq(#world.spawns, 0, "case " .. index)
			end)
		end
		for _, arrange in ipairs({ function(w) w.clock = false end, function(w) w.clock = -1 end,
			function(w) w.clock = math.huge end, function(w) w.clock = 0 / 0 end, function(w) w.clock_raise = true end }) do
			with_probe(function(probe, world)
				arrange(world)
				helpers.assert_nil(get(probe))
				helpers.assert_eq(#world.spawns, 0)
			end)
		end
		with_probe(function(probe, world)
			world.clock = 0
			get(probe)
			helpers.assert_eq(#world.spawns, 1, "a zero clock is a valid origin")
		end)
	end)

	helpers.it("refuses a snapshot that is not an exact private executable file", function()
		local cases = {
			function(w) w.absolute_raise = true end,
			function(w) w.absolute = 5 end,
			function(w) w.absolute = "/elsewhere/python" end,
			function(w) w.classify_raise = true end,
			function(w) w.status = "absent" end,
			function(w) w.attributes = {} end,
			function(w) w.attributes.mode = "link" end,
			function(w) w.attributes.permissions = nil end,
			function(w) w.attributes.permissions = "rw-r--r--" end,
			function(w) w.attributes.dev = "1" end,
			function(w) w.attributes.dev = 0 / 0 end,
			function(w) w.attributes.dev = math.huge end,
			function(w) w.attributes.dev = -math.huge end,
			function(w) w.attributes.ino = -1 end,
			function(w) w.attributes.ino = 1.5 end,
			function(w) w.attributes.size = -8 end,
			function(w) w.attributes.size = 8.5 end,
			function(w) w.attributes.size = 7 end,
			function(w) w.attributes.modification = nil end,
			function(w) w.attributes.change = nil end,
		}
		for index, arrange in ipairs(cases) do
			with_probe(function(probe, world)
				arrange(world)
				helpers.assert_nil(get(probe), "case " .. index)
				helpers.assert_eq(#world.spawns, 0, "case " .. index)
			end)
		end
		with_probe(function(probe, world)
			world.attributes.size = 8
			world.attributes.dev = -3
			world.attributes.modification = 2.5
			get(probe)
			helpers.assert_eq(#world.spawns, 1)
		end)
	end)

	helpers.it("probes the resolved path with a bounded private od dump", function()
		with_probe(function(probe, world)
			world.absolute = NAMESPACE .. "bin/real"
			get(probe)
			local handle = world.spawns[1]
			helpers.assert_eq(handle.path, "/usr/bin/od")
			helpers.assert_eq(handle.args, { "-An", "-v", "-N", "4096", "-t", "x1", NAMESPACE .. "bin/real" })
			helpers.assert_eq(handle.private, true)
			helpers.assert_eq(world.classified, NAMESPACE .. "bin/real")
			helpers.assert_eq(world.started[1][2], "private Python header probe")
		end)
	end)
end)

helpers.describe("native header probe result", function()
	local function outcome(status, stdout, stderr)
		local result
		with_probe(function(probe, world)
			helpers.assert_eq(select(2, get(probe)), "pending")
			finish(world, status, stdout, stderr)
			result = get(probe)
			helpers.assert_eq(#world.spawns, 1, "a settled outcome is cached, not probed again")
		end)
		return result
	end

	helpers.it("admits only a clean native header", function()
		helpers.assert_eq(outcome(0, ARM_HEADER, ""), CANDIDATE)
		helpers.assert_nil(outcome(1, ARM_HEADER, ""))
		helpers.assert_nil(outcome(0, ARM_HEADER, "warning"))
		helpers.assert_nil(outcome(0, "cf fa ed fe 07 00 00 01 00", ""))
		helpers.assert_nil(outcome(0, "00 00", ""))
		helpers.assert_eq(outcome(0, "\n  cf fa ed fe 0C 00 00 01\n", ""), CANDIDATE)
	end)

	helpers.it("refuses words that are not two hexadecimal digits", function()
		for _, word in ipairs({ "1", "000", "zz", "0g" }) do
			helpers.assert_nil(outcome(0, ARM_HEADER .. " " .. word, ""), word)
		end
	end)

	helpers.it("accepts at most 4096 header bytes within 16384 output characters", function()
		local padded = ARM_HEADER .. string.rep(" 00", 4096 - 16)
		helpers.assert_eq(outcome(0, padded, ""), CANDIDATE)
		helpers.assert_nil(outcome(0, padded .. " 00", ""))
		helpers.assert_eq(outcome(0, ARM_HEADER .. string.rep(" ", 16384 - #ARM_HEADER), ""), CANDIDATE)
		helpers.assert_nil(outcome(0, ARM_HEADER .. string.rep(" ", 16385 - #ARM_HEADER), ""))
	end)

	helpers.it("keeps the first completion of a probe", function()
		with_probe(function(probe, world)
			get(probe)
			local handle = world.spawns[1]
			handle.done(1, "", "first")
			handle.settled = true
			handle.done(0, ARM_HEADER, "")
			helpers.assert_nil(get(probe))
		end)
	end)

	helpers.it("probes again only when the file identity changes", function()
		for _, field in ipairs({ "dev", "ino", "size", "modification", "change" }) do
			with_probe(function(probe, world)
				get(probe)
				finish(world)
				helpers.assert_eq(get(probe), CANDIDATE)
				world.attributes[field] = world.attributes[field] + 8
				helpers.assert_eq(select(2, get(probe)), "pending", field)
				helpers.assert_eq(#world.spawns, 2, field)
			end)
		end
		with_probe(function(probe, world)
			get(probe)
			finish(world)
			world.attributes.permissions = "r-x------"
			helpers.assert_eq(select(2, get(probe)), "pending")
		end)
	end)

	helpers.it("forgets the cached answer of a file that stops qualifying", function()
		with_probe(function(probe, world)
			get(probe)
			finish(world)
			world.status = "absent"
			helpers.assert_nil(get(probe))
			world.status = "ok"
			helpers.assert_eq(select(2, get(probe)), "pending")
			helpers.assert_eq(#world.spawns, 2)
		end)
	end)

	helpers.it("answers no path when the file changed between dispatch and settlement", function()
		with_probe(function(probe, world)
			get(probe)
			world.attributes.size = 200
			finish(world)
			world.attributes.size = 100
			helpers.assert_nil(get(probe))
			helpers.assert_eq(#world.spawns, 1, "the old key holds a refusal")
		end)
	end)
end)

helpers.describe("native header probe retirement", function()
	helpers.it("pins the task and timer while pending and releases both on settlement", function()
		with_probe(function(probe, world)
			local path, state = get(probe)
			helpers.assert_nil(path)
			helpers.assert_eq(state, "pending")
			local handle, timer = world.spawns[1], world.timers[1]
			helpers.assert_eq(probe._active_tasks[handle], true)
			helpers.assert_eq(probe._active_tasks[timer], true)
			helpers.assert_eq(select(2, get(probe)), "pending")
			helpers.assert_eq(#world.spawns, 1)
			finish(world)
			helpers.assert_nil(next(probe._active_tasks))
			helpers.assert_eq(timer.cancels, 1)
		end)
	end)

	helpers.it("settles through the handle and timer observers", function()
		for _, source in ipairs({ "handle", "timer" }) do
			with_probe(function(probe, world)
				get(probe)
				local done = 0
				helpers.assert_eq(probe.onSettled(function() done = done + 1 end), true)
				local handle = world.spawns[1]
				handle.settled = true
				if source == "handle" then handle.observers[1]() else world.timers[1].observer() end
				helpers.assert_eq(done, 1)
				helpers.assert_nil(next(probe._active_tasks))
			end)
		end
	end)

	helpers.it("returns the settled answer in the same call that launched an already finished probe", function()
		with_probe(function(probe, world)
			world.start_hook = function(handle)
				handle.settled = true
				handle.done(0, ARM_HEADER, "")
			end
			helpers.assert_eq(get(probe), CANDIDATE)
			helpers.assert_eq(select("#", get(probe)), 1)
		end)
	end)

	helpers.it("does not start a successor in the call that retired the previous attempt", function()
		with_probe(function(probe, world)
			get(probe)
			probe.cancel()
			world.spawns[1].settled = true
			helpers.assert_nil(get(probe))
			helpers.assert_eq(#world.spawns, 1)
			helpers.assert_eq(select(2, get(probe)), "pending")
			helpers.assert_eq(#world.spawns, 2)
		end)
	end)

	helpers.it("terminates on the deadline timer and accepts no result afterwards", function()
		with_probe(function(probe, world)
			get(probe)
			world.timers[1].fn()
			helpers.assert_eq(#world.terminated, 1)
			helpers.assert_eq(world.terminated[1][1], world.spawns[1])
			helpers.assert_eq(world.terminated[1][2], "private Python header probe")
			world.timers[1].fn()
			helpers.assert_eq(#world.terminated, 1, "an accepted signal is not repeated")
			finish(world)
			helpers.assert_eq(select(2, get(probe)), "pending", "the cancelled attempt cached nothing")
			helpers.assert_eq(#world.spawns, 2)
		end)
	end)

	helpers.it("repeats a refused or raising termination", function()
		for _, arrange in ipairs({ function(w) w.terminate_result = false end, function(w) w.terminate_raise = true end }) do
			with_probe(function(probe, world)
				get(probe)
				arrange(world)
				helpers.assert_eq(probe.cancel(), false)
				helpers.assert_eq(probe.cancel(), false)
				helpers.assert_eq(#world.terminated, 2)
			end)
		end
	end)

	helpers.it("requests termination once the deadline passes and caches nothing", function()
		with_probe(function(probe, world)
			get(probe)
			world.clock = 130
			helpers.assert_eq(select(2, get(probe)), "pending")
			helpers.assert_eq(#world.terminated, 1)
			finish(world)
			helpers.assert_eq(select(2, get(probe)), "pending")
			helpers.assert_eq(#world.spawns, 2)
		end)
	end)

	helpers.it("keeps the probe pending until the physical task reports retirement", function()
		for _, arrange in ipairs({ function(w, h) h.settled = "yes" end, function(w) w.settled_raise = true end }) do
			with_probe(function(probe, world)
				get(probe)
				local handle = world.spawns[1]
				arrange(world, handle)
				handle.done(0, ARM_HEADER, "")
				helpers.assert_eq(select(2, get(probe)), "pending")
				helpers.assert_eq(world.timers[1].cancels, 0)
			end)
		end
	end)

	helpers.it("retries a timer that refuses or raises on cancel before releasing", function()
		for _, arrange in ipairs({ function(w) w.cancel_result = false end, function(w) w.cancel_raise = true end }) do
			with_probe(function(probe, world)
				get(probe)
				arrange(world)
				finish(world)
				helpers.assert_eq(probe._active_tasks[world.timers[1]], true)
				world.cancel_result, world.cancel_raise = true, nil
				helpers.assert_eq(get(probe), CANDIDATE)
				helpers.assert_eq(world.timers[1].cancels, 2)
			end)
		end
	end)

	helpers.it("abandons an unstartable attempt without launching", function()
		local cases = {
			function(w) w.handle_observed = false end,
			function(w) w.handle_register_raise = true end,
			function(w) w.after_raise = true end,
			function(w) w.after_result = 5 end,
			function(w) w.committed = false end,
			function(w) w.timer_observed = false end,
		}
		for index, arrange in ipairs(cases) do
			with_probe(function(probe, world)
				arrange(world)
				local path, state = get(probe)
				helpers.assert_nil(path)
				helpers.assert_eq(state, "pending", "case " .. index)
				helpers.assert_eq(#world.started, 0, "case " .. index)
				helpers.assert_eq(#world.terminated, 1, "case " .. index)
			end)
		end
	end)

	helpers.it("keeps no attempt when the task cannot be constructed", function()
		for _, arrange in ipairs({ function(w) w.spawn_raise = true end, function(w) w.spawn_result = 5 end }) do
			with_probe(function(probe, world)
				arrange(world)
				local results = table.pack(get(probe))
				helpers.assert_nil(results[1])
				helpers.assert_nil(results[2])
				helpers.assert_eq(#world.timers, 0)
				helpers.assert_nil(next(probe._active_tasks))
				helpers.assert_eq(probe.cancel(), true)
			end)
		end
	end)

	helpers.it("terminates a refused or raising start and caches nothing", function()
		for _, arrange in ipairs({ function(w) w.start_result = false end, function(w) w.start_raise = true end,
			function(w) w.start_result = 1 end }) do
			with_probe(function(probe, world)
				arrange(world)
				helpers.assert_eq(select(2, get(probe)), "pending")
				helpers.assert_eq(#world.terminated, 1)
				finish(world)
				world.start_result, world.start_raise = true, nil
				helpers.assert_eq(select(2, get(probe)), "pending")
				helpers.assert_eq(#world.spawns, 2)
			end)
		end
	end)

	helpers.it("does not settle reentrantly while the start is dispatching", function()
		with_probe(function(probe, world)
			local observed
			world.start_hook = function(handle)
				handle.settled = true
				handle.done(0, ARM_HEADER, "")
				observed = probe._active_tasks[handle]
			end
			get(probe)
			helpers.assert_eq(observed, true, "release waits for the start frame to return")
		end)
	end)
end)

helpers.describe("native header probe cancellation and observers", function()
	helpers.it("answers true when idle and forgets the cache", function()
		with_probe(function(probe, world)
			helpers.assert_eq(probe.cancel(), true)
			get(probe)
			finish(world)
			helpers.assert_eq(get(probe), CANDIDATE)
			helpers.assert_eq(probe.cancel(), true)
			helpers.assert_eq(select(2, get(probe)), "pending")
		end)
	end)

	helpers.it("answers whether the pending probe is physically retired", function()
		with_probe(function(probe, world)
			get(probe)
			helpers.assert_eq(probe.cancel(), false)
			world.spawns[1].settled = true
			helpers.assert_eq(probe.cancel(), true)
			helpers.assert_eq(probe.cancel(), true)
		end)
	end)

	helpers.it("calls an idle observer at once and refuses a non function", function()
		with_probe(function(probe)
			local called = 0
			helpers.assert_eq(probe.onSettled(function() called = called + 1 end), true)
			helpers.assert_eq(called, 1)
			helpers.assert_eq(probe.onSettled(function() error("refused") end), false)
			helpers.assert_eq(probe.onSettled("x"), false)
		end)
	end)

	helpers.it("runs every retained observer once, logging a raising one", function()
		with_probe(function(probe, world)
			get(probe)
			local calls = {}
			probe.onSettled(function() calls[#calls + 1] = "first"; error("refused") end)
			probe.onSettled(function() calls[#calls + 1] = "second" end)
			helpers.assert_eq(#calls, 0)
			finish(world)
			helpers.assert_eq(calls, { "first", "second" })
			helpers.assert_eq(world.errors, 1)
			world.spawns[1].observers[1]()
			helpers.assert_eq(#calls, 2)
		end)
	end)
end)

return true

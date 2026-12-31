--- tests/unit/core/lifecycle/engine/launcher_guard/test_signals_and_release.lua

--- ==============================================================================
--- MODULE: Launcher Guard Signals And Release
--- DESCRIPTION:
--- Drives an armed guard through every native event, quit request and backstop
--- tick, and through native resources that refuse to stop.
---
--- FEATURES & RATIONALE:
--- 1. An event of another application, or another kind of event, must never quit
---    the driver; the launcher's own end must always quit it, once.
--- 2. An asynchronous callback that raises reaches Hammerspoon's console only: each
---    boundary is proven to leave its line in the driver's log.
--- 3. A refused stop keeps the exact native object: dropping it would leave a
---    watcher running that nothing can stop.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")

local MODULE = "core.lifecycle.engine.launcher_guard"
local LOGGER = "core.logger.engine.logger"
local PID, BUNDLE, APP = 4242, Identifiers.bundle_ids.launcher, Identifiers.app.name
local LAUNCHED, TERMINATED, ACTIVATED = 1, 2, 5

--- Runs a case over an armed guard whose log starts empty.
--- @param callback function Receives (guard, world).
local function with_armed_guard(callback)
	helpers.with_stub_scope({ MODULE, LOGGER }, function()
		local world = { reasons = {}, log = {}, stopping = {}, alive = true }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "info" }) do
			logger[level] = function(module, message, ...)
				if world.log_failure then
					local failure = world.log_failure
					world.log_failure = nil
					error(failure)
				end
				world.log[#world.log + 1] = level .. " " .. module .. ": " .. string.format(message, ...)
			end
		end
		package.loaded[LOGGER] = logger

		--- A native resource whose stop answers world.stopping[name] when scripted.
		local function resource(name, fields)
			fields.stops, fields.active = 0, false
			function fields:start() self.active = true; return self end
			function fields:stop()
				self.stops = self.stops + 1
				if world.stopping[name] then return world.stopping[name](self) end
				self.active = false
				return self
			end
			world[name] = fields
			return fields
		end
		world.launcher = {
			pid = function() return PID end,
			bundleID = function() return BUNDLE end,
			isRunning = function() return world.alive end,
		}
		_G.hs = {
			processInfo = { processID = 777 },
			application = {
				applicationForPID = function() return world.launcher end,
				watcher = { launched = LAUNCHED, terminated = TERMINATED, activated = ACTIVATED,
					new = function(deliver) return resource("application", { deliver = deliver }) end },
			},
			distributednotifications = { new = function(deliver) return resource("quit", { deliver = deliver }) end },
			timer = { new = function(_, tick)
				local timer = resource("backstop", { tick = tick })
				function timer:running() return self.active end
				return timer
			end },
		}
		local guard = require(MODULE)
		local original = os.getenv
		os.getenv = function(name)
			return ({ ERGOPTI_LAUNCHER_PID = tostring(PID), ERGOPTI_LAUNCHER_BUNDLE_ID = BUNDLE })[name]
		end
		local ok, started = pcall(guard.init, function(reason)
			world.reasons[#world.reasons + 1] = reason
			if world.quit_failure then error(world.quit_failure) end
		end)
		os.getenv = original
		helpers.assert_eq(ok, true, tostring(started))
		helpers.assert_eq(started, true)
		callback(guard, world)
	end)
end

--- Builds an application object that reads `pid`.
local function application(pid)
	return { pid = function() return pid end }
end

local function stops(world)
	return { world.application.stops, world.quit.stops, world.backstop.stops }
end

local function assert_log(world, ...)
	local expected = { ... }
	helpers.assert_eq(#world.log, #expected, table.concat(world.log, "\n"))
	for index, fragment in ipairs(expected) do
		helpers.assert_contains(world.log[index], fragment)
		helpers.assert_contains(world.log[index], " " .. MODULE .. ": ")
	end
end

helpers.describe("launcher guard: application events", function()
	helpers.it("quits for the launcher's own end alone", function()
		with_armed_guard(function(guard, world)
			world.application.deliver(APP, LAUNCHED, world.launcher)
			world.application.deliver(APP, ACTIVATED, world.launcher)
			world.application.deliver("Finder", TERMINATED, application(PID + 1))
			world.application.deliver("Finder", TERMINATED, nil)
			world.backstop.tick()
			helpers.assert_eq(world.reasons, {})
			assert_log(world)
			world.application.deliver(APP, TERMINATED, application(PID))
			helpers.assert_eq(world.reasons, { "launcher_terminated" })
			assert_log(world, "liveness lost (launcher_terminated)")
			helpers.assert_eq(stops(world), { 1, 1, 1 })
			world.application.deliver(APP, TERMINATED, application(PID))
			world.backstop.tick()
			helpers.assert_eq(#world.reasons, 1)
			helpers.assert_eq(guard.stop(), true)
			helpers.assert_eq(stops(world), { 1, 1, 1 }, "released resources are not stopped again")
		end)
	end)

	for _, case in ipairs({
		{ "raises", function() error("application collected") end, "application collected" },
		{ "answers text", function() return tostring(PID) end, nil },
	}) do
		helpers.it("asks the retained launcher when an ended application's PID " .. case[1], function()
			with_armed_guard(function(_, world)
				local unreadable = { pid = case[2] }
				world.application.deliver("?", TERMINATED, unreadable)
				helpers.assert_eq(world.reasons, {})
				assert_log(world, case[3])
				world.alive = false
				world.application.deliver("?", TERMINATED, unreadable)
				helpers.assert_eq(world.reasons, { "launcher_missing" })
			end)
		end)
	end

	helpers.it("logs an emergency quit that raises", function()
		with_armed_guard(function(_, world)
			world.quit_failure = "coordinator missing"
			world.application.deliver(APP, TERMINATED, world.launcher)
			assert_log(world, "liveness lost", "Emergency quit callback raised: ")
			helpers.assert_contains(world.log[2], "coordinator missing")
		end)
	end)

	helpers.it("logs an event it cannot read, and a failure of the backstop itself", function()
		with_armed_guard(function(_, world)
			_G.hs.application.watcher = nil
			world.application.deliver(APP, TERMINATED, world.launcher)
			assert_log(world, "Uncaught launcher application-watcher callback error: ")
			world.launcher.isRunning = function() error("probe broken") end
			world.log_failure = "sink closed"
			world.backstop.tick()
			assert_log(world, "application-watcher", "Uncaught launcher PID-backstop callback error: ")
			helpers.assert_contains(world.log[2], "sink closed")
		end)
	end)
end)

helpers.describe("launcher guard: activation listener", function()
	helpers.it("calls it for the exact launcher, silently, and logs it when it raises", function()
		with_armed_guard(function(guard, world)
			local calls, failure = 0, nil
			helpers.assert_eq(type(guard.watch_activation(function()
				calls = calls + 1
				if failure then error(failure) end
			end)), "function")
			world.application.deliver("Finder", ACTIVATED, application(PID + 1))
			helpers.assert_eq(calls, 0)
			world.application.deliver(APP, ACTIVATED, application(PID))
			helpers.assert_eq(calls, 1)
			assert_log(world)
			failure = "window closed"
			world.application.deliver(APP, ACTIVATED, application(PID))
			assert_log(world, "activation listener raised: ")
			helpers.assert_contains(world.log[1], "window closed")
		end)
	end)

	helpers.it("removes only the listener it was returned for", function()
		with_armed_guard(function(guard, world)
			local second = 0
			local stop_first = guard.watch_activation(function() error("removed") end)
			local refused = table.pack(guard.watch_activation(function() end))
			helpers.assert_eq(refused, { n = 2, nil, "a launcher activation listener is already registered" })
			stop_first()
			helpers.assert_eq(type(guard.watch_activation(function() second = second + 1 end)), "function")
			stop_first()
			world.application.deliver(APP, ACTIVATED, world.launcher)
			helpers.assert_eq(second, 1)
		end)
	end)

	helpers.it("refuses a listener that is no function, and any once the guard is stopped", function()
		with_armed_guard(function(guard)
			helpers.assert_eq(table.pack(guard.watch_activation("listener")), { n = 2, nil, "listener must be a function" })
			guard.stop()
			helpers.assert_eq(table.pack(guard.watch_activation(function() end)), { n = 2, nil, "no launcher is being watched" })
		end)
	end)
end)

helpers.describe("launcher guard: requested quit", function()
	helpers.it("registers one handler", function()
		with_armed_guard(function(guard)
			helpers.assert_eq(table.pack(guard.watch_quit_request("quit")), { n = 2, false, "handler must be a function" })
			helpers.assert_eq(guard.watch_quit_request(function() end), true)
			helpers.assert_eq(table.pack(guard.watch_quit_request(function() end)),
				{ n = 2, false, "a launcher quit handler is already registered" })
		end)
	end)

	helpers.it("runs once, for this process, and expects the launcher's end after it", function()
		with_armed_guard(function(guard, world)
			local quits = 0
			guard.watch_quit_request(function() quits = quits + 1 end)
			for _, object in ipairs({ "778", "", false }) do world.quit.deliver("quit", object or nil) end
			helpers.assert_eq(quits, 0)
			assert_log(world)
			world.quit.deliver("quit", "777")
			world.quit.deliver("quit", "777")
			helpers.assert_eq(quits, 1)
			assert_log(world, "requested the controlled exit")
			helpers.assert_eq(stops(world), { 0, 0, 0 }, "the guard keeps watching until the launcher ends")
			world.application.deliver(APP, TERMINATED, application(PID))
			world.application.deliver(APP, TERMINATED, application(PID))
			helpers.assert_eq(world.reasons, {})
			assert_log(world, "requested the controlled exit", "ended after the quit it requested")
			helpers.assert_contains(world.log[2], "info ")
			helpers.assert_eq(stops(world), { 1, 1, 1 })
			helpers.assert_nil(guard.watch_activation(function() end), "no launcher is watched any more")
		end)
	end)

	helpers.it("ignores a request delivered after the guard stopped", function()
		with_armed_guard(function(guard, world)
			guard.watch_quit_request(function() error("the exit is already under way") end)
			guard.stop()
			world.quit.deliver("quit", "777")
			assert_log(world)
		end)
	end)

	helpers.it("ignores a request when its own process cannot be read", function()
		with_armed_guard(function(guard, world)
			guard.watch_quit_request(function() error("not for this process") end)
			_G.hs.processInfo = nil
			world.quit.deliver("quit", "777")
			assert_log(world)
		end)
	end)

	helpers.it("logs a request without a handler, one whose handler raises, and one it cannot read", function()
		with_armed_guard(function(_, world)
			world.quit.deliver("quit", "777")
			assert_log(world, "before its handler was registered")
		end)
		with_armed_guard(function(guard, world)
			guard.watch_quit_request(function() error("coordinator missing") end)
			world.quit.deliver("quit", "777")
			assert_log(world, "requested the controlled exit", "Launcher quit handler raised: ")
			helpers.assert_contains(world.log[2], "coordinator missing")
		end)
		with_armed_guard(function(_, world)
			world.quit.deliver("quit", setmetatable({}, { __tostring = function() error("object collected") end }))
			assert_log(world, "Launcher quit request raised: ")
			helpers.assert_contains(world.log[1], "object collected")
		end)
	end)
end)

helpers.describe("launcher guard: release", function()
	for _, case in ipairs({
		{ "application", 1, "Failed to stop launcher application watcher; retaining it for retry: " },
		{ "quit", 2, "Failed to stop launcher quit request watcher; retaining it for retry: " },
		{ "backstop", 3, "Failed to stop launcher process-instance backstop; retaining it for retry: " },
	}) do
		for answer, script in pairs({
			raises = { function() error("stop interrupted") end, "stop interrupted" },
			refuses = { function(object) object.active = false; return false end, "false" },
		}) do
			helpers.it("retries only the " .. case[1] .. " resource whose stop " .. answer, function()
				with_armed_guard(function(guard, world)
					world.stopping[case[1]] = script[1]
					helpers.assert_eq(guard.stop(), false)
					assert_log(world, case[3])
					helpers.assert_contains(world.log[1], script[2])
					world.stopping[case[1]] = nil
					helpers.assert_eq(guard.stop(), true)
					local expected = { 1, 1, 1 }
					expected[case[2]] = 2
					helpers.assert_eq(stops(world), expected)
				end)
			end)
		end
	end

	helpers.it("names why the backstop is not proven stopped", function()
		with_armed_guard(function(guard, world)
			world.stopping.backstop = function(object) object.active = false; return false end
			guard.stop()
			helpers.assert_contains(world.log[1], "retry: stop returned false")
			world.stopping.backstop = function(object) object.active = true; return object end
			guard.stop()
			helpers.assert_contains(world.log[2], "retry: running() returned true")
			world.stopping.backstop = function(object) object.active = false; return true end
			helpers.assert_eq(guard.stop(), true, "true is a proven stop once the timer is inactive")
		end)
	end)

	for name, finish in pairs({
		["a stop"] = { function(guard) guard.stop() end, true },
		["a lost launcher"] = { function(_, world) world.application.deliver(APP, TERMINATED, application(PID)) end, false },
		["a requested quit"] = { function(_, world)
			world.quit.deliver("quit", "777")
			world.application.deliver(APP, TERMINATED, application(PID))
		end, false },
	}) do
		helpers.it("drops the launcher's native object after " .. name, function()
			with_armed_guard(function(guard, world)
				local apps, listeners = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
				do
					local listener = function() return listeners end
					listeners[listener], apps[world.launcher] = true, true
					guard.watch_activation(listener)
				end
				finish[1](guard, world)
				world.launcher = nil
				collectgarbage("collect")
				helpers.assert_nil(next(apps), "a kept application object pins the ended process")
				if finish[2] then helpers.assert_nil(next(listeners), "a stopped guard drops its listener") end
			end)
		end)
	end
end)

return true

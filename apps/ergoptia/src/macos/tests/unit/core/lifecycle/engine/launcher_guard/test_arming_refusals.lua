--- tests/unit/core/lifecycle/engine/launcher_guard/test_arming_refusals.lua

--- ==============================================================================
--- MODULE: Launcher Guard Arming Refusals
--- DESCRIPTION:
--- Takes each native capability the guard needs away in turn, and pins the reason
--- the emergency quit receives, the cause left in the log, and that nothing the
--- guard had already armed keeps running.
---
--- FEATURES & RATIONALE:
--- 1. A guard that believes it is armed without one of its three signals leaves an
---    invisible Hammerspoon remapping keys after its launcher is gone.
--- 2. The reason is a stable name: the fatal report and the field reports are
---    sorted by it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")

local MODULE = "core.lifecycle.engine.launcher_guard"
local LOGGER = "core.logger.engine.logger"
local PID, BUNDLE, APP = 4243, Identifiers.bundle_ids.launcher, Identifiers.app.name
local EVENTS = { launching = 0, launched = 1, terminated = 2, activated = 5 }

--- Builds one native resource with a scripted start and stop.
--- @param script table { start?, stop?, running? } hooks receiving the object.
local function resource(script, fields)
	local object = fields or {}
	object.starts, object.stops, object.active = 0, 0, false
	function object:start()
		self.starts = self.starts + 1
		self.active = true
		if script.start then return script.start(self) end
		return self
	end
	function object:stop()
		self.stops = self.stops + 1
		if script.stop then return script.stop(self) end
		self.active = false
		return self
	end
	return object
end

--- Runs a case over a fresh guard and a scripted native world.
--- @param callback function Receives (guard, world); world.init() runs init and
---   records every emergency reason in world.reasons.
local function with_guard(callback)
	helpers.with_stub_scope({ MODULE, LOGGER }, function()
		local world = { watcher = {}, quit = {}, timer = {}, app = {}, timers = {}, reasons = {}, log = {},
			env = { ERGOPTI_LAUNCHER_PID = tostring(PID), ERGOPTI_LAUNCHER_BUNDLE_ID = BUNDLE } }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "warn", "start", "success", "info" }) do
			logger[level] = function(module, message, ...)
				world.log[#world.log + 1] = level .. " " .. module .. ": " .. string.format(message, ...)
			end
		end
		package.loaded[LOGGER] = logger
		world.launcher = {
			pid = function() return PID end,
			bundleID = function() if world.app.bundle then return world.app.bundle() end return BUNDLE end,
			isRunning = function() if world.app.running then return world.app.running() end return true end,
		}
		world.hs = {
			processInfo = { processID = 777 },
			application = {
				applicationForPID = function(pid)
					helpers.assert_eq(pid, tonumber(world.env.ERGOPTI_LAUNCHER_PID))
					if world.app.lookup then return world.app.lookup() end
					return world.launcher
				end,
				watcher = { launched = EVENTS.launched, terminated = EVENTS.terminated, activated = EVENTS.activated,
					new = function(deliver)
						if world.watcher.new then return world.watcher.new() end
						world.app_watcher = resource(world.watcher, { deliver = deliver })
						return world.app_watcher
					end },
			},
			distributednotifications = { new = function(deliver, name)
				if world.quit.new then return world.quit.new() end
				world.quit_watcher = resource(world.quit, { deliver = deliver, name = name })
				return world.quit_watcher
			end },
			timer = { new = function(interval, tick)
				if world.timer.new then return world.timer.new() end
				local object = resource(world.timer, { interval = interval, tick = tick })
				function object:running()
					if world.timer.running then return world.timer.running(self) end
					return self.active
				end
				world.timers[#world.timers + 1] = object
				return object
			end },
		}
		_G.hs = world.hs
		local guard = require(MODULE)
		world.init = function()
			return guard.init(function(reason) world.reasons[#world.reasons + 1] = reason end)
		end
		local original = os.getenv
		os.getenv = function(name) return world.env[name] end
		local ok, err = xpcall(callback, debug.traceback, guard, world)
		os.getenv = original
		if not ok then error(err, 0) end
	end)
end

--- Asserts the log after the opening start line, by level and fragment.
local function assert_log(world, ...)
	local expected = { ... }
	helpers.assert_eq(#world.log, #expected + 1, table.concat(world.log, "\n"))
	helpers.assert_contains(world.log[1], "start " .. MODULE .. ": ")
	for index, fragment in ipairs(expected) do
		local line = world.log[index + 1]
		helpers.assert_contains(line, fragment)
		helpers.assert_contains(line, " " .. MODULE .. ": ")
	end
end

--- Asserts that no native resource the guard created still runs.
local function assert_nothing_runs(world)
	for _, object in ipairs({ world.app_watcher or false, world.quit_watcher or false, world.timers[1] or false }) do
		if object then helpers.assert_eq(object.active, false) end
	end
end

helpers.describe("launcher guard: complete arming", function()
	helpers.it("starts one of each signal and says so", function()
		with_guard(function(_, world)
			helpers.assert_eq(world.init(), true)
			helpers.assert_eq({ world.app_watcher.starts, world.quit_watcher.starts, world.timers[1].starts }, { 1, 1, 1 })
			helpers.assert_eq(world.timers[1].interval, 2)
			helpers.assert_eq(world.quit_watcher.name, Identifiers.macos_notifications.launcher_quit_request)
			helpers.assert_eq(world.reasons, {})
			assert_log(world, "armed for PID 4243")
			helpers.assert_contains(world.log[2], "success ")
		end)
	end)

	helpers.it("stays inert, and says so, for an empty launcher PID", function()
		with_guard(function(_, world)
			world.env.ERGOPTI_LAUNCHER_PID = ""
			helpers.assert_eq(world.init(), true)
			helpers.assert_nil(world.app_watcher)
			assert_log(world, "disabled: no parent PID")
			helpers.assert_contains(world.log[2], "success ")
		end)
	end)

	helpers.it("refuses a second init and keeps the first one's signals", function()
		with_guard(function(guard, world)
			world.init()
			local first = world.app_watcher
			helpers.assert_eq(guard.init(function() error("the first callback stays") end), false)
			helpers.assert_eq(rawequal(world.app_watcher, first), true)
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_contains(world.log[#world.log], "warn ")
			first.deliver(APP, EVENTS.terminated, world.launcher)
			helpers.assert_eq(world.reasons, { "launcher_terminated" })
		end)
	end)

	helpers.it("can still be initialized after a call without a callback", function()
		with_guard(function(guard, world)
			helpers.assert_eq(guard.init("quit"), false)
			assert_log(world, "emergency_quit must be a function")
			helpers.assert_nil(world.app_watcher)
			helpers.assert_eq(world.init(), true)
		end)
	end)
end)

helpers.describe("launcher guard: the launcher's exported identity", function()
	for _, raw in ipairs({ "0", "042", "0x10", "1e3", "-5", "+5", " 42", "42 ", "4.5", "launcher",
		"2147483648", "99999999999999999999" }) do
		helpers.it("fails closed for the PID '" .. raw .. "'", function()
			with_guard(function(_, world)
				world.env.ERGOPTI_LAUNCHER_PID = raw
				helpers.assert_eq(world.init(), false)
				helpers.assert_eq(world.reasons, { "launcher_pid_invalid" })
				helpers.assert_nil(world.app_watcher)
				assert_log(world, 'Invalid ERGOPTI_LAUNCHER_PID value "' .. raw .. '"', "liveness lost (launcher_pid_invalid)")
			end)
		end)
	end

	helpers.it("accepts the smallest and the largest pid_t", function()
		for _, raw in ipairs({ "1", "2147483647" }) do
			with_guard(function(_, world)
				world.env.ERGOPTI_LAUNCHER_PID = raw
				helpers.assert_eq(world.init(), true)
			end)
		end
	end)

	for name, value in pairs({ missing = false, empty = "" }) do
		helpers.it("fails closed for a " .. name .. " bundle identifier", function()
			with_guard(function(_, world)
				world.env.ERGOPTI_LAUNCHER_BUNDLE_ID = value or nil
				helpers.assert_eq(world.init(), false)
				helpers.assert_eq(world.reasons, { "launcher_bundle_id_invalid" })
				assert_log(world, "Missing ERGOPTI_LAUNCHER_BUNDLE_ID", "liveness lost (launcher_bundle_id_invalid)")
			end)
		end)
	end
end)

--- Runs one table of refusals: each breaks the world, then init must fail closed.
local function refusals(reason, cases)
	for _, case in ipairs(cases) do
		helpers.it(reason .. " when " .. case[1], function()
			with_guard(function(guard, world)
				case[2](world)
				helpers.assert_eq(world.init(), false)
				helpers.assert_eq(world.reasons, { reason })
				assert_log(world, case[3], "liveness lost (" .. reason .. ")")
				assert_nothing_runs(world)
				helpers.assert_eq(guard.stop(), true, "nothing is left to release")
			end)
		end)
	end
end

helpers.describe("launcher guard: a missing application watcher", function()
	refusals("launcher_watcher_unavailable", {
		{ "hs.application is missing", function(world) world.hs.application = nil end, "application watcher is unavailable" },
		{ "its watcher is missing", function(world) world.hs.application.watcher = nil end, "application watcher is unavailable" },
		{ "its constructor is missing", function(world) world.hs.application.watcher.new = nil end, "application watcher is unavailable" },
		{ "the constructor returns nothing", function(world) world.watcher.new = function() return nil end end,
			"watcher constructor returned nil" },
		{ "start is refused", function(world) world.watcher.start = function() return nil end end,
			"watcher start returned a false value" },
		{ "start raises", function(world) world.watcher.start = function() error("no session") end end, "no session" },
	})

	helpers.it("retries at once a watcher whose rollback is refused the first time", function()
		with_guard(function(guard, world)
			world.watcher.start = function() return false end
			world.watcher.stop = function(object)
				if object.stops == 1 then return false end
				object.active = false
				return object
			end
			helpers.assert_eq(world.init(), false)
			helpers.assert_eq(world.app_watcher.stops, 2)
			helpers.assert_eq(world.app_watcher.active, false)
			helpers.assert_eq(guard.stop(), true)
			helpers.assert_eq(world.app_watcher.stops, 2)
		end)
	end)

	helpers.it("fails closed without Hammerspoon's API", function()
		helpers.with_stub_scope({ MODULE, LOGGER }, function()
			package.loaded[LOGGER] = helpers.make_logger_stub()
			_G.hs = nil
			local guard, original, reason = require(MODULE), os.getenv, nil
			os.getenv = function(name) return name == "ERGOPTI_LAUNCHER_PID" and "42" or BUNDLE end
			local ok, started = pcall(guard.init, function(value) reason = value end)
			os.getenv = original
			helpers.assert_eq(ok, true, tostring(started))
			helpers.assert_eq(started, false)
			helpers.assert_eq(reason, "launcher_watcher_unavailable")
		end)
	end)
end)

helpers.describe("launcher guard: a missing quit request watcher", function()
	refusals("launcher_quit_watcher_unavailable", {
		{ "notifications are missing", function(world) world.hs.distributednotifications = nil end,
			"hs.distributednotifications is unavailable" },
		{ "their constructor is missing", function(world) world.hs.distributednotifications = {} end,
			"hs.distributednotifications is unavailable" },
		{ "the constructor raises", function(world) world.quit.new = function() error("no center") end end, "no center" },
		{ "the constructor returns nothing", function(world) world.quit.new = function() return nil end end,
			"quit request watcher could not start" },
	})
end)

helpers.describe("launcher guard: an unprovable launcher", function()
	for _, case in ipairs({
		{ "launcher_missing", "no process has its PID", function(world) world.app.lookup = function() return nil end end, nil },
		{ "launcher_missing", "it stopped running", function(world) world.app.running = function() return false end end, nil },
		{ "launcher_missing", "its running state is unknown", function(world) world.app.running = function() return nil end end, nil },
		{ "launcher_probe_failed", "the lookup raises", function(world) world.app.lookup = function() error("lookup broken") end end,
			"lookup broken" },
		{ "launcher_probe_failed", "its running state raises", function(world) world.app.running = function() error("probe broken") end end,
			"probe broken" },
		{ "launcher_probe_unavailable", "the lookup is missing", function(world) world.hs.application.applicationForPID = nil end,
			"applicationForPID lookup is unavailable" },
		{ "launcher_probe_unavailable", "the application API is gone once the watchers run", function(world)
			world.quit.start = function(object) world.hs.application = nil; return object end
		end, "applicationForPID lookup is unavailable" },
		{ "launcher_identity_mismatch", "another bundle has its PID", function(world) world.app.bundle = function() return "com.other" end end,
			"PID 4243 no longer belongs to launcher bundle " .. BUNDLE },
		{ "launcher_identity_unverifiable", "its bundle is empty", function(world) world.app.bundle = function() return "" end end,
			"bundle ID is not observable" },
		{ "launcher_identity_unverifiable", "its bundle is no text", function(world) world.app.bundle = function() return 4 end end,
			"bundle ID is not observable" },
		{ "launcher_identity_unverifiable", "its bundle raises", function(world) world.app.bundle = function() error("bundle broken") end end,
			"bundle broken" },
	}) do
		helpers.it(case[1] .. " when " .. case[2], function()
			with_guard(function(_, world)
				case[3](world)
				helpers.assert_eq(world.init(), false)
				helpers.assert_eq(world.reasons, { case[1] })
				local lost = "liveness lost (" .. case[1] .. ")"
				if case[4] then assert_log(world, case[4], lost) else assert_log(world, lost) end
				helpers.assert_eq(#world.timers, 0, "no backstop is armed for a launcher already lost")
				assert_nothing_runs(world)
			end)
		end)
	end
end)

helpers.describe("launcher guard: a missing backstop", function()
	local function activates_only(answer)
		return function(world) world.timer.start = answer end
	end
	refusals("launcher_backstop_unavailable", {
		{ "hs.timer is missing", function(world) world.hs.timer = nil end, "backstop is unavailable" },
		{ "its constructor is missing", function(world) world.hs.timer = {} end, "backstop is unavailable" },
		{ "the constructor returns nothing", function(world) world.timer.new = function() return nil end end,
			"Failed to arm launcher process-instance backstop: timer constructor returned nil" },
		{ "the constructor raises", function(world) world.timer.new = function() error("no run loop") end end, "no run loop" },
		{ "start raises after activating", activates_only(function() error("start interrupted") end), "start interrupted" },
		{ "start is refused after activating", activates_only(function() return false end), "backstop: timer start returned false" },
		{ "start leaves it stopped", activates_only(function(object) object.active = false; return object end),
			"backstop: running() returned false" },
	})

	--- A timer without the resource() script, for shapes hs.timer never has.
	local function bare(fields)
		fields.stop = fields.stop or function(self) self.running = false; return self end
		return fields
	end
	for _, case in ipairs({
		{ "has no start", { running = false }, "timer candidate has no start method" },
		{ "keeps a stopped state", { running = false, start = function() return true end }, "backstop: running state was false" },
	}) do
		helpers.it("rolls back a candidate that " .. case[1], function()
			with_guard(function(guard, world)
				world.timer.new = function() return bare(case[2]) end
				helpers.assert_eq(world.init(), false)
				helpers.assert_eq(world.reasons, { "launcher_backstop_unavailable" })
				assert_log(world, case[3], "liveness lost")
				helpers.assert_eq(guard.stop(), true)
			end)
		end)
	end

	for _, case in ipairs({
		{ "is missing", { start = function() return true end }, "running() unavailable" },
		{ "is text", { start = function() return true end, running = "yes" }, "running() unavailable" },
		{ "raises when read", setmetatable({ start = function() return true end },
			{ __index = function(_, key) if key == "running" then error("handle collected") end end }), "handle collected" },
		{ "raises when called", { start = function() return true end, running = function() error("probe broken") end }, "probe broken" },
		-- A raised true is not the running state it reads like.
		{ "raises true", { start = function() return true end, running = function() error(true) end }, "backstop: true" },
		{ "answers text", { start = function() return true end, running = function() return "yes" end }, "backstop: yes" },
	}) do
		helpers.it("fails closed on a timer whose running state " .. case[1], function()
			with_guard(function(guard, world)
				local object = case[2]
				object.stop = function() return true end
				world.timer.new = function() return object end
				helpers.assert_eq(world.init(), false)
				helpers.assert_eq(world.reasons, { "launcher_backstop_unavailable" })
				helpers.assert_contains(world.log[2], case[3])
				helpers.assert_contains(world.log[2], "Failed to start")
				helpers.assert_eq(guard.stop(), false, "a stop that cannot be proven keeps the timer")
				rawset(object, "running", function() return false end)
				helpers.assert_eq(guard.stop(), true)
			end)
		end)
	end
end)

helpers.describe("launcher guard: the launcher ends while the guard arms", function()
	helpers.it("arms no backstop after the watcher already reported it", function()
		with_guard(function(_, world)
			world.watcher.start = function(object)
				object.deliver(APP, EVENTS.terminated, world.launcher)
				return object
			end
			helpers.assert_eq(world.init(), false)
			helpers.assert_eq(world.reasons, { "launcher_terminated" })
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("reports the loss once when the watcher is refused after reporting it", function()
		with_guard(function(_, world)
			world.watcher.start = function(object)
				object.deliver(APP, EVENTS.terminated, world.launcher)
				return false
			end
			helpers.assert_eq(world.init(), false)
			helpers.assert_eq(world.reasons, { "launcher_terminated" })
		end)
	end)

	helpers.it("arms no backstop after the quit it requested, and reports no loss", function()
		with_guard(function(guard, world)
			local quits = 0
			guard.watch_quit_request(function() quits = quits + 1 end)
			world.quit.start = function(object)
				object.deliver("quit", "777")
				world.app_watcher.deliver(APP, EVENTS.terminated, world.launcher)
				return object
			end
			helpers.assert_eq(world.init(), false)
			helpers.assert_eq(quits, 1)
			helpers.assert_eq(world.reasons, {})
			helpers.assert_eq(#world.timers, 0)
		end)
	end)
end)

return true

--- tests/unit/metrics/engine/physical/history/test_end_announced_once.lua

--- ==============================================================================
--- MODULE: The End Of A Key History, Whatever Came Before (macOS)
--- DESCRIPTION:
--- A history that never says it is gone keeps the driver from quitting, and a
--- refused one must not go on counting keys. These cases state the end after a
--- notification, a refusal, an earlier question and two signals at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

local COORDINATOR, SCHEDULER = "metrics.engine.capture.physical_history_coordinator", "core.events.timer_scheduler"
local CLOCK = "shortcuts.adapters.physical_observation_clock"

helpers.describe("a history session whose observer was told", function()
	helpers.it("says that it is gone", function()
		world.legacy(function(w, session)
			world.bound(w)
			local told = 0
			w.adapter.stop(function() told = told + 1 end)
			helpers.assert_eq(told, 1)
			helpers.assert_eq(session.retired(), true)
		end)
	end)
end)

helpers.describe("a managed lease that is refused", function()
	helpers.it("stops the capture of a refused lease at once, with no timer to do it later", function()
		world.managed(function(w, manager)
			helpers.assert_eq(manager.start(world.options()), true)
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), true)
			w.hooks.context = function() error("the projection broke") end
			helpers.assert_eq(w.ports.context("7"), { allowed = false })
			helpers.assert_eq(w.lease_stops, 1)
		end, function() package.loaded[SCHEDULER].after = function() return nil, false end end)
	end)
end)

helpers.describe("a session asked about before it is stopped", function()
	helpers.it("announces the end by the timer, also when the end was asked about before", function()
		world.run(function(w)
			package.loaded[COORDINATOR].new = function() error("no coordinator") end
			local bind = package.loaded[CLOCK].bind_history_scope
			package.loaded[CLOCK].bind_history_scope = function(...)
				local scope = bind(...)
				-- As physical_subscription_lifetime.lua: a retired source answers at once
				scope.on_retired = function(_, _, callback) callback() return true end
				return scope
			end
			w.adapter.init(32, w.refused)
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), false)
			helpers.assert_eq(w.adapter.retired(), true)
			local told = 0
			helpers.assert_eq(w.adapter.stop(function() told = told + 1 end), true)
			helpers.assert_eq({ told, #w.timers }, { 0, 1 })
			world.fire(w, 0)
			helpers.assert_eq(told, 1)
		end)
	end)
end)

helpers.describe("a session with two signals of its end", function()
	helpers.it("arms no timer while the one it keeps is still to fire", function()
		world.run(function(w)
			local scheduler, refused = package.loaded[SCHEDULER], true
			-- As timer_scheduler.lua: a stop that succeeds tells the settlement observers first
			scheduler.cancel = function(timer)
				if timer.done then return true end
				if refused then return false end
				timer.done = true
				for _, observer in ipairs(timer.observers or {}) do observer() end
				return true
			end
			scheduler.onSettled = function(timer, observer)
				timer.observers = timer.observers or {}
				timer.observers[#timer.observers + 1] = observer
				return true
			end
			w.adapter.init(32, w.refused)
			world.bound(w)
			w.answers.stop_pending = true
			w.adapter.stop(function() end)
			w.native_observer(true)
			w.timers[1].callback()
			refused = false
			w.native_observer(true)
			helpers.assert_eq(#w.timers, 3, "the settlement and the announcement each armed one")
			w.timers[2].callback()
			w.native_observer(true)
			helpers.assert_eq(#w.timers, 3, "the third timer is kept and still to fire")
		end)
	end)
end)

local function raise_true() error(true, 0) end

helpers.describe("a collaborator that raises the value true", function()
	helpers.it("still refuses the clock and says so", function()
		world.legacy(function(w)
			w.hooks.capture_bind = raise_true
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), false)
			helpers.assert_eq(w.refusals, { "physical_history_clock_ready_refused" })
		end)
	end)

	helpers.it("is not taken for a start", function()
		world.managed(function(w, manager)
			w.hooks.start = raise_true
			helpers.assert_eq(manager.start(world.options()), false)
		end)
	end)

	helpers.it("is not taken for a stop", function()
		world.legacy(function(w)
			local new = package.loaded[COORDINATOR].new
			package.loaded[COORDINATOR].new = function(...)
				local coordinator = new(...)
				coordinator.stop = raise_true
				return coordinator
			end
			world.bound(w)
			helpers.assert_eq(w.adapter.stop(), false)
		end)
	end)
end)

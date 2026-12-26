--- tests/unit/ai/engine/prediction/timers/test_engine_debounce_ownership.lua

--- ==============================================================================
--- MODULE: Prediction Engine Debounce Timer Ownership
--- DESCRIPTION:
--- Who owns the one debounce timer when the native layer misbehaves: a start
--- that never commits, a stop that is refused, an action that re-enters while
--- the timer is being created or stopped, and a scheduler that delivers or
--- settles out of order. The engine must keep exactly one owner, never lose a
--- native timer that still runs, and never run a check twice.
---
--- FEATURES & RATIONALE:
--- 1. Native refusals go through the real scheduler; out-of-order deliveries go
---    through the scheduler port the engine accepts at M.init.
--- 2. The generation the engine returns to the activity path decides whether a
---    cleanup may clear the surface, so it is asserted through that cleanup.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.prediction_engine_runtime_fixture")

--- Counts the checks the timer runs.
--- @param world table
--- @param during function|nil Runs inside each check.
--- @return table checks { count = integer }
local function count_checks(world, during)
	local checks = { count = 0 }
	world.engine.perform_check = function(_, _, guard)
		checks.count = checks.count + 1
		if during then during(guard) end
	end
	return checks
end





-- ================================
-- ================================
-- ======= 1/ Stopping ============
-- ================================
-- ================================

helpers.describe("prediction engine: stopping the debounce", function()
	helpers.it("stops the native timer once and reports it once", function()
		World.run({}, function(world)
			local checks = count_checks(world)
			world.engine.start_timer(0.1)
			helpers.assert_eq(world.engine.stop_timer(), true)
			helpers.assert_eq({ world.timers[1].live, world.timers[1].stops }, { false, 1 })
			world.assert_logged("done", "Inactivity timer stopped.")
			world.logs = {}
			helpers.assert_eq(world.engine.stop_timer(), true, "nothing is left to stop")
			helpers.assert_eq(world.timers[1].stops, 1)
			helpers.assert_eq(world.logs, {})
			world.timers[1].fire()
			helpers.assert_eq(checks.count, 0, "a stopped timer delivered late asks for nothing")
		end)
	end)

	for _, mode in ipairs({ "false", "throw" }) do
		helpers.it("keeps the timer for a retry when the stop answers " .. mode, function()
			local port = World.manual_scheduler()
			World.run({ scheduler = port }, function(world)
				local checks = count_checks(world)
				world.engine.start_timer(0.1)
				port.cancel_mode = mode
				helpers.assert_eq(world.engine.stop_timer(), false)
				world.assert_logged_prefix("error", "Cannot stop inactivity timer: ",
					mode == "false" and "false" or "SCHEDULER_CANCEL_THROW")
				port.handles[1].fire()
				helpers.assert_eq(checks.count, 0, "a refused stop still withdraws the check")
				port.cancel_mode = nil
				helpers.assert_eq(world.engine.stop_timer(), true)
				helpers.assert_eq(port.cancels, 2, "the retry asks for the same timer again")
				helpers.assert_eq(port.handles[1].timer, nil)
			end)
		end)
	end

	helpers.it("asks for no second stop of a timer that ended by itself", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			world.engine.start_timer(0.1)
			port.settle(port.handles[1])
			world.logs = {}
			helpers.assert_eq(world.engine.stop_timer(), true)
			helpers.assert_eq(port.cancels, 0)
			helpers.assert_eq(world.logs, {}, "no timer was stopped, so none is reported")
		end)
	end)

	helpers.it("leaves a timer armed while the previous one was being stopped", function()
		World.run({}, function(world)
			local checks = count_checks(world)
			world.engine.start_timer(0.1)
			local nested
			world.on_running = function() nested = world.engine.start_timer(0.2) end
			helpers.assert_eq(world.engine.stop_timer(), false)
			helpers.assert_eq(nested, true)
			world.assert_logged("error", "Inactivity timer cleanup was superseded during native settlement.")
			helpers.assert_eq(world.timers[2].live, true)
			world.timers[2].fire()
			helpers.assert_eq(checks.count, 1, "the timer armed last still asks for its prediction")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Starting ============
-- ================================
-- ================================

helpers.describe("prediction engine: starting the debounce", function()
	helpers.it("replaces the waiting timer, which can then ask for nothing", function()
		World.run({}, function(world)
			local checks = count_checks(world)
			world.engine.start_timer(0.1)
			helpers.assert_eq(world.engine.start_timer(0.2), true)
			helpers.assert_eq(world.timers[1].live, false)
			world.timers[1].fire()
			helpers.assert_eq(checks.count, 0)
			world.timers[2].fire()
			helpers.assert_eq(checks.count, 1)
		end)
	end)

	helpers.it("arms no second timer while the first one refuses to stop", function()
		World.run({}, function(world)
			world.engine.start_timer(0.1)
			world.stop_refused = true
			helpers.assert_eq(world.engine.start_timer(0.2), false)
			helpers.assert_eq(#world.timers, 1)
			world.stop_refused = false
			local checks = count_checks(world)
			helpers.assert_eq(world.engine.start_timer(0.2), true)
			helpers.assert_eq(world.timers[1].live, false)
			world.timers[2].fire()
			helpers.assert_eq(checks.count, 1)
		end)
	end)

	helpers.it("refuses a native timer that did not start, and may start another", function()
		World.run({}, function(world)
			local checks = count_checks(world)
			world.start_refused = true
			helpers.assert_eq(world.engine.start_timer(0.1), false)
			world.assert_logged("error",
				"Cannot commit inactivity timer start; exact cleanup is retained.")
			helpers.assert_eq(world.timers[1].live, false)
			world.start_refused = false
			helpers.assert_eq(world.engine.start_timer(0.1), true)
			world.timers[1].fire()
			world.timers[2].fire()
			helpers.assert_eq(checks.count, 1)
		end)
	end)
end)

helpers.describe("prediction engine: debounce starts the scheduler refuses", function()
	helpers.it("cancels a timer its scheduler did not commit", function()
		local port = World.manual_scheduler()
		port.commits = false
		World.run({ scheduler = port }, function(world)
			local checks = count_checks(world)
			helpers.assert_eq(world.engine.start_timer(0.1), false)
			helpers.assert_eq(port.cancels, 1)
			helpers.assert_eq(port.handles[1].timer, nil)
			port.handles[1].fire()
			helpers.assert_eq(checks.count, 0)
		end)
	end)

	for _, mode in ipairs({ "false", "throw" }) do
		helpers.it("cancels a timer whose end cannot be observed (" .. mode .. ")", function()
			local port = World.manual_scheduler()
			port.observer_mode = mode
			World.run({ scheduler = port }, function(world)
				local checks = count_checks(world)
				helpers.assert_eq(world.engine.start_timer(0.1), false)
				world.assert_logged_prefix("error", "Inactivity timer settlement observer was not accepted: ",
					mode == "false" and "false" or "SETTLEMENT_OBSERVER_THROW")
				helpers.assert_eq(port.cancels, 1)
				port.handles[1].fire()
				helpers.assert_eq(checks.count, 0)
				port.observer_mode = nil
				helpers.assert_eq(world.engine.start_timer(0.1), true, "the next start is not blocked")
			end)
		end)
	end
end)

helpers.describe("prediction engine: interruptions while the debounce is created", function()
	-- A delivery the scheduler makes before it returned the handle has no owner yet.
	helpers.it("runs nothing for a delivery made while the timer is being created", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local checks = count_checks(world)
			port.on_after = function(handle) handle.fire() end
			world.engine.start_timer(0.1)
			helpers.assert_eq(checks.count, 0)
		end)
	end)

	helpers.it("keeps an uncommitted timer it could not cancel for the next stop", function()
		local port = World.manual_scheduler()
		port.commits, port.cancel_mode = false, "false"
		World.run({ scheduler = port }, function(world)
			helpers.assert_eq(world.engine.start_timer(0.1), false)
			helpers.assert_eq(port.cancels, 1)
			port.cancel_mode = nil
			helpers.assert_eq(world.engine.stop_timer(), true)
			helpers.assert_eq(port.handles[1].timer, nil, "the native timer is not forgotten")
		end)
	end)

	helpers.it("refuses a stop asked while the timer is being created, then gives that timer up", function()
		World.run({}, function(world)
			local checks = count_checks(world)
			local stopped
			world.on_start = function() stopped = world.engine.stop_timer() end
			helpers.assert_eq(world.engine.start_timer(0.1), false,
				"a timer withdrawn during its creation must not stay armed")
			helpers.assert_eq(stopped, false)
			world.assert_logged("error", "Inactivity timer acquisition is still unresolved.")
			helpers.assert_eq(world.timers[1].live, false)
			world.timers[1].fire()
			helpers.assert_eq(checks.count, 0)
		end)
	end)
end)





-- ================================================
-- ================================================
-- ======= 3/ Delivery And Activity Cleanup =======
-- ================================================
-- ================================================

helpers.describe("prediction engine: debounce delivery order", function()
	helpers.it("runs one check for a timer delivered twice and tells the scheduler which one ran", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local checks = count_checks(world)
			world.engine.start_timer(0.1)
			helpers.assert_eq(port.handles[1].fire(), true)
			world.logs = {}
			helpers.assert_eq(port.handles[1].fire(), false)
			helpers.assert_eq(checks.count, 1)
			helpers.assert_eq(world.logs, {}, "a duplicate is no superseded debounce")
		end)
	end)

	helpers.it("answers false for a check that was revoked before, revoked during, or that raised", function()
		for _, case in ipairs({ "before", "during", "raise" }) do
			local port = World.manual_scheduler()
			World.run({ scheduler = port }, function(world)
				count_checks(world, function()
					if case == "during" then world.engine.revoke_for_activity() end
					if case == "raise" then error("CHECK_THROW") end
				end)
				world.engine.start_timer(0.1)
				if case == "before" then world.engine.revoke_for_activity() end
				helpers.assert_eq(port.handles[1].fire(), false, case)
			end)
		end
	end)

	helpers.it("answers false when the deferral of a held check could not be armed", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			world.engine.set_llm_min_request_interval(2)
			world.engine.perform_check(true)
			world.state.buffer = "hello world, again "
			helpers.assert_eq(world.engine.start_timer(0.1), true)
			port.commits = false
			helpers.assert_eq(port.handles[1].fire(), false)
			helpers.assert_eq(#port.handles, 2, "the deferral was attempted")
		end)
	end)

	-- settle_activity_cancel(token) hides the surface only when no debounce was
	-- stopped or armed since the token: that is how these read the ownership.
	for _, order in ipairs({ "before", "after" }) do
		helpers.it("owns nothing more once its check ran and its timer ended " .. order .. " it", function()
			local port = World.manual_scheduler()
			World.run({ scheduler = port }, function(world)
				count_checks(world)
				world.engine.start_timer(0.1)
				if order == "before" then port.settle(port.handles[1]) end
				port.handles[1].fire()
				if order == "after" then port.settle(port.handles[1]) end
				local token = world.engine.revoke_for_activity()
				world.engine.stop_timer()
				helpers.assert_eq(world.engine.settle_activity_cancel(token), true)
				helpers.assert_eq(world.hides, 1, "no debounce was left to stop, so the surface is cleared")
			end)
		end)
	end
end)

helpers.describe("prediction engine: debounce authority against late endings and deliveries", function()
	helpers.it("lets a check run after its native timer ended", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local current
			count_checks(world, function(guard) current = guard() end)
			world.engine.start_timer(0.1)
			port.settle(port.handles[1])
			port.handles[1].fire()
			helpers.assert_eq(current, true)
		end)
	end)

	helpers.it("keeps the authority of a check whose native timer ends while it runs", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local current
			count_checks(world, function(guard)
				port.settle(port.handles[1])
				current = guard()
			end)
			world.engine.start_timer(0.1)
			port.handles[1].fire()
			helpers.assert_eq(current, true)
		end)
	end)

	helpers.it("keeps the waiting timer when the one it replaced is delivered late", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local current
			count_checks(world, function(guard) current = guard() end)
			world.engine.start_timer(0.1)
			world.engine.start_timer(0.2)
			port.handles[1].fire()
			helpers.assert_eq(current, nil)
			port.handles[2].fire()
			helpers.assert_eq(current, true, "the replaced timer must not take the new one's place away")
		end)
	end)

	helpers.it("runs nothing for a revoked timer, however often it is delivered", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local checks = count_checks(world)
			world.engine.start_timer(0.1)
			world.engine.revoke_for_activity()
			port.handles[1].fire()
			port.handles[1].fire()
			helpers.assert_eq(checks.count, 0)
		end)
	end)
end)

helpers.describe("prediction engine: what a finished debounce still owns", function()
	-- Each scenario ends the native timer behind the engine's back: once its
	-- business is over too, no later stop may count it as a debounce.
	for _, case in ipairs({
		{ name = "a stop forgot it", steps = function(world, port)
			port.settle(port.handles[1])
			world.engine.stop_timer()
		end },
		{ name = "it was stopped by a scheduler that tells so later", steps = function(world, port)
			port.tells_later = true
			world.engine.stop_timer()
		end },
		{ name = "its refused stop succeeded later", steps = function(world, port)
			port.cancel_mode = "false"
			world.engine.stop_timer()
			port.cancel_mode = nil
			port.settle(port.handles[1])
		end },
	}) do
		helpers.it("owns nothing more once " .. case.name, function()
			local port = World.manual_scheduler()
			World.run({ scheduler = port }, function(world)
				count_checks(world)
				world.engine.start_timer(0.1)
				case.steps(world, port)
				local token = world.engine.revoke_for_activity()
				helpers.assert_eq(world.engine.stop_timer(), true)
				helpers.assert_eq(world.engine.settle_activity_cancel(token), true)
				helpers.assert_eq(world.hides, 1)
			end)
		end)
	end

	helpers.it("owns nothing more once a timer revoked after it ended was delivered", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			count_checks(world)
			world.engine.start_timer(0.1)
			port.settle(port.handles[1])
			local token = world.engine.revoke_for_activity()
			port.handles[1].fire()
			world.engine.stop_timer()
			helpers.assert_eq(world.engine.settle_activity_cancel(token), true)
			helpers.assert_eq(world.hides, 1)
		end)
	end)

	helpers.it("keeps a debounce armed after the activity it is cleaned up for", function()
		World.run({}, function(world)
			world.engine.start_timer(0.1)
			local token = world.engine.revoke_for_activity()
			helpers.assert_eq(world.engine.start_timer(0.1), true)
			helpers.assert_eq(world.engine.settle_activity_cancel(token), true)
			helpers.assert_eq(world.timers[2].live, true)
			helpers.assert_eq(world.hides, 0)
		end)
	end)
end)

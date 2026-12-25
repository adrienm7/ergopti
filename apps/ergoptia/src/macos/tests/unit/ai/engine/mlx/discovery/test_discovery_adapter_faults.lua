--- tests/unit/ai/engine/mlx/discovery/test_discovery_adapter_faults.lua

--- ==============================================================================
--- MODULE: MLX discovery — adapter faults that look like a success
--- DESCRIPTION:
--- Pins what discovery does when an adapter raises a value a careless caller
--- would read as an acknowledgement, exposes no port at all, or settles a
--- capability while it fails. In each case the exact owner stays retained and
--- the log names the fault once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

--- Raises the value `true`: debug.traceback() hands a non-string error back
--- unchanged, so only the xpcall status tells this raise from an answer.
local function raise_true() error(true, 0) end

--- Counts the calls of one callback.
local function counter()
	local calls = { n = 0 }
	return calls, function() calls.n = calls.n + 1 end
end

--- Drives one started cycle until every route answered 404, which arms the cooldown.
local function exhaust_routes(world)
	World.reach_probes(world)
	for _ = 1, 4 do world.probe.requests[#world.probe.requests].answer(404) end
end





-- =================================
-- =================================
-- ======= 1/ Raised Success =======
-- =================================
-- =================================

helpers.describe("MLX discovery raised success values", function()
	helpers.it("retains a poll timer whose cancellation raises true", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			local scheduler = require("core.events.timer_scheduler")
			local cancel = scheduler.cancel
			scheduler.cancel = raise_true
			helpers.assert_eq(discovery.reset(), false)
			helpers.assert_eq(discovery.is_active(), true)
			scheduler.cancel = cancel
			helpers.assert_eq(discovery.reset(), true)
			helpers.assert_eq(#world.live(), 0)
		end)
	end)

	helpers.it("retains a curl whose termination raises true", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			world.tasks[1].terminate = raise_true
			local settled, pending = discovery.stop()
			helpers.assert_eq(settled, false)
			helpers.assert_nil(pending)
			helpers.assert_eq(discovery.is_active(), true)
			world.tasks[1].complete(15, "")
			helpers.assert_eq(discovery.is_active(), false)
		end)
	end)

	helpers.it("refuses to settle a probe whose cancellation raises true", function()
		World.discovery(function(world, discovery)
			world.probe.cancel = raise_true
			helpers.assert_eq(discovery.reset(), false)
			helpers.assert_eq(world.logged("error", "POST-probe cancellation retained exact HTTP debt"), 1)
		end)
	end)

	helpers.it("revokes a curl whose start raises true", function()
		World.discovery(function(world, discovery)
			local calls, callback = counter()
			local runner = require("core.process.adapters.shell_runner")
			local spawn = runner.spawn
			runner.spawn = function(...)
				local task = spawn(...)
				task.start = raise_true
				return task
			end
			world.terminate_outcomes = { "settled" }
			discovery.discover(callback)
			world.fire(0)
			helpers.assert_eq(world.tasks[1].terminate_calls, 1)
			helpers.assert_eq(calls.n, 1)
			helpers.assert_eq(discovery.is_active(), false)
		end)
	end)
end)

helpers.describe("MLX discovery raised values without an owner", function()
	helpers.it("never starts a task its raising spawn handed over", function()
		World.discovery(function(world, discovery)
			local starts, start = counter()
			local runner = require("core.process.adapters.shell_runner")
			runner.spawn = function() error({ start = start, terminate = function() return true, "settled" end }, 0) end
			discovery.discover()
			world.fire(0)
			helpers.assert_eq(starts.n, 0)
			helpers.assert_eq(discovery.is_active(), false)
			helpers.assert_eq(world.logged("error", "poll task construction did not commit"), 1)
		end)
	end)

	helpers.it("reports a timer observation that raises true", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = "false"
			world.probe.onSettled = nil
			require("core.events.timer_scheduler").onSettled = raise_true
			local calls, callback = counter()
			discovery.onSettled(callback)
			helpers.assert_eq(calls.n, 0)
			helpers.assert_eq(world.logged("error", "could not observe exact timer settlement: true."), 1)
			helpers.assert_eq(world.logged("error", "Discovery retained non-observable cleanup debt"), 1)
		end)
	end)

	helpers.it("reports a probe observation that raises true", function()
		World.discovery(function(world, discovery)
			world.probe.cancel_outcomes = "false"
			world.probe.onSettled = raise_true
			local calls, callback = counter()
			discovery.onSettled(callback)
			helpers.assert_eq(calls.n, 0)
			helpers.assert_eq(world.logged("error", "could not observe exact POST-probe settlement: true."), 1)
			helpers.assert_eq(world.logged("error", "Discovery retained non-observable cleanup debt"), 1)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Absent Ports =======
-- ===============================
-- ===============================

helpers.describe("MLX discovery absent adapter ports", function()
	helpers.it("names a missing termination once", function()
		World.discovery(function(world, discovery)
			world.spawn_outcomes = { "no_terminate" }
			discovery.discover()
			world.fire(0)
			helpers.assert_eq(discovery.stop(), false)
			helpers.assert_eq(world.logged("error", ""), 1, "a port known to be absent is never called")
			helpers.assert_eq(world.logged("error", "terminate() is unavailable"), 1)
		end)
	end)

	helpers.it("reports a missing HTTP cancellation as a plain refusal", function()
		World.discovery(function(world, discovery)
			world.probe.cancel = nil
			helpers.assert_eq(discovery.stop(), false)
			helpers.assert_eq(world.logged("error", "retained exact HTTP debt: false."), 1)
		end)
	end)

	helpers.it("calls no settlement port that does not exist", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = "false"
			world.probe.cancel_outcomes = "false"
			world.probe.onSettled = nil
			require("core.events.timer_scheduler").onSettled = nil
			discovery.onSettled(function() end)
			helpers.assert_eq(world.logged("error", "could not observe"), 0)
			helpers.assert_eq(world.logged("error", "Discovery retained non-observable cleanup debt"), 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Combined Debts ========
-- ==================================
-- ==================================

helpers.describe("MLX discovery combined cleanup debts", function()
	helpers.it("asks an idle scheduler to cancel nothing", function()
		World.discovery(function(world, discovery)
			helpers.assert_eq(discovery.stop(), true)
			helpers.assert_eq(world.cancel_calls, 0)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("starts a first cycle without cancelling anything", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			world.tasks[1].complete(7, "")
			helpers.assert_eq(world.cancel_calls, 0)
		end)
	end)

	for _, outcome in ipairs({ "throw", "bare" }) do
		helpers.it("cancels no timer when after() answers " .. outcome, function()
			World.discovery(function(world, discovery)
				world.after_outcomes = { outcome }
				discovery.discover()
				helpers.assert_eq(world.cancel_calls, 0, "an initial poll that owns no handle")
				discovery.discover()
				exhaust_routes(world)
				world.after_outcomes = { outcome }
				discovery.discover()
				helpers.assert_eq(#world.live(0), 1)
				helpers.assert_eq(world.cancel_calls, 0, "a cooldown that owns no handle")
			end)
		end)
	end

	helpers.it("releases a stale poll timer after one cancellation", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = { "false" }
			helpers.assert_eq(discovery.reset(), false)
			local cancels = world.cancel_calls
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(world.cancel_calls, cancels + 1)
		end)
	end)

	helpers.it("releases a stale curl after one settled termination", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			world.terminate_outcomes = { "false", "settled" }
			helpers.assert_eq(discovery.reset(), false)
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(world.tasks[1].terminate_calls, 2)
			helpers.assert_eq(discovery.stop(), true)
			helpers.assert_eq(world.tasks[1].terminate_calls, 2)
		end)
	end)
end)

helpers.describe("MLX discovery combined cooldown debts", function()
	helpers.it("releases the cooldown it cancelled", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			exhaust_routes(world)
			discovery.discover()
			helpers.assert_eq(discovery.is_active(), true)
			helpers.assert_eq(discovery.reset(), true)
			helpers.assert_eq(discovery.is_active(), false)
			local cancels = world.cancel_calls
			helpers.assert_eq(discovery.reset(), true)
			helpers.assert_eq(world.cancel_calls, cancels, "a released cooldown is not cancelled again")
		end)
	end)

	helpers.it("does not call a pending curl the only debt while an overdue cooldown resists", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			exhaust_routes(world)
			discovery.discover()
			-- The run loop is late: the next caller finds the window already spent.
			world.now = world.now + 5
			helpers.assert_eq(discovery.discover(), true)
			world.fire(0)
			helpers.assert_eq(#world.live(5), 1)
			world.cancel_outcomes = { "false" }
			local settled, pending = discovery.stop()
			helpers.assert_eq(settled, false)
			helpers.assert_nil(pending)
			settled, pending = discovery.stop()
			helpers.assert_eq({ settled, pending }, { false, "pending" })
		end)
	end)

	helpers.it("never observes a timer that settled while its cancellation raised", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.probe.onSettled = nil
			require("core.events.timer_scheduler").cancel = function(handle)
				if handle.timer ~= nil then world.settle_timer(handle) end
				error("LATE_CANCEL_FAULT")
			end
			local calls, callback = counter()
			discovery.onSettled(callback)
			helpers.assert_eq(calls.n, 0)
			helpers.assert_eq(world.observe_calls, 0)
			helpers.assert_eq(world.logged("error", "Discovery retained non-observable cleanup debt"), 1)
		end)
	end)
end)

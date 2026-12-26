--- tests/unit/ai/engine/mlx/discovery/test_discovery_callback_delivery.lua

--- ==============================================================================
--- MODULE: MLX discovery — callback delivery and its diagnostics
--- DESCRIPTION:
--- Pins that every settlement waiter is answered exactly once when one child's
--- settlement answers a sibling waiter, and that a callback that raises is
--- reported under the name of the contract it broke.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

--- Gives the logger stub the reporting of the real Logger.callback().
local function report_callback_errors()
	local logger = require("core.logger.engine.logger")
	logger.callback = function(channel, label, fn, ...)
		local ok, detail = xpcall(fn, debug.traceback, ...)
		if not ok then logger.error(channel, "Callback '%s' raised: %s.", label, tostring(detail)) end
		return ok, detail
	end
end

--- Counts the callback failures reported under one exact label, on any channel.
local function reported(world, label)
	local count = 0
	for _, line in ipairs(world.lines) do
		if line.text:find("Callback '" .. label .. "' raised", 1, true) then count = count + 1 end
	end
	return count
end

--- Raises like a broken caller.
local function broken() error("BROKEN_CALLER") end





-- =======================================
-- =======================================
-- ======= 1/ Settlement Waiters =========
-- =======================================
-- =======================================

helpers.describe("MLX discovery settlement delivery", function()
	helpers.it("answers two waiters once each when one child settles the other", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = { "false", "false" }
			world.probe.cancel_outcomes = { "false", "false" }
			local answered = { first = 0, second = 0 }
			discovery.onSettled(function() answered.first = answered.first + 1 end)
			discovery.onSettled(function() answered.second = answered.second + 1 end)
			helpers.assert_eq(answered, { first = 0, second = 0 })
			-- The first rejoin settles the probe, which answers the second waiter
			-- before the timer reaches that same waiter's own observer.
			world.settle_timer(world.live(0)[1].handle)
			helpers.assert_eq(answered, { first = 1, second = 1 })
		end)
	end)

	helpers.it("names the rejoin that found the debt", function()
		World.discovery(function(world, discovery)
			world.probe.cancel_outcomes = { "false" }
			discovery.onSettled(function() end)
			helpers.assert_eq(world.logged("error", "Discovery settlement observer POST-probe cancellation"), 1)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Broken Callbacks =========
-- =====================================
-- =====================================

helpers.describe("MLX discovery broken callbacks", function()
	helpers.it("names a settlement observer that raises", function()
		World.discovery(function(world, discovery)
			report_callback_errors()
			helpers.assert_eq(discovery.onSettled(broken), true)
			helpers.assert_eq(reported(world, "discovery settlement observer"), 1)
		end)
	end)

	helpers.it("names a waiter that raises and still answers the next one", function()
		World.discovery(function(world, discovery)
			report_callback_errors()
			local answered = 0
			discovery.discover(broken)
			discovery.discover(function() answered = answered + 1 end)
			World.reach_probes(world)
			world.probe.requests[1].answer(200)
			helpers.assert_eq(reported(world, "discovery on_done"), 1)
			helpers.assert_eq(answered, 1)
		end)
	end)

	helpers.it("withdraws only the refused caller from the queue", function()
		World.discovery(function(world, discovery)
			local kept, refused = 0, 0
			world.start_outcomes = { "false" }
			world.terminate_outcomes = { "false", "false", "false", "settled" }
			discovery.discover(function()
				discovery.discover(function() kept = kept + 1 end)
			end)
			world.fire(0)
			helpers.assert_eq(discovery.discover(function() refused = refused + 1 end), false)
			helpers.assert_eq(discovery.discover(), true)
			World.reach_probes(world)
			world.probe.requests[1].answer(200)
			helpers.assert_eq({ kept, refused }, { 1, 0 })
		end)
	end)
end)

helpers.describe("MLX discovery retries and immediate callers", function()
	helpers.it("retries at once after each separate infrastructure failure", function()
		World.discovery(function(world, discovery)
			local answered = 0
			local function waiter()
				answered = answered + 1
				discovery.discover(waiter)
			end
			world.spawn_outcomes = { "throw", "throw" }
			discovery.discover(waiter)
			for failure = 1, 2 do
				world.fire(0)
				helpers.assert_eq(answered, failure)
				helpers.assert_eq(#world.live(0), 1, "the queued waiter owns a new cycle")
			end
		end)
	end)

	helpers.it("still retries an infrastructure failure that follows a missing route", function()
		World.discovery(function(world, discovery)
			local answered = 0
			local function waiter()
				answered = answered + 1
				discovery.discover(waiter)
			end
			discovery.discover(waiter)
			World.reach_probes(world)
			for _ = 1, 4 do world.probe.requests[#world.probe.requests].answer(404) end
			helpers.assert_eq(answered, 1)
			helpers.assert_eq(world.logged("error", ""), 0, "a queued retry is not a fault")
			world.fire(5)
			world.spawn_outcomes = { "throw" }
			world.fire(0)
			helpers.assert_eq(answered, 2)
			helpers.assert_eq(#world.live(0), 1, "the queued waiter owns a new cycle")
		end)
	end)

	helpers.it("names an immediate caller that raises and still accepts it", function()
		World.discovery(function(world, discovery)
			World.complete_discovery(world, discovery)
			report_callback_errors()
			helpers.assert_eq(discovery.discover(broken), true)
			helpers.assert_eq(reported(world, "on_done"), 1)
		end)
	end)
end)

--- tests/unit/ai/engine/mlx/discovery/test_mlx_discovery_settlement.lua

--- ==============================================================================
--- MODULE: MLX discovery — activity, revocation and settlement
--- DESCRIPTION:
--- Pins which owner keeps discovery active, what stop(), reset() and resume()
--- answer for each refused cleanup, and when a settlement observer runs: once,
--- and only after the last retained owner is terminal.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

--- Counts the calls of one callback.
local function counter()
	local calls = { n = 0 }
	return calls, function() calls.n = calls.n + 1 end
end





-- ===========================
-- ===========================
-- ======= 1/ Activity =======
-- ===========================
-- ===========================

helpers.describe("MLX discovery activity", function()
	helpers.it("covers a whole cycle, its background probe included", function()
		World.discovery(function(world, discovery)
			helpers.assert_eq(discovery.is_active(), false)
			discovery.discover()
			helpers.assert_eq(discovery.is_active(), true)
			World.reach_probes(world)
			world.probe.active = false
			helpers.assert_eq(discovery.is_active(), true, "a cycle between two requests is still active")
			world.probe.requests[1].answer(200)
			helpers.assert_eq(discovery.is_active(), true, "the background chat probe is owned work")
			world.probe.requests[2].answer(200)
			helpers.assert_eq(discovery.is_active(), false)
		end)
	end)

	helpers.it("reports the HTTP client's own answer", function()
		World.discovery(function(world, discovery)
			world.probe.active = true
			helpers.assert_eq(discovery.is_active(), true)
			world.probe.active_outcome = "throw"
			helpers.assert_eq(discovery.is_active(), true, "an unreadable client is not proven idle")
			world.probe.isActive = nil
			helpers.assert_eq(discovery.is_active(), false)
		end)
	end)

	helpers.it("covers a waiter left behind by a scheduler that keeps refusing", function()
		World.discovery(function(world, discovery)
			world.after_outcomes = { "refuse", "refuse" }
			local waiter
			waiter = function() discovery.discover(waiter) end
			discovery.discover(waiter)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(discovery.is_active(), true)
			discovery.reset()
			helpers.assert_eq(discovery.is_active(), false)
		end)
	end)

	helpers.it("covers a curl or a timer that outlives its cycle", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			discovery.reset()
			helpers.assert_eq(discovery.is_active(), true)
			world.tasks[1].complete(15, "")
			helpers.assert_eq(discovery.is_active(), false)
			helpers.assert_eq(#world.live(), 0, "a revoked curl must not rearm the poll")
			discovery.discover()
			world.cancel_outcomes = { "false" }
			discovery.reset()
			helpers.assert_eq(discovery.is_active(), true)
			world.fire(0)
			helpers.assert_eq(discovery.is_active(), false)
			helpers.assert_eq(#world.tasks, 1, "a revoked timer must not poll")
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Admission =======
-- ============================
-- ============================

helpers.describe("MLX discovery admission", function()
	helpers.it("refuses a paused script without keeping its callback", function()
		World.discovery(function(world, discovery)
			world.paused = true
			local calls, callback = counter()
			helpers.assert_eq(discovery.discover(callback), false)
			helpers.assert_eq(world.after_calls, 0)
			helpers.assert_eq(discovery.is_active(), false)
			helpers.assert_eq(world.logged("debug", "script is paused"), 1)
			world.paused = false
			World.complete_discovery(world, discovery)
			helpers.assert_eq(calls.n, 0)
		end)
	end)

	helpers.it("needs an explicit pause publication to refuse", function()
		for _, surface in ipairs({ false, "loaded", {}, { is_paused = function() return "yes" end } }) do
			World.discovery(function(world, discovery)
				package.loaded["shortcuts.engine.script_control"] = surface
				helpers.assert_eq(discovery.discover(), true)
				helpers.assert_eq(#world.live(0), 1)
			end)
		end
	end)

	helpers.it("refuses every caller between stop and resume", function()
		World.discovery(function(world, discovery)
			local old, old_callback = counter()
			discovery.discover(old_callback)
			helpers.assert_eq(discovery.stop(), true)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(discovery.is_active(), false)
			helpers.assert_eq(discovery.discover(old_callback), false)
			helpers.assert_eq(world.logged("debug", "lifecycle owner is quiesced"), 1)
			helpers.assert_eq(discovery.resume(), true)
			local new, new_callback = counter()
			helpers.assert_eq(discovery.discover(new_callback), true)
			World.reach_probes(world)
			world.probe.requests[1].answer(200)
			helpers.assert_eq({ old.n, new.n }, { 0, 1 })
		end)
	end)

	helpers.it("stays open across a reset", function()
		World.discovery(function(world, discovery)
			local old, old_callback = counter()
			discovery.discover(old_callback)
			helpers.assert_eq(discovery.reset(), true)
			helpers.assert_eq(#world.live(), 0)
			local new, new_callback = counter()
			helpers.assert_eq(discovery.discover(new_callback), true)
			World.reach_probes(world)
			world.probe.requests[1].answer(200)
			helpers.assert_eq({ old.n, new.n }, { 0, 1 })
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Refused Cleanup =======
-- ==================================
-- ==================================

helpers.describe("MLX discovery refused cleanup, part 1", function()
	for _, operation in ipairs({ "stop", "reset", "resume" }) do
		for _, outcome in ipairs({ "false", "nil", "throw" }) do
			helpers.it(operation .. " is false after a poll timer cancellation answering " .. outcome, function()
				World.discovery(function(world, discovery)
					discovery.discover()
					world.cancel_outcomes = { outcome }
					helpers.assert_eq({ discovery[operation]() }, { false })
					helpers.assert_eq(#world.live(), 1)
					helpers.assert_eq(world.logged("error",
						"Cannot cancel Discovery " .. operation .. " poll timer; handle retained"), 1)
					helpers.assert_eq(discovery[operation](), true)
					helpers.assert_eq(#world.live(), 0)
				end)
			end)

			helpers.it(operation .. " is false after a probe cancellation answering " .. outcome, function()
				World.discovery(function(world, discovery)
					world.probe.cancel_outcomes = { outcome }
					helpers.assert_eq({ discovery[operation]() }, { false })
					helpers.assert_eq(world.logged("error",
						"Discovery " .. operation .. " POST-probe cancellation retained exact HTTP debt"), 1)
					helpers.assert_eq(discovery[operation](), true)
					helpers.assert_eq(world.probe.cancel_calls, 2)
				end)
			end)

			helpers.it(operation .. " is a plain refusal after a termination answering " .. outcome, function()
				World.discovery(function(world, discovery)
					discovery.discover()
					world.fire(0)
					world.terminate_outcomes = { outcome, "settled" }
					local settled, pending = discovery[operation]()
					helpers.assert_eq(settled, false)
					if operation ~= "resume" then helpers.assert_nil(pending) end
					helpers.assert_eq(world.logged("error",
						"Cannot terminate Discovery " .. operation .. " poll task; handle retained"), 1)
					helpers.assert_eq(discovery[operation](), true)
					helpers.assert_eq(world.tasks[1].terminate_calls, 2)
					helpers.assert_eq(discovery[operation](), true)
					helpers.assert_eq(world.tasks[1].terminate_calls, 2, "a settled task is released")
				end)
			end)
		end
	end

	helpers.it("reports only a delivered SIGTERM as pending", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			local settled, pending = discovery.stop()
			helpers.assert_eq({ settled, pending }, { false, "pending" })
			helpers.assert_eq(world.logged("debug", "Discovery stop poll task termination is pending"), 1)
			helpers.assert_eq(world.logged("error", ""), 0)
			world.probe.cancel_outcomes = { "false" }
			settled, pending = discovery.stop()
			helpers.assert_eq(settled, false)
			helpers.assert_nil(pending, "an HTTP refusal is not a pending exit")
		end)
	end)

	helpers.it("refuses a caller while the revoked curl has not exited", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			helpers.assert_eq({ discovery.reset() }, { false, "pending" })
			helpers.assert_eq(discovery.discover(), false, "the old curl still owns the poll")
			helpers.assert_eq(#world.live(), 0)
			world.tasks[1].complete(15, "")
			helpers.assert_eq(discovery.discover(), true)
		end)
	end)
end)

helpers.describe("MLX discovery refused cleanup, part 2", function()
	helpers.it("refuses a task that cannot be terminated and a client that cannot be cancelled", function()
		World.discovery(function(world, discovery)
			world.spawn_outcomes = { "no_terminate" }
			discovery.discover()
			world.fire(0)
			helpers.assert_eq({ discovery.stop() }, { false })
			helpers.assert_eq(world.logged("error", "poll task; terminate() is unavailable"), 1)
			world.tasks[1].complete(0, "")
			helpers.assert_eq(#world.probe.requests, 0)
			world.probe.cancel = nil
			helpers.assert_eq(discovery.resume(), false)
			helpers.assert_eq(discovery.discover(), false)
		end)
	end)

	helpers.it("cancels a pending cooldown and retains the one it cannot", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.reach_probes(world)
			for _ = 1, 4 do world.probe.requests[#world.probe.requests].answer(404) end
			discovery.discover()
			world.cancel_outcomes = { "false" }
			helpers.assert_eq({ discovery.stop() }, { false })
			helpers.assert_eq(world.logged("error", "Cannot cancel Discovery stop cooldown timer"), 1)
			helpers.assert_eq(#world.live(5), 1)
			helpers.assert_eq(discovery.stop(), true)
			helpers.assert_eq(#world.live(), 0)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 4/ Settlement Observer =======
-- ======================================
-- ======================================

helpers.describe("MLX discovery settlement observer, part 1", function()
	helpers.it("refuses a non-callable observer and answers an idle owner at once", function()
		World.discovery(function(world, discovery)
			helpers.assert_eq(discovery.onSettled("later"), false)
			helpers.assert_eq(world.probe.cancel_calls, 0)
			local calls, callback = counter()
			helpers.assert_eq(discovery.onSettled(callback), true)
			helpers.assert_eq(calls.n, 1)
			discovery.discover()
			world.fire(0)
			world.tasks[1].complete(7, "")
			helpers.assert_eq(calls.n, 1, "an answered observer is forgotten")
		end)
	end)

	helpers.it("contains an observer that raises", function()
		World.discovery(function(_, discovery)
			helpers.assert_eq(discovery.onSettled(function() error("OBSERVER") end), true)
			helpers.assert_eq(discovery.onSettled(function() end), true)
		end)
	end)

	helpers.it("waits for the exact timer its cancellation left alive", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = "false"
			local calls, callback = counter()
			helpers.assert_eq(discovery.onSettled(callback), true)
			helpers.assert_eq(calls.n, 0)
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			world.settle_timer(world.live(0)[1].handle)
			helpers.assert_eq(calls.n, 1)
			helpers.assert_eq(discovery.is_active(), true, "the cycle itself was not revoked")
			discovery.stop()
			helpers.assert_eq(calls.n, 1)
		end)
	end)

	helpers.it("waits for the exact cooldown its cancellation left alive", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.reach_probes(world)
			for _ = 1, 4 do world.probe.requests[#world.probe.requests].answer(404) end
			discovery.discover()
			world.cancel_outcomes = { "false" }
			world.probe.onSettled = nil
			local calls, callback = counter()
			discovery.onSettled(callback)
			helpers.assert_eq(calls.n, 0)
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			world.settle_timer(world.live(5)[1].handle)
			helpers.assert_eq(calls.n, 1)
		end)
	end)

	helpers.it("waits for the curl's native exit and answers every waiter once", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			discovery.stop()
			world.probe.onSettled = nil
			local first, first_callback = counter()
			local second, second_callback = counter()
			discovery.onSettled(first_callback)
			discovery.onSettled(second_callback)
			helpers.assert_eq({ first.n, second.n }, { 0, 0 })
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			world.tasks[1].complete(15, "")
			helpers.assert_eq({ first.n, second.n }, { 1, 1 })
		end)
	end)
end)

helpers.describe("MLX discovery settlement observer, part 2", function()
	helpers.it("waits for the POST probe the client could not cancel", function()
		World.discovery(function(world, discovery)
			world.probe.cancel_outcomes = { "false" }
			local calls, callback = counter()
			discovery.onSettled(callback)
			helpers.assert_eq(calls.n, 0)
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			world.probe.settle()
			helpers.assert_eq(calls.n, 1)
		end)
	end)

	helpers.it("rejoins the whole owner after each child, observing each child once", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = { "false", "false" }
			world.probe.cancel_outcomes = { "false", "false" }
			local calls, callback = counter()
			discovery.onSettled(callback)
			helpers.assert_eq({ world.observe_calls, #world.probe.observers }, { 1, 1 })
			world.probe.settle()
			helpers.assert_eq(calls.n, 0, "one settled child is not the whole owner")
			helpers.assert_eq({ world.observe_calls, #world.probe.observers }, { 1, 0 })
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			world.settle_timer(world.live(0)[1].handle)
			helpers.assert_eq(calls.n, 1)
		end)
	end)

	helpers.it("observes the probe once while the timer settles first", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = { "false" }
			world.probe.cancel_outcomes = { "false", "false" }
			local calls, callback = counter()
			discovery.onSettled(callback)
			world.settle_timer(world.live(0)[1].handle)
			helpers.assert_eq(calls.n, 0)
			helpers.assert_eq(#world.probe.observers, 1)
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			world.probe.settle()
			helpers.assert_eq(calls.n, 1)
		end)
	end)

	helpers.it("answers once when its own cancellation settles the observed timer", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = { "false" }
			world.probe.cancel_outcomes = { "false" }
			local calls, callback = counter()
			discovery.onSettled(callback)
			-- The probe settles: the rejoin cancels the timer, whose settlement
			-- re-enters the same waiter before the rejoin has finished.
			world.probe.settle()
			helpers.assert_eq(calls.n, 1)
		end)
	end)

	helpers.it("says so when the probe settled but still refuses its cancellation", function()
		World.discovery(function(world, discovery)
			world.probe.cancel_outcomes = "false"
			local calls, callback = counter()
			discovery.onSettled(callback)
			world.probe.settle()
			helpers.assert_eq(calls.n, 0)
			helpers.assert_eq(#world.probe.observers, 0)
			helpers.assert_eq(world.logged("error", "Discovery retained non-observable cleanup debt"), 1)
		end)
	end)
end)

helpers.describe("MLX discovery settlement observer, part 3", function()
	for _, outcome in ipairs({ "false", "nil", "throw" }) do
		helpers.it("reports a timer observation answering " .. outcome .. " and can retry it", function()
			World.discovery(function(world, discovery)
				discovery.discover()
				world.cancel_outcomes = { "false", "false" }
				world.observe_outcomes = { outcome }
				world.probe.cancel_outcomes = { "false" }
				local calls, callback = counter()
				discovery.onSettled(callback)
				helpers.assert_eq(world.logged("error", "could not observe exact timer settlement"), 1)
				world.probe.settle()
				helpers.assert_eq(world.observe_calls, 2)
				world.settle_timer(world.live(0)[1].handle)
				helpers.assert_eq(calls.n, 1)
			end)
		end)

		helpers.it("reports a probe observation answering " .. outcome .. " and can retry it", function()
			World.discovery(function(world, discovery)
				discovery.discover()
				world.cancel_outcomes = { "false" }
				world.probe.cancel_outcomes = { "false", "false" }
				world.probe.observe_outcomes = { outcome }
				local calls, callback = counter()
				discovery.onSettled(callback)
				helpers.assert_eq(world.logged("error", "could not observe exact POST-probe settlement"), 1)
				world.settle_timer(world.live(0)[1].handle)
				helpers.assert_eq(#world.probe.observers, 1)
				world.probe.settle()
				helpers.assert_eq(calls.n, 1)
			end)
		end)
	end

	helpers.it("reports debts that expose no settlement port", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = { "false" }
			world.probe.cancel_outcomes = { "false" }
			world.probe.onSettled = nil
			require("core.events.timer_scheduler").onSettled = nil
			local calls, callback = counter()
			helpers.assert_eq(discovery.onSettled(callback), true)
			helpers.assert_eq(calls.n, 0)
			helpers.assert_eq(world.logged("error", "Discovery retained non-observable cleanup debt"), 1)
		end)
	end)
end)

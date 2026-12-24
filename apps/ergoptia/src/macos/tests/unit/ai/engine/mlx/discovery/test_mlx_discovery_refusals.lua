--- tests/unit/ai/engine/mlx/discovery/test_mlx_discovery_refusals.lua

--- ==============================================================================
--- MODULE: MLX discovery — cooldown and native refusals
--- DESCRIPTION:
--- Pins the delay between two discovery cycles and how a refused timer, curl
--- or POST closes a cycle, answers its waiters and stays retryable.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")





-- ===========================
-- ===========================
-- ======= 1/ Cooldown =======
-- ===========================
-- ===========================

helpers.describe("MLX discovery cooldown between cycles, part 1", function()
	helpers.it("defers the next cycle by what remains of five seconds, once", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.exhaust_routes(world)
			world.now = world.now + 1.5
			local answered = 0
			helpers.assert_eq(discovery.discover(function() answered = answered + 1 end), true)
			helpers.assert_eq(discovery.discover(function() answered = answered + 1 end), true)
			helpers.assert_eq(#world.live(), 1)
			helpers.assert_eq(world.live()[1].delay, 3.5)
			helpers.assert_eq(discovery.is_active(), true)
			helpers.assert_eq(world.logged("debug", "retry deferred 3.50s"), 1)
			world.fire(3.5)
			helpers.assert_eq(#world.live(0), 1)
			World.reach_probes(world)
			world.probe.requests[#world.probe.requests].answer(200)
			helpers.assert_eq(answered, 2)
		end)
	end)

	helpers.it("defers at 4.5 seconds and starts at once at five", function()
		for waited, expected in pairs({ [4.5] = 0.5, [5] = 0 }) do
			World.discovery(function(world, discovery)
				discovery.discover()
				World.exhaust_routes(world)
				world.now = world.now + waited
				discovery.discover()
				helpers.assert_eq(world.live()[1].delay, expected)
			end)
		end
	end)

	helpers.it("is not deferred twice when its timer fires early", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.exhaust_routes(world)
			discovery.discover()
			local entry = world.live(5)[1]
			world.settle_timer(entry.handle)
			entry.fn()
			helpers.assert_eq(#world.live(5), 0)
			helpers.assert_eq(#world.live(0), 1)
		end)
	end)

	helpers.it("ignores a duplicate delivery from an earlier cooldown", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.exhaust_routes(world)
			discovery.discover()
			local first = world.fire(5)
			World.exhaust_routes(world)
			discovery.discover()
			first.fn()
			helpers.assert_eq(#world.live(5), 1)
			helpers.assert_eq(#world.live(0), 0)
		end)
	end)

	helpers.it("starts nothing while its fired timer keeps cleanup debt", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.exhaust_routes(world)
			discovery.discover()
			world.live(5)[1].fn()
			helpers.assert_eq(#world.live(0), 0)
			helpers.assert_eq(discovery.is_active(), true)
			helpers.assert_eq(world.logged("error", "cooldown fired with exact timer cleanup debt retained"), 1)
		end)
	end)
end)

helpers.describe("MLX discovery cooldown between cycles, part 2", function()
	helpers.it("starts nothing for a cooldown revoked by a reset that could not cancel it", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.exhaust_routes(world)
			discovery.discover()
			world.cancel_outcomes = { "false" }
			helpers.assert_eq(discovery.reset(), false)
			helpers.assert_eq(discovery.is_active(), true)
			world.fire(5)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(discovery.is_active(), false)
		end)
	end)

	for _, revoke in ipairs({ "reset", "stop" }) do
		helpers.it("is forgotten after " .. revoke, function()
			World.discovery(function(world, discovery)
				discovery.discover()
				World.exhaust_routes(world)
				discovery.discover()
				helpers.assert_eq(discovery[revoke](), true)
				helpers.assert_eq(#world.live(), 0)
				helpers.assert_eq(discovery.resume(), true)
				discovery.discover()
				helpers.assert_eq(#world.live(0), 1)
			end)
		end)
	end

	for _, outcome in ipairs({ "refuse", "throw", "bare", "debt" }) do
		helpers.it("starts at once when its own timer answers " .. outcome, function()
			World.discovery(function(world, discovery)
				discovery.discover()
				World.exhaust_routes(world)
				world.after_outcomes = { outcome }
				helpers.assert_eq(discovery.discover(), true)
				helpers.assert_eq(#world.live(), 1)
				helpers.assert_eq(#world.live(0), 1)
				helpers.assert_eq(world.logged("error", "Discovery cooldown timer did not commit"), 1)
			end)
		end)
	end

	helpers.it("retains a cooldown it can neither commit nor cancel", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.exhaust_routes(world)
			world.after_outcomes = { "debt" }
			world.cancel_outcomes = { "false" }
			local before = world.after_calls
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(world.after_calls, before + 1)
			helpers.assert_eq(#world.live(5), 1)
			helpers.assert_eq(discovery.is_active(), true)
			helpers.assert_eq(world.logged("error", "Cannot cancel invalid discovery cooldown timer"), 1)
			helpers.assert_eq(discovery.reset(), true)
			helpers.assert_eq(#world.live(), 0)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Native Refusals =======
-- ==================================
-- ==================================

helpers.describe("MLX discovery native refusals, part 1", function()
	for _, outcome in ipairs({ "refuse", "throw", "bare", "debt" }) do
		helpers.it("reports an initial poll timer that answers " .. outcome, function()
			World.discovery(function(world, discovery)
				local answered = 0
				world.after_outcomes = { outcome }
				helpers.assert_eq(discovery.discover(function() answered = answered + 1 end), false)
				helpers.assert_eq(answered, 1)
				helpers.assert_eq(#world.live(), 0)
				helpers.assert_eq(discovery.is_active(), false)
				helpers.assert_eq(world.logged("error", "Discovery initial poll timer did not commit"), 1)
				helpers.assert_eq(discovery.discover(), true)
				helpers.assert_eq(#world.live(0), 1, "an infrastructure failure earns no cooldown")
			end)
		end)
	end

	helpers.it("retains an uncommitted poll timer it cannot cancel and retries it", function()
		World.discovery(function(world, discovery)
			world.after_outcomes = { "debt" }
			world.cancel_outcomes = { "false" }
			helpers.assert_eq(discovery.discover(), false)
			helpers.assert_eq(discovery.is_active(), true)
			helpers.assert_eq(world.logged("error", "Cannot cancel initial invalid poll timer"), 1)
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(#world.live(), 1)
			world.fire(0)
			helpers.assert_eq(#world.tasks, 1)
		end)
	end)

	for _, outcome in ipairs({ "throw", "nil", "no_start" }) do
		helpers.it("closes the cycle when the curl spawn answers " .. outcome, function()
			World.discovery(function(world, discovery)
				local answered = 0
				world.spawn_outcomes = { outcome }
				discovery.discover(function() answered = answered + 1 end)
				world.fire(0)
				helpers.assert_eq(answered, 1)
				helpers.assert_eq(discovery.is_active(), false)
				helpers.assert_eq(world.logged("error", "poll task construction did not commit"), 1)
				discovery.discover()
				helpers.assert_eq(#world.live(0), 1, "an infrastructure failure earns no cooldown")
			end)
		end)
	end

	for _, outcome in ipairs({ "false", "nil", "throw" }) do
		helpers.it("revokes the curl whose start answers " .. outcome, function()
			World.discovery(function(world, discovery)
				local answered = 0
				world.start_outcomes = { outcome }
				world.terminate_outcomes = { "settled" }
				discovery.discover(function() answered = answered + 1 end)
				world.fire(0)
				helpers.assert_eq(answered, 1)
				helpers.assert_eq(world.tasks[1].terminate_calls, 1)
				helpers.assert_eq(discovery.is_active(), false)
				helpers.assert_eq(world.logged("error", "Discovery poll task start did not commit"), 1)
				discovery.discover()
				helpers.assert_eq(#world.live(0), 1)
			end)
		end)
	end
end)

helpers.describe("MLX discovery native refusals, part 2", function()
	helpers.it("retains the uncommitted curl whose revocation is refused", function()
		World.discovery(function(world, discovery)
			world.start_outcomes = { "false" }
			world.terminate_outcomes = { "false", "false", "settled" }
			discovery.discover()
			world.fire(0)
			helpers.assert_eq(discovery.is_active(), true)
			helpers.assert_eq(world.logged("error", "Cannot terminate uncommitted discovery poll task; handle"), 1)
			local answered = 0
			helpers.assert_eq(discovery.discover(function() answered = answered + 1 end), false)
			helpers.assert_eq(world.logged("error", "Cannot terminate stale discovery poll task; handle"), 1)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(discovery.discover(), true)
			World.reach_probes(world)
			world.probe.requests[1].answer(200)
			helpers.assert_eq(answered, 0, "a refused caller is withdrawn from the queue")
		end)
	end)

	helpers.it("refuses a caller while the previous poll timer resists, then recovers", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.cancel_outcomes = { "false", "false" }
			helpers.assert_eq(discovery.reset(), false)
			local refused, accepted = 0, 0
			helpers.assert_eq(discovery.discover(function() refused = refused + 1 end), false)
			helpers.assert_eq(world.logged("error", "Cannot cancel stale discovery poll timer"), 1)
			helpers.assert_eq(discovery.discover(function() accepted = accepted + 1 end), true)
			helpers.assert_eq(#world.live(), 1)
			World.reach_probes(world)
			world.probe.requests[1].answer(200)
			helpers.assert_eq({ refused, accepted }, { 0, 1 })
		end)
	end)

	helpers.it("closes the cycle when the first POST probe raises", function()
		World.discovery(function(world, discovery)
			local answered = 0
			world.probe.post_outcomes = { "throw" }
			discovery.discover(function() answered = answered + 1 end)
			World.reach_probes(world)
			helpers.assert_eq(answered, 1)
			helpers.assert_eq(discovery.is_discovered(), false)
			helpers.assert_eq(world.logged("error", "poll completion callback raised"), 1)
			discovery.discover()
			helpers.assert_eq(#world.live(0), 1, "an infrastructure failure earns no cooldown")
		end)
	end)

	helpers.it("closes the cycle when the poll itself raises", function()
		World.discovery(function(world, discovery)
			local answered = 0
			discovery.discover(function() answered = answered + 1 end)
			local entry = world.live(0)[1]
			world.settle_timer(entry.handle)
			world.now = nil
			entry.fn()
			helpers.assert_eq(answered, 1)
			helpers.assert_eq(world.logged("error", "Discovery initial poll callback raised"), 1)
			world.now = 2000
			discovery.discover()
			helpers.assert_eq(#world.live(0), 1)
		end)
	end)
end)

helpers.describe("MLX discovery native refusals, part 3", function()
	helpers.it("contains a retry dispatch that raises and accepts the next caller", function()
		World.discovery(function(world, discovery)
			discovery.discover(function()
				world.now = nil
				discovery.discover(function() end)
			end)
			World.exhaust_routes(world)
			helpers.assert_eq(world.logged("error", "Discovery callback retry dispatch raised"), 1)
			world.now = 9000
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(#world.live(0), 1)
		end)
	end)

	helpers.it("starts no retry for a waiter that re-enters without a callback", function()
		World.discovery(function(world, discovery)
			local admitted
			discovery.discover(function() admitted = discovery.discover() end)
			World.exhaust_routes(world)
			helpers.assert_eq(admitted, true)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(discovery.is_active(), false)
		end)
	end)
end)

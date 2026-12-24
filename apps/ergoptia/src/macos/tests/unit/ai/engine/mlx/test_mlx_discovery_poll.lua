--- tests/unit/ai/engine/mlx/test_mlx_discovery_poll.lua

--- ==============================================================================
--- MODULE: MLX discovery — reachability poll, backoff and cooldown
--- DESCRIPTION:
--- Pins the pacing of the /v1/models poll: the exact curl command, the backoff
--- ladder and its persistence, the awake-time budget, the cooldown between two
--- cycles, and every native refusal along that path.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

--- Fails the running poll of the current cycle and returns the next delay.
local function miss(world)
	world.tasks[#world.tasks].complete(7, "")
	return world.live()[1].delay
end

--- Drives one started cycle to its give-up, which starts the cooldown.
local function give_up(world)
	world.now = world.now + 180
	local entry = world.live()[1]
	world.settle_timer(entry.handle)
	entry.fn()
end

--- Drives one started cycle until every route answered 404.
local function exhaust_routes(world)
	World.reach_probes(world)
	for _ = 1, 4 do world.probe.requests[#world.probe.requests].answer(404) end
end





-- ===============================
-- ===============================
-- ======= 1/ Curl Command =======
-- ===============================
-- ===============================

helpers.describe("MLX discovery poll command", function()
	helpers.it("spawns one bounded curl without keep-alive on the next tick", function()
		World.discovery(function(world, discovery)
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(#world.tasks, 0, "the poll never runs inside discover()")
			helpers.assert_eq(#world.live(0), 1)
			world.fire(0)
			helpers.assert_eq(#world.tasks, 1)
			helpers.assert_eq(world.tasks[1].executable, "/usr/bin/curl")
			helpers.assert_eq(world.tasks[1].args, {
				"--silent", "--max-time", "5", "--no-keepalive",
				"-H", "Connection: close", World.BASE_URL .. "/v1/models",
			})
			helpers.assert_eq(world.tasks[1].start_calls, 1)
			helpers.assert_eq(world.logged("debug", "polling /v1/models (elapsed=0.0s)"), 1)
			world.tasks[1].complete(0, "{}")
			helpers.assert_eq(world.logged("debug", "/v1/models -> HTTP 200."), 1)
			helpers.assert_eq(world.logged("info", "server reachable on /v1/models"), 1)
			helpers.assert_eq(#world.probe.requests, 1)
		end)
	end)

	helpers.it("starts one cycle for any number of callers and answers each once", function()
		World.discovery(function(world, discovery)
			local order = {}
			for index = 1, 3 do
				helpers.assert_eq(discovery.discover(function() order[#order + 1] = index end), true)
			end
			helpers.assert_eq(world.after_calls, 1)
			World.reach_probes(world)
			helpers.assert_eq(#world.tasks, 1)
			world.probe.requests[1].answer(200)
			helpers.assert_eq(order, { 1, 2, 3 })
		end)
	end)

	helpers.it("answers at once when the routes are known", function()
		World.discovery(function(world, discovery)
			World.complete_discovery(world, discovery)
			local timers, answered = world.after_calls, 0
			helpers.assert_eq(discovery.discover(function() answered = answered + 1 end), true)
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(answered, 1)
			helpers.assert_eq(world.after_calls, timers)
			discovery.mark_undiscovered()
			helpers.assert_eq(discovery.is_discovered(), false)
			discovery.discover(function() answered = answered + 1 end)
			helpers.assert_eq(answered, 1)
			helpers.assert_true(world.after_calls > timers)
		end)
	end)

	helpers.it("ignores a second delivery of a fired timer and of a finished curl", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			local entry = world.fire(0)
			entry.fn()
			helpers.assert_eq(#world.tasks, 1)
			world.tasks[1].complete(0, "{}")
			world.tasks[1].complete(0, "{}")
			helpers.assert_eq(#world.probe.requests, 1)
		end)
	end)

	helpers.it("spawns nothing while the fired timer still holds its native capability", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.live(0)[1].fn()
			helpers.assert_eq(#world.tasks, 0)
			helpers.assert_eq(discovery.is_active(), true)
			helpers.assert_eq(world.logged("error", "poll fired with exact timer cleanup debt retained"), 1)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Expected Model =======
-- =================================
-- =================================

helpers.describe("MLX discovery expected model notice", function()
	--- Counts the notices of one poll whose cache list is `body`.
	local function notices(expected, body)
		local count
		World.discovery(function(world, discovery)
			discovery.set_expected_model_id(expected)
			discovery.discover()
			world.fire(0)
			world.tasks[1].complete(0, body)
			helpers.assert_eq(#world.probe.requests, 1, "the notice never blocks the probes")
			count = world.logged("warn", "expected model '" .. tostring(expected) .. "' not visible")
		end)
		return count
	end

	helpers.it("warns only when the listed models lack the expected name", function()
		helpers.assert_eq(notices("Qwen3.5-2B", '{"id":"mlx-community/qwen3.5-2b-4bit"}'), 0)
		helpers.assert_eq(notices("qwen3.5-2b", '{"id":"mlx-community/QWEN3.5-2B-4bit"}'), 0)
		helpers.assert_eq(notices("Qwen3.5-2B", '{"id":"mlx-community/gemma"}'), 1)
	end)

	helpers.it("compares the name literally", function()
		helpers.assert_eq(notices("Qwen3.5", '{"id":"qwen3x5"}'), 1)
	end)

	helpers.it("treats an absent body as an empty list and an absent name as no expectation", function()
		helpers.assert_eq(notices("Qwen", nil), 1)
		helpers.assert_eq(notices(nil, "{}"), 0)
	end)

	helpers.it("forgets the expected name on reset", function()
		World.discovery(function(world, discovery)
			discovery.set_expected_model_id("Qwen")
			discovery.reset()
			discovery.discover()
			World.reach_probes(world)
			helpers.assert_eq(world.logged("warn", "not visible"), 0)
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 3/ Backoff =======
-- ==========================
-- ==========================

helpers.describe("MLX discovery backoff", function()
	helpers.it("doubles from one second to the ten-second cap", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			local delays = {}
			for index = 1, 6 do
				delays[index] = miss(world)
				if index < 6 then world.fire(delays[index]) end
			end
			helpers.assert_eq(delays, { 1, 2, 4, 8, 10, 10 })
			helpers.assert_eq(world.logged("debug", "/v1/models -> HTTP -1."), 6)
			helpers.assert_eq(world.logged("debug", "server not ready — next probe in 4.0s."), 1)
			helpers.assert_eq(#world.probe.requests, 0)
		end)
	end)

	helpers.it("carries the grown delay into the cycle after a failure", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			helpers.assert_eq(miss(world), 1)
			world.fire(1)
			helpers.assert_eq(miss(world), 2)
			give_up(world)
			world.now = world.now + 5
			discovery.discover()
			world.fire(0)
			helpers.assert_eq(miss(world), 4)
		end)
	end)

	helpers.it("returns to one second after a success", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			miss(world)
			world.fire(1)
			world.tasks[2].complete(0, "{}")
			world.probe.requests[1].answer(200)
			discovery.reset()
			discovery.discover()
			world.fire(0)
			helpers.assert_eq(miss(world), 1)
		end)
	end)

	helpers.it("does not grow over a rearm the scheduler refused", function()
		World.discovery(function(world, discovery)
			local answered = 0
			discovery.discover(function() answered = answered + 1 end)
			world.fire(0)
			world.after_outcomes = { "refuse" }
			world.tasks[1].complete(7, "")
			helpers.assert_eq(answered, 1)
			helpers.assert_eq(world.logged("error", "Discovery rearm poll timer did not commit"), 1)
			discovery.discover()
			world.fire(0)
			helpers.assert_eq(miss(world), 1)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Give-Up Budget =======
-- =================================
-- =================================

helpers.describe("MLX discovery give-up budget", function()
	helpers.it("still polls just below 180 awake seconds", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.now = world.now + 179.9
			world.fire(0)
			helpers.assert_eq(#world.tasks, 1)
			helpers.assert_eq(world.logged("warn", "gave up"), 0)
		end)
	end)

	helpers.it("gives up at 180 seconds, answers its waiter and leaves the default routes", function()
		World.discovery(function(world, discovery)
			local answered = 0
			discovery.discover(function() answered = answered + 1 end)
			give_up(world)
			helpers.assert_eq(#world.tasks, 0)
			helpers.assert_eq(answered, 1)
			helpers.assert_eq(discovery.is_discovered(), false)
			helpers.assert_eq(discovery.is_active(), false)
			helpers.assert_eq(world.logged("warn", "gave up waiting for MLX server after 180.0s"), 1)
			helpers.assert_eq(discovery.get_completions_endpoint(), World.BASE_URL .. "/v1/completions")
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 5/ Cooldown =======
-- ===========================
-- ===========================

helpers.describe("MLX discovery cooldown between cycles", function()
	helpers.it("defers the next cycle by what remains of five seconds, once", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			exhaust_routes(world)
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
				exhaust_routes(world)
				world.now = world.now + waited
				discovery.discover()
				helpers.assert_eq(world.live()[1].delay, expected)
			end)
		end
	end)

	helpers.it("is not deferred twice when its timer fires early", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			exhaust_routes(world)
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
			exhaust_routes(world)
			discovery.discover()
			local first = world.fire(5)
			exhaust_routes(world)
			discovery.discover()
			first.fn()
			helpers.assert_eq(#world.live(5), 1)
			helpers.assert_eq(#world.live(0), 0)
		end)
	end)

	helpers.it("starts nothing while its fired timer keeps cleanup debt", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			exhaust_routes(world)
			discovery.discover()
			world.live(5)[1].fn()
			helpers.assert_eq(#world.live(0), 0)
			helpers.assert_eq(discovery.is_active(), true)
			helpers.assert_eq(world.logged("error", "cooldown fired with exact timer cleanup debt retained"), 1)
		end)
	end)

	helpers.it("starts nothing for a cooldown revoked by a reset that could not cancel it", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			exhaust_routes(world)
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
				exhaust_routes(world)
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
				exhaust_routes(world)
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
			exhaust_routes(world)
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
-- ======= 6/ Native Refusals =======
-- ==================================
-- ==================================

helpers.describe("MLX discovery native refusals", function()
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

	helpers.it("contains a retry dispatch that raises and accepts the next caller", function()
		World.discovery(function(world, discovery)
			discovery.discover(function()
				world.now = nil
				discovery.discover(function() end)
			end)
			exhaust_routes(world)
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
			exhaust_routes(world)
			helpers.assert_eq(admitted, true)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(discovery.is_active(), false)
		end)
	end)
end)

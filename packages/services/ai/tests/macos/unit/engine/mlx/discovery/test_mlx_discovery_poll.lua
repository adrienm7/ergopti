--- tests/unit/ai/engine/mlx/discovery/test_mlx_discovery_poll.lua

--- ==============================================================================
--- MODULE: MLX discovery — reachability poll and backoff
--- DESCRIPTION:
--- Pins the exact curl command of the /v1/models poll, the expected-model
--- notice, the backoff ladder with its persistence, and the awake-time budget.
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

helpers.describe("MLX discovery expected model notice", function()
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

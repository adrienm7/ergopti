--- tests/unit/ai/engine/mlx/discovery/test_discovery_cycle_isolation.lua

--- ==============================================================================
--- MODULE: MLX discovery — a late curl beside a new cycle, and the chat fallback
--- DESCRIPTION:
--- Pins that a curl of a closed cycle never probes on behalf of the cycle its
--- own settlement started, and what the chat fallback sends, keeps and reports
--- when the completions route does not exist.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")
local Json = require("core.fs.adapters.json_codec")

--- Returns the most recent POST probe.
local function last_probe(world) return world.probe.requests[#world.probe.requests] end





-- =================================
-- =================================
-- ======= 1/ Late Curl Exit =======
-- =================================
-- =================================

helpers.describe("MLX discovery late curl exit", function()
	--- Completes the only curl successfully while its settlement starts a cycle.
	local function settle_into_new_cycle(world, discovery)
		local answered = 0
		helpers.assert_eq(discovery.onSettled(function()
			helpers.assert_eq(discovery.discover(function() answered = answered + 1 end), true)
		end), true)
		helpers.assert_eq(#world.live(), 0, "the retained curl holds the new cycle back")
		world.tasks[1].complete(0, "{}")
		helpers.assert_eq(#world.live(0), 1, "the settlement started one new cycle")
		helpers.assert_eq(#world.probe.requests, 0, "the old curl must not probe for the new cycle")
		World.reach_probes(world)
		helpers.assert_eq(#world.probe.requests, 1)
		last_probe(world).answer(200)
		helpers.assert_eq(answered, 1)
	end

	helpers.it("probes nothing after a reset", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.fire(0)
			helpers.assert_eq({ discovery.reset() }, { false, "pending" })
			settle_into_new_cycle(world, discovery)
		end)
	end)

	helpers.it("probes nothing after a start that never committed", function()
		World.discovery(function(world, discovery)
			world.start_outcomes = { "false" }
			world.terminate_outcomes = { "false" }
			discovery.discover()
			world.fire(0)
			helpers.assert_eq(discovery.is_active(), true, "the refused curl is retained")
			settle_into_new_cycle(world, discovery)
		end)
	end)

	helpers.it("earns no cooldown when the poll raised", function()
		World.discovery(function(world, discovery)
			local scheduler = require("core.events.timer_scheduler")
			local awake_time = scheduler.awake_time
			discovery.discover()
			scheduler.awake_time = function()
				scheduler.awake_time = awake_time
				error("CLOCK_FAULT")
			end
			world.fire(0)
			helpers.assert_eq(#world.tasks, 0)
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(#world.live(0), 1)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Chat Fallback =======
-- ================================
-- ================================

helpers.describe("MLX discovery chat fallback", function()
	helpers.it("sends the chat payload and names the chat probe", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.reach_probes(world)
			last_probe(world).answer(404)
			last_probe(world).answer(404)
			for _, path in ipairs({ "/v1/chat/completions", "/chat/completions" }) do
				helpers.assert_eq(last_probe(world).url, World.BASE_URL .. path)
				helpers.assert_eq(Json.decode(last_probe(world).body),
					{ messages = { { role = "user", content = " " } }, max_tokens = 1 })
				last_probe(world).answer(404)
				helpers.assert_eq(world.logged("debug", "(chat): " .. path .. " -> 404, trying next candidate."), 1)
			end
		end)
	end)

	helpers.it("keeps the known chat route when every candidate is 404", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			World.reach_probes(world)
			for _ = 1, 4 do last_probe(world).answer(404) end
			helpers.assert_eq(discovery.get_chat_endpoint(), World.BASE_URL .. "/v1/chat/completions")
			helpers.assert_eq(world.logged("warn", "MLX endpoint discovery: all candidates returned 404 — "
				.. "model may still be loading. Will retry on next warmup."), 1)
		end)
	end)

	for _, status in ipairs({ 200, 404 }) do
		helpers.it("names the continuation that failed after a completions answer of " .. status, function()
			World.discovery(function(world, discovery)
				local labels = {}
				require("core.logger.engine.logger").callback = function(_, label, fn, ...)
					local ok, detail = xpcall(fn, debug.traceback, ...)
					if not ok then labels[#labels + 1] = label end
					return ok, detail
				end
				discovery.discover()
				World.reach_probes(world)
				if status == 404 then last_probe(world).answer(404) end
				world.probe.post_outcomes = { "throw" }
				last_probe(world).answer(status)
				helpers.assert_eq(labels, { "on_resolved" })
			end)
		end)
	end
end)





-- ===============================
-- ===============================
-- ======= 3/ Diagnostics ========
-- ===============================
-- ===============================

helpers.describe("MLX discovery poll diagnostics", function()
	helpers.it("sees the expected name at the very start of the list", function()
		World.discovery(function(world, discovery)
			discovery.set_expected_model_id("Qwen")
			discovery.discover()
			world.fire(0)
			world.tasks[1].complete(0, "qwen")
			helpers.assert_eq(world.logged("warn", "not visible"), 0)
		end)
	end)

	helpers.it("probes the routes whatever a reachable server listed", function()
		World.discovery(function(world, discovery)
			discovery.set_expected_model_id("Qwen")
			discovery.discover()
			world.fire(0)
			world.tasks[1].complete(0, 42)
			helpers.assert_eq(#world.probe.requests, 1)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("says that default routes stay in force after a give-up", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			world.now = world.now + 200
			world.fire(0)
			helpers.assert_eq(world.logged("warn", "after 200.0s. "
				.. "Falling back to default routes; warmup will keep retrying."), 1)
		end)
	end)
end)

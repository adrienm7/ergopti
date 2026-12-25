--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_retry.lua

--- ==============================================================================
--- MODULE: MLX warmup — hard timeout and retry chain
--- DESCRIPTION:
--- Pins the 30-second bound of a warmup request, the two-second retry chain,
--- and every refused timer along both.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")

local with_routes = Steps.with_routes
local posts = Steps.posts
local last_post = Steps.last_post
local keeps_intention = Steps.keeps_intention
local READY_BODY = Steps.READY_BODY





-- ===============================
-- ===============================
-- ======= 1/ Hard Timeout =======
-- ===============================
-- ===============================

helpers.describe("MLX warmup hard timeout, part 1", function()
	helpers.it("abandons the request after 30 seconds and retries it", function()
		with_routes(function(world, api, double)
			local profile = { prompt = "plain" }
			api.warmup("m", profile)
			local entry = world.fire(30)
			helpers.assert_eq(#world.live(), 1)
			helpers.assert_eq(world.logged("warn", "timed out after 30s — unblocking and retrying in 2s (gen 1)"), 1)
			posts(world)[1].answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), false, "the abandoned request answers nobody")
			entry.fn()
			helpers.assert_eq(#world.live(2), 1)
			world.fire(2)
			helpers.assert_eq(#posts(world), 2)
			helpers.assert_eq(last_post(world).body, posts(world)[1].body)
			entry.fn()
			helpers.assert_eq(#world.live(30), 1, "an old timer cannot end the new request")
			helpers.assert_eq(keeps_intention(world, api, double), true)
		end)
	end)

	helpers.it("does nothing while its fired timer holds cleanup debt", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			world.live(30)[1].fn()
			helpers.assert_eq(#world.live(2), 0)
			helpers.assert_eq(world.logged("error", "hard timeout fired with exact timer cleanup debt retained"), 1)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), true)
		end)
	end)

	helpers.it("does nothing for a request already answered or revoked", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			world.cancel_outcomes = { "false" }
			last_post(world).answer(500)
			helpers.assert_eq({ #world.live(30), #world.live(2) }, { 1, 1 })
			world.fire(30)
			helpers.assert_eq(#world.live(2), 1)
			helpers.assert_eq(world.logged("warn", "timed out"), 0)
		end)
		with_routes(function(world, api)
			api.warmup("m", nil)
			world.cancel_outcomes = { "false" }
			api.reset_endpoints()
			api.warmup("m", nil)
			helpers.assert_eq(#posts(world), 2)
		end)
	end)

	helpers.it("cannot end a newer request once its own was revoked", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			world.cancel_outcomes = { "false" }
			helpers.assert_eq(api.reset_endpoints(), false)
			world.fire(30)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(world.logged("warn", "timed out"), 0)
		end)
	end)
end)

helpers.describe("MLX warmup hard timeout, part 2", function()
	for _, outcome in ipairs({ "refuse", "throw", "nil", "debt" }) do
		helpers.it("sends nothing when its timer answers " .. outcome, function()
			with_routes(function(world, api, double)
				world.after_outcomes = { outcome }
				helpers.assert_eq(api.warmup("m", nil), false)
				helpers.assert_eq(#posts(world), 0)
				helpers.assert_eq(#world.live(30), outcome == "debt" and 1 or 0)
				helpers.assert_eq(world.logged("error", "hard-timeout timer did not commit; POST dispatch refused"), 1)
				helpers.assert_eq(world.logged("error", "SCRIPTED_AFTER"), outcome == "throw" and 1 or 0)
				local answered = outcome == "refuse" or outcome == "debt"
				helpers.assert_eq(world.logged("error", "refused: table"), answered and 1 or 0)
				if outcome ~= "debt" then
					helpers.assert_eq(keeps_intention(world, api, double), false)
				end
				helpers.assert_eq(api.warmup("m", nil), true)
				helpers.assert_eq(#world.live(30), 1)
			end)
		end)
	end

	helpers.it("sends nothing while the previous timeout cannot be cancelled", function()
		for _, outcome in ipairs({ "false", "nil", "throw" }) do
			with_routes(function(world, api)
				world.after_outcomes = { "debt" }
				api.warmup("m", nil)
				world.cancel_outcomes = { outcome }
				helpers.assert_eq(api.warmup("m", nil), false)
				helpers.assert_eq(#posts(world), 0)
				helpers.assert_eq(world.logged("error", "Warmup timeout timer cleanup was refused"), 1)
				helpers.assert_eq(world.logged("error", "predecessor hard-timeout cleanup remains pending"), 1)
			end)
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Retry Chain =======
-- ==============================
-- ==============================

--- Brings the warmup to its first scheduled retry.
local function fail_once(world, api)
	api.warmup("m", nil)
	last_post(world).answer(500)
end

helpers.describe("MLX warmup retry chain, part 1", function()
	helpers.it("is an ordinary event that logs no error", function()
		with_routes(function(world, api)
			fail_once(world, api)
			world.fire(2)
			helpers.assert_eq(#posts(world), 2)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("ends when the retried request cannot be dispatched", function()
		with_routes(function(world, api, double)
			fail_once(world, api)
			world.warmup_client.post_outcomes = { "false" }
			world.fire(2)
			helpers.assert_eq({ #posts(world), #world.live() }, { 2, 0 })
			helpers.assert_eq(keeps_intention(world, api, double), false)
		end)
	end)

	helpers.it("keeps one retry when another failure arrives first", function()
		with_routes(function(world, api)
			fail_once(world, api)
			local first = world.live(2)[1]
			api.warmup("m", nil)
			last_post(world).answer(500)
			helpers.assert_eq(#world.live(2), 1)
			first.fn()
			helpers.assert_eq(#posts(world), 2, "a replaced retry is inert")
		end)
	end)

	helpers.it("arms no second retry over one it cannot cancel", function()
		with_routes(function(world, api)
			fail_once(world, api)
			api.warmup("m", nil)
			world.cancel_outcomes = { "ok", "false" }
			last_post(world).answer(500)
			helpers.assert_eq(#world.live(2), 1)
			helpers.assert_eq(world.after_calls, 3)
			helpers.assert_eq(world.logged("error", "Warmup retry timer cleanup was refused"), 1)
			helpers.assert_eq(world.logged("error", "predecessor retry cleanup remains pending"), 1)
		end)
	end)

	helpers.it("does nothing while its fired timer holds cleanup debt", function()
		with_routes(function(world, api)
			fail_once(world, api)
			world.live(2)[1].fn()
			helpers.assert_eq(#posts(world), 1)
			helpers.assert_eq(world.logged("error", "retry fired with exact timer cleanup debt retained"), 1)
		end)
	end)

	for name, revoke in pairs({
		reset = function(api) return api.reset_endpoints() end,
		stop = function(api) return api.stop_warmup() end,
	}) do
		helpers.it("ends with a " .. name .. ", even one that could not cancel it", function()
			with_routes(function(world, api)
				fail_once(world, api)
				helpers.assert_eq(revoke(api), true)
				helpers.assert_eq(#world.live(), 0)
			end)
			with_routes(function(world, api)
				fail_once(world, api)
				world.cancel_outcomes = { "false" }
				helpers.assert_eq(revoke(api), false)
				world.fire(2)
				helpers.assert_eq(#posts(world), 1)
			end)
		end)
	end
end)

helpers.describe("MLX warmup retry chain, part 2", function()
	for _, outcome in ipairs({ "refuse", "throw", "nil", "debt" }) do
		helpers.it("gives its intention up when its timer answers " .. outcome, function()
			for _, trigger in ipairs({ "answer", "timeout" }) do
				with_routes(function(world, api, double)
					api.warmup("m", nil)
					world.after_outcomes = { outcome }
					if trigger == "answer" then last_post(world).answer(500) else world.fire(30) end
					helpers.assert_eq(world.logged("error", "Warmup retry timer did not commit: "), 1)
					helpers.assert_eq(world.logged("error", "SCRIPTED_AFTER"), outcome == "throw" and 1 or 0)
					local answered = outcome == "refuse" or outcome == "debt"
					helpers.assert_eq(world.logged("error", "did not commit: table"), answered and 1 or 0)
					helpers.assert_eq(#world.live(2), outcome == "debt" and 1 or 0)
					world.warmup_client.active = false
					helpers.assert_eq(keeps_intention(world, api, double), outcome == "debt",
						"only a retained native timer still counts as work")
				end)
			end
		end)
	end
end)

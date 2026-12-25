--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_failure.lua

--- ==============================================================================
--- MODULE: MLX warmup — budgets, discovery hand-off and failure
--- DESCRIPTION:
--- Pins how long a model may stay unready, what discovery hands back to the
--- warmup, and how a declared failure ends it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")
local Json = require("core.fs.adapters.json_codec")

local with_routes = Steps.with_routes
local posts = Steps.posts
local last_post = Steps.last_post
local keeps_intention = Steps.keeps_intention
local READY_BODY = Steps.READY_BODY





-- ==========================
-- ==========================
-- ======= 1/ Budgets =======
-- ==========================
-- ==========================

helpers.describe("MLX warmup budgets, part 1", function()
	helpers.it("gives a model up after 120 seconds of failures and tells the user once", function()
		with_routes(function(world, api, double)
			api.warmup("big", nil)
			last_post(world).answer(500)
			local started = world.now
			world.now = started + 117.9
			world.fire(2)
			helpers.assert_eq(#posts(world), 2)
			last_post(world).answer(500)
			world.now = started + 118
			world.fire(2)
			helpers.assert_eq(#posts(world), 2)
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq(world.notices, {
				{ title = "tr:mlx.model_incompatible_title", body = "incompatible <big>", kind = "error" },
			})
			helpers.assert_eq(world.logged("error", "MLX warmup for 'big' gave up after 120s"), 1)
			helpers.assert_eq(api.warmup("big", nil), false)
			helpers.assert_eq(#posts(world), 2)
			helpers.assert_eq(world.logged("debug", "model 'big' already marked as failed to load"), 1)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(keeps_intention(world, api, double), false)
		end)
	end)

	helpers.it("answers false to the caller that exhausts the budget", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(500)
			world.now = world.now + 120
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq(#world.live(), 0)
		end)
	end)

	helpers.it("gives the next model a fresh budget", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(500)
			world.now = world.now + 100
			api.reset_endpoints()
			api.warmup("n", nil)
			last_post(world).answer(500)
			world.now = world.now + 100
			helpers.assert_eq(api.warmup("n", nil), true)
			helpers.assert_eq(api.is_load_failed(), false)
			api.mark_load_failed("n", true)
			api.reset_endpoints()
			helpers.assert_eq(api.is_load_failed(), false)
			api.mark_load_failed("o", true)
			helpers.assert_eq(#world.notices, 2, "a new launch may fail audibly again")
		end)
	end)
end)

helpers.describe("MLX warmup budgets, part 2", function()
	helpers.it("waits 300 seconds for discovery, apart from the warmup budget", function()
		with_routes(function(world, api, double)
			double.discovered = false
			helpers.assert_eq(api.warmup("m", nil), true)
			world.now = world.now + 299.9
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(double.calls.discover, 2)
			double.discovered = true
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(#posts(world), 1, "discovery time is not warmup time")
		end)
		with_routes(function(world, api, double)
			double.discovered = false
			api.warmup("m", nil)
			world.now = world.now + 300
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(double.calls.discover, 1)
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.logged("error", "MLX discovery for 'm' gave up after 300s"), 1)
			api.reset_endpoints()
			helpers.assert_eq(api.warmup("m", nil), true)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Discovery Hand-Off =======
-- =====================================
-- =====================================

helpers.describe("MLX warmup discovery hand-off", function()
	helpers.it("discovers first, for the expected model, then sends the request", function()
		with_routes(function(world, api, double)
			double.discovered = false
			local profile = { prompt = "plain" }
			helpers.assert_eq(api.warmup("m", profile), true)
			helpers.assert_eq(double.expected, "m")
			helpers.assert_eq(#posts(world), 0)
			helpers.assert_eq(world.logged("debug",
				"model='m' _is_ready=false _warmup_in_flight=false _endpoints_discovered=false"), 1)
			helpers.assert_eq(world.logged("debug", "triggering discovery"), 1)
			double.discovered = true
			double.on_done()
			helpers.assert_eq(#posts(world), 1)
			local payload = Json.decode(last_post(world).body)
			helpers.assert_eq({ payload.model, payload.prompt }, { "m", "plain" })
			helpers.assert_eq(double.calls.discover, 1)
		end)
	end)

	helpers.it("still owns its intention while discovery runs", function()
		with_routes(function(world, api, double)
			double.discovered = false
			api.warmup("m", nil)
			helpers.assert_eq(keeps_intention(world, api, double), true)
		end)
	end)

	for name, discover in pairs({
		["false"] = function() return false end,
		["nil"] = function() return nil end,
		["throw"] = function() error("DISCOVER") end,
	}) do
		helpers.it("is refused when discovery answers " .. name, function()
			with_routes(function(world, api, double)
				double.discovered = false
				local real = double.discover
				double.discover = discover
				helpers.assert_eq(api.warmup("m", nil), false)
				helpers.assert_eq(world.logged("error", "Warmup discovery dispatch did not commit"), 1)
				double.discover = real
				helpers.assert_eq(keeps_intention(world, api, double), false)
			end)
		end)
	end
end)





-- ===================================
-- ===================================
-- ======= 3/ Declared Failure =======
-- ===================================
-- ===================================

helpers.describe("MLX declared load failure", function()
	helpers.it("ends the running warmup and notifies at most once", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			api.mark_load_failed("m", false)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq({ api.is_load_failed(), api.is_ready(), #world.notices }, { true, false, 0 })
			api.mark_load_failed("m", true)
			api.mark_load_failed("m", true)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.logged("error", "MLX model 'm' marked as failed to load"), 1)
			world.warmup_client.active = false
			helpers.assert_eq(keeps_intention(world, api, double), false)
		end)
	end)

	helpers.it("revokes a ready backend", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.is_load_failed(), false)
			api.mark_load_failed("m", true)
			helpers.assert_eq({ api.is_ready(), api.is_load_failed() }, { false, true })
			helpers.assert_eq({ #world.notices, world.notices[2].kind }, { 2, "error" })
		end)
	end)

	helpers.it("ends the retry chain", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(500)
			api.mark_load_failed("m", false)
			helpers.assert_eq(#world.live(), 0)
		end)
	end)

	helpers.it("survives a notification that raises", function()
		with_routes(function(world, api)
			world.notify_throws = true
			api.mark_load_failed(nil, true)
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq(world.notices[1].body, "incompatible <nil>")
		end)
	end)
end)

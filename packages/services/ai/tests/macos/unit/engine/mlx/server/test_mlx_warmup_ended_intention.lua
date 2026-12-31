--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_ended_intention.lua

--- ==============================================================================
--- MODULE: MLX warmup — nothing to restart after an attempt that ended
--- DESCRIPTION:
--- A warmup held back by an older timer that resists its cancellation owns
--- nothing: a later pause and resume must not send a request nobody asked for.
--- A warmup that a ready or failed model already answered is not replayed either.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")

local with_routes = Steps.with_routes
local last_post = Steps.last_post
local READY_BODY = Steps.READY_BODY





-- ==================================
-- ==================================
-- ======= 1/ Refused Attempt =======
-- ==================================
-- ==================================

-- Each case ends the attempt without any continuation left.
local endings = {
	["the older hard timeout resisted its cancellation"] = function(world, api)
		api.warmup("m", nil)
		world.cancel_outcomes = { "false", "false" }
		last_post(world).answer(500, "")
		world.fire(2)
		helpers.assert_eq(Steps.sent(world), 1, "no request may run beside the older timeout")
		world.fire(30)
	end,
	["the older retry resisted its cancellation"] = function(world, api)
		api.warmup("m", nil)
		last_post(world).answer(500, "")
		api.warmup("m", nil)
		world.cancel_outcomes = { "false" }
		world.fire(30)
		last_post(world).answer(500, "")
		world.fire(2)
		helpers.assert_eq(Steps.sent(world), 2, "the superseded retry sends nothing")
	end,
}

helpers.describe("MLX warmup intention after a refused attempt", function()
	for name, finish in pairs(endings) do
		helpers.it("restarts nothing when " .. name, function()
			with_routes(function(world, api, double)
				finish(world, api)
				helpers.assert_eq(#world.live(), 0, "the attempt left no timer")
				helpers.assert_eq(Steps.keeps_intention(world, api, double), false)
			end)
		end)
	end
end)





-- ===================================
-- ===================================
-- ======= 2/ Answered Attempt =======
-- ===================================
-- ===================================

helpers.describe("MLX warmup intention after a settled verdict", function()
	helpers.it("resumes cleanly when a ready model fails during the pause", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.warmup("m", nil), true, "a ready model needs no second request")
			helpers.assert_eq(api.pause_warmup(), true)
			api.mark_load_failed("m", false)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(Steps.sent(world), 1)
		end)
	end)

	helpers.it("resumes cleanly when the model fails after its first ready answer", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.pause_warmup(), true)
			api.mark_load_failed("m", false)
			helpers.assert_eq(api.resume_warmup(), true, "a finished warmup is not replayed")
			helpers.assert_eq(Steps.sent(world), 1)
		end)
	end)

	helpers.it("resumes cleanly after a warmup asked of a failed model", function()
		with_routes(function(world, api)
			api.mark_load_failed("m", false)
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(api.pause_warmup(), true)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(Steps.sent(world), 0)
		end)
	end)

	helpers.it("spends the paused intention on a model that is already ready", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			last_post(world).answer(200, READY_BODY)
			-- The background route probe is still running when the pause arrives.
			double.is_active = function() return true end
			helpers.assert_eq(api.pause_warmup(), true)
			helpers.assert_eq(api.warmup("m", nil), true)
			api.mark_load_failed("m", false)
			helpers.assert_eq(api.resume_warmup(), true, "an answered intention is not replayed")
		end)
	end)

	helpers.it("spends the paused intention on a model that failed during the pause", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			helpers.assert_eq(api.pause_warmup(), true)
			api.mark_load_failed("m", false)
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(api.resume_warmup(), true, "a refused intention is not replayed")
			helpers.assert_eq(Steps.sent(world), 1)
		end)
	end)

	helpers.it("tells its caller that a committed resume left nothing to clean up", function()
		with_routes(function(_, api)
			api.warmup("m", nil)
			api.pause_warmup()
			helpers.assert_eq({ api.resume_warmup() }, { true, true })
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Reopening Lost =========
-- ===================================
-- ===================================

helpers.describe("MLX warmup resume without a reopening", function()
	helpers.it("names a refusal when discovery loses its reopening during the resume", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			api.pause_warmup()
			double.resume = function()
				double.resume = nil
				return true
			end
			helpers.assert_eq(api.resume_warmup(), false)
			helpers.assert_eq(world.logged("error", "activation debt remains (local=true, discovery=false)."), 1)
		end)
	end)
end)

return true

--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_settlement_while_arming.lua

--- ==============================================================================
--- MODULE: MLX warmup — an older timer that settles while a new one is armed
--- DESCRIPTION:
--- The scheduler retries its refused cleanups before it arms a timer, so an
--- observer of an older timer can call the controller in the middle of a warmup.
--- Pins which intention a later pause and resume then restore.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")

local with_routes = Steps.with_routes
local last_post = Steps.last_post
local sent = Steps.sent

--- Leaves an older timer that settles, as in the real adapter, when the next
--- timer is armed, and gives its settlement to the observer.
local function settle_while_arming(world, observer)
	local scheduler = package.loaded["core.events.timer_scheduler"]
	local older = scheduler.after(9, function() end)
	scheduler.onSettled(older, observer)
	local after = scheduler.after
	scheduler.after = function(...)
		scheduler.after = after
		world.settle_timer(older)
		return after(...)
	end
end





-- ================================
-- ================================
-- ======= 1/ Retry Arming ========
-- ================================
-- ================================

helpers.describe("MLX warmup settlement while its retry is armed", function()
	helpers.it("wants nothing more once a reset discarded the retry", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			settle_while_arming(world, function() api.reset_endpoints() end)
			last_post(world).answer(500, "")
			helpers.assert_eq(#world.live(), 0, "the retry of the older server is not armed")
			helpers.assert_eq(sent(world), 1)
			helpers.assert_eq(Steps.keeps_intention(world, api, double), false, "the reset ended the wish")
		end)
	end)

	helpers.it("restores nothing once a warmup was refused for a model given up meanwhile", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			settle_while_arming(world, function()
				world.now = world.now + 130
				api.warmup("m", nil)
			end)
			last_post(world).answer(500, "")
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq(#world.live(), 0, "a model given up is not retried")
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(api.pause_warmup(), true)
			helpers.assert_eq(api.resume_warmup(), true, "a refused warmup is not replayed")
		end)
	end)

	helpers.it("restores nothing once the retry found a model made ready meanwhile", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			settle_while_arming(world, function()
				world.warmup_client.post_outcomes = { "sync" }
				api.warmup("m", nil)
			end)
			last_post(world).answer(500, "")
			helpers.assert_eq(api.is_ready(), true)
			world.fire(2)
			helpers.assert_eq(api.pause_warmup(), true)
			api.mark_load_failed("m", false)
			helpers.assert_eq(api.resume_warmup(), true, "an answered warmup is not replayed")
			helpers.assert_eq(sent(world), 2)
		end)
	end)

	helpers.it("restores the warmup asked twice when the pause lands meanwhile", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			helpers.assert_eq(api.warmup("m", nil), true)
			settle_while_arming(world, function() api.pause_warmup() end)
			last_post(world).answer(500, "")
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(sent(world), 2)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Timeout Arming ========
-- ==================================
-- ==================================

helpers.describe("MLX warmup settlement while its timeout is armed", function()
	helpers.it("restores a request asked again after a nested one was refused", function()
		with_routes(function(world, api)
			settle_while_arming(world, function()
				world.warmup_client.post_outcomes = { "false" }
				helpers.assert_eq(api.warmup("m", nil), false)
			end)
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(api.warmup("m", nil), true)
			settle_while_arming(world, function() api.pause_warmup() end)
			last_post(world).answer(500, "")
			local before = sent(world)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(sent(world), before + 1)
		end)
	end)

	helpers.it("keeps the pause taken while a failing model was being resumed", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			helpers.assert_eq(api.pause_warmup(), true)
			settle_while_arming(world, function()
				api.mark_load_failed("m", false)
				api.warmup("m", nil)
				world.paused = true
				api.pause_warmup()
			end)
			world.warmup_client.post_outcomes = { "false" }
			helpers.assert_eq(api.resume_warmup(), false)
			helpers.assert_eq(api.resume_warmup(), true, "the newer pause can be resumed")
			helpers.assert_eq(#world.live(0), 1)
		end)
	end)
end)

return true

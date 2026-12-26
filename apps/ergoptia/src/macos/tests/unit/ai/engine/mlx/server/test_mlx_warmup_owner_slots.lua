--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_owner_slots.lua

--- ==============================================================================
--- MODULE: MLX warmup — timer ownership and superseded recoveries
--- DESCRIPTION:
--- Settling one warmup timer releases only the slot that held it, so every timer
--- still live stays cancellable. An explicit resume replaces the pending
--- recovery, and a cleanly refused resume leaves the retry to its caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")

local with_routes = Steps.with_routes
local sent = Steps.sent

--- Pauses a running warmup behind a paused script.
local function pause_running(world, api)
	api.warmup("m", nil)
	world.paused = true
	assert(api.pause_warmup() == true)
end

--- Stages the resume of a running warmup and publishes the global resume.
local function stage(world, api)
	pause_running(world, api)
	assert(api.resume_warmup() == true)
	world.paused = false
end

--- Leaves the activation with an HTTP request it can neither send nor cancel.
local function strand_request(world, api)
	stage(world, api)
	world.warmup_client.post_outcomes = { "false" }
	world.warmup_client.cancel_outcomes = { "ok", "false", "false", "false", "false" }
	world.fire(0)
end





-- =================================
-- =================================
-- ======= 1/ Slot Ownership =======
-- =================================
-- =================================

helpers.describe("MLX warmup timer slots", function()
	helpers.it("keeps owning the retry staged while its predecessor is being cancelled", function()
		with_routes(function(world, api)
			strand_request(world, api)
			world.after_outcomes = { "debt" }
			world.cancel_outcomes = "false"
			world.warmup_client.cancel_outcomes = nil
			world.warmup_client.settle()
			helpers.assert_eq(#world.live(2), 1, "the refused retry stage is retained")
			world.cancel_outcomes = nil
			-- Cancelling that stage settles it, which stages a successor before the
			-- cancellation returns; the successor must remain cancellable.
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(sent(world), 3)
			helpers.assert_eq(#world.live(2), 0, "no orphaned retry stage survives the resume")
		end)
	end)

	helpers.it("keeps the refused retry timer when the staged resume settles after it", function()
		with_routes(function(world, api)
			stage(world, api)
			world.cancel_outcomes = { "false" }
			helpers.assert_eq(api.reset_endpoints(), false, "the staged resume refuses its cancel")
			helpers.assert_eq(api.warmup("m", nil), true)
			Steps.last_post(world).answer(500, "")
			helpers.assert_eq(#world.live(2), 1, "the failed warmup armed its retry")
			world.cancel_outcomes = { "false", "ok" }
			helpers.assert_eq(api.stop_warmup(), false)
			helpers.assert_eq({ #world.live(2), #world.live(0) }, { 1, 0 })
			helpers.assert_eq(api.stop_warmup(), true)
			helpers.assert_eq(#world.live(), 0, "a settled stop owns no live timer")
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Superseded And Refused ========
-- ==========================================
-- ==========================================

helpers.describe("MLX warmup recovery after an explicit resume", function()
	helpers.it("forgets the pending recovery even when that resume fails", function()
		with_routes(function(world, api, double)
			world.warmup_client.onSettled = nil
			double.debt = true
			strand_request(world, api)
			world.warmup_client.cancel_outcomes = nil
			double.resume = function() return false end
			helpers.assert_eq(api.resume_warmup(), false)
			double.observer()
			helpers.assert_eq({ sent(world), #world.live() }, { 2, 0 },
				"a late settlement must not revive the superseded recovery")
		end)
	end)

	helpers.it("arms no retry of its own when its POST is cleanly refused", function()
		with_routes(function(world, api)
			pause_running(world, api)
			world.paused = false
			world.warmup_client.post_outcomes = { "false" }
			helpers.assert_eq(api.resume_warmup(), false)
			helpers.assert_eq({ sent(world), #world.live() }, { 2, 0 })
			helpers.assert_eq(api.resume_warmup(), true, "the intention is retained for the caller")
			helpers.assert_eq(sent(world), 3)
		end)
	end)
end)

return true

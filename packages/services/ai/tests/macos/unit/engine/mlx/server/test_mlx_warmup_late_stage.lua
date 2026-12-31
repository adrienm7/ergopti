--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_late_stage.lua

--- ==============================================================================
--- MODULE: MLX warmup — a resume that was canceled or that raised
--- DESCRIPTION:
--- A staged resume that lost its timer sends nothing when its callback is still
--- delivered. A pause intention that a raising resume left behind is offered
--- once to the next warmup, which spends it: the one after names its own model.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")
local Json = require("core.fs.adapters.json_codec")

local with_routes = Steps.with_routes
local sent = Steps.sent





-- =================================
-- =================================
-- ======= 1/ Canceled Stage =======
-- =================================
-- =================================

--- Stages a resume while an older activation still waits for discovery alone.
--- @return table stage The live timer of the new stage.
local function stage_beside_recovery(world, api, double)
	Steps.pause_active(world, api)
	assert(api.resume_warmup() == true)
	world.warmup_client.onSettled = nil
	double.debt = true
	world.warmup_client.post_outcomes = { "false" }
	world.warmup_client.cancel_outcomes = { "ok", "false" }
	Steps.commit_resume(world)
	assert(type(double.observer) == "function", "the older activation waits for discovery")
	world.paused = true
	helpers.assert_eq(api.resume_warmup(), true)
	helpers.assert_eq(#world.live(0), 1)
	return world.live(0)[1]
end

helpers.describe("MLX warmup canceled resume stage", function()
	helpers.it("is not canceled by the activation it replaced", function()
		with_routes(function(world, api, double)
			stage_beside_recovery(world, api, double)
			double.observer()
			helpers.assert_eq(#world.live(0), 1, "the late settlement leaves the newer stage")
			double.debt = false
			local before = sent(world)
			Steps.commit_resume(world)
			helpers.assert_eq(sent(world), before + 1)
		end)
	end)

	for name, release in pairs({
		["was canceled"] = function() end,
		["had already stopped"] = function(world, stage) world.settle_timer(stage.handle) end,
	}) do
		helpers.it("sends nothing when a stage whose timer " .. name .. " is delivered late", function()
			with_routes(function(world, api, double)
				local stage = stage_beside_recovery(world, api, double)
				release(world, stage)
				api.pause_warmup()
				helpers.assert_eq(#world.live(), 0, "a new pause released the stage")
				world.paused = false
				local before = sent(world)
				stage.fn()
				helpers.assert_eq(sent(world), before)
			end)
		end)
	end
end)





-- ================================
-- ================================
-- ======= 2/ Raised Resume =======
-- ================================
-- ================================

--- Leaves the intention of a paused warmup behind a resume that raised.
local function raise_in_resume(api, double)
	api.warmup("old", nil)
	assert(api.pause_warmup() == true)
	local read = double.read_active_model_arg
	double.read_active_model_arg = function() error("UNREADABLE") end
	helpers.assert_eq(pcall(api.resume_warmup), false)
	double.read_active_model_arg = read
end

helpers.describe("MLX warmup after a resume that raised", function()
	helpers.it("spends the retained intention with the request it sends", function()
		with_routes(function(world, api, double)
			raise_in_resume(api, double)
			helpers.assert_eq(api.warmup("new", nil), true)
			helpers.assert_eq(Json.decode(Steps.last_post(world).body).model, "old")
			Steps.last_post(world).answer(500, "")
			helpers.assert_eq(api.warmup("new", nil), true)
			helpers.assert_eq(Json.decode(Steps.last_post(world).body).model, "new")
		end)
	end)

	helpers.it("spends the retained intention with the discovery it starts", function()
		with_routes(function(_, api, double)
			raise_in_resume(api, double)
			double.discovered = false
			helpers.assert_eq(api.warmup("new", nil), true)
			helpers.assert_eq(double.expected, "old")
			helpers.assert_eq(api.warmup("new", nil), true)
			helpers.assert_eq(double.expected, "new")
		end)
	end)
end)

return true

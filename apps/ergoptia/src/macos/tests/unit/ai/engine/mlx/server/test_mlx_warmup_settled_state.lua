--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_settled_state.lua

--- ==============================================================================
--- MODULE: MLX warmup — what a settled or superseded attempt leaves behind
--- DESCRIPTION:
--- Pins the intention a later pause would restore after a warmup ended, the
--- answers and timers that arrive twice or too late, and the availability
--- callbacks that raise.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")

local with_routes = Steps.with_routes
local last_post = Steps.last_post
local READY_BODY = Steps.READY_BODY

--- Pauses then resumes, and counts the discovery admissions the resume asked
--- for: one for the resume itself, one more when it replays a warmup.
local function admissions_of_resume(api, double)
	assert(api.pause_warmup() == true, "the pause must settle")
	local before = double.calls.resume or 0
	assert(api.resume_warmup() == true, "the resume must commit")
	return (double.calls.resume or 0) - before
end

helpers.describe("MLX warmup intention after its end", function()
	helpers.it("replays a warmup still in flight", function()
		with_routes(function(_, api, double)
			api.warmup("m", nil)
			helpers.assert_eq(admissions_of_resume(api, double), 2)
		end)
	end)

	helpers.it("replays nothing once the backend answered ready", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(admissions_of_resume(api, double), 1)
		end)
	end)

	helpers.it("replays nothing once discovery refused its dispatch", function()
		with_routes(function(_, api, double)
			double.discovered = false
			double.discover = function() return false end
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(admissions_of_resume(api, double), 1)
		end)
	end)

	helpers.it("resumes a running script without stopping discovery again", function()
		with_routes(function(_, api, double)
			api.warmup("m", nil)
			api.pause_warmup()
			local stops = double.calls.stop
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(double.calls.stop, stops)
		end)
	end)
end)

helpers.describe("MLX warmup answers and timers out of turn", function()
	helpers.it("announces readiness once when one request answers twice", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			local post = last_post(world)
			post.answer(200, READY_BODY)
			post.answer(200, READY_BODY)
			helpers.assert_eq({ api.is_ready(), #world.notices }, { true, 1 })
		end)
	end)

	helpers.it("withdraws readiness when the same request then fails", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			local post = last_post(world)
			post.answer(200, READY_BODY)
			post.answer(500, "")
			helpers.assert_eq(api.is_ready(), false)
		end)
	end)

	helpers.it("finds the choices marker even as the whole body", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(200, "choices")
			helpers.assert_eq(api.is_ready(), true)
		end)
	end)

	helpers.it("ignores the late timer of an answered request", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			local first = world.live(30)[1]
			last_post(world).answer(500, "")
			world.fire(2)
			first.fn()
			helpers.assert_eq(#world.live(30), 1, "the newer request keeps its bound")
			helpers.assert_eq(world.logged("warn", "timed out"), 0)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), true)
		end)
	end)

	helpers.it("keeps the guard of a newer launch when an older one fires late", function()
		with_routes(function(world, api)
			api.reset_endpoints({ awaiting_pgid = true })
			local first = world.live(15)[1]
			api.reset_endpoints({ awaiting_pgid = true })
			first.fn()
			api.reset_endpoints()
			helpers.assert_eq(#world.live(15), 0, "the newer guard is still owned and cancelled")
		end)
	end)
end)

helpers.describe("MLX availability callbacks", function()
	helpers.it("names the callback that raised", function()
		for _, case in ipairs({ { status = 200, name = "on_available" }, { status = 500, name = "on_missing" } }) do
			with_routes(function(world, api)
				local named = {}
				package.loaded["core.logger.engine.logger"].callback = function(channel, name)
					named[#named + 1] = channel .. " " .. name
				end
				api.check_availability("m", function() end, function() end)
				world.check_client.requests[1].answer(case.status)
				helpers.assert_eq(#named, 1)
				helpers.assert_contains(named[1], " " .. case.name)
			end)
		end
	end)
end)

return true

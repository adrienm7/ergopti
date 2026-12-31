--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_superseded_arming.lua

--- ==============================================================================
--- MODULE: MLX warmup — superseded while it arms a timer
--- DESCRIPTION:
--- Arming a timer first retries the cleanups the system refused, which can run
--- the observer of an older timer: a pause or a reset then lands inside the
--- arming. The warmup it supersedes sends nothing, leaves no timer and never
--- holds back the next one. A pause also keeps what it has to restore, whatever
--- is asked while it lasts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")

local with_routes = Steps.with_routes
local last_post = Steps.last_post
local sent = Steps.sent
local READY_BODY = Steps.READY_BODY
local RETRY_SEC = 2

--- Runs `act` once, inside the next timer acquisition.
local function inside_next_arming(act)
	local scheduler = package.loaded["core.events.timer_scheduler"]
	local after = scheduler.after
	scheduler.after = function(...)
		scheduler.after = after
		act()
		return after(...)
	end
end

--- Pauses the running script and its warmup.
local function pause(world, api)
	world.paused = true
	api.pause_warmup()
end

--- Resumes them, then runs what the resume staged.
local function resume(world, api)
	helpers.assert_eq(api.resume_warmup(), true)
	Steps.commit_resume(world)
end





-- ================================
-- ================================
-- ======= 1/ Inside Arming =======
-- ================================
-- ================================

helpers.describe("MLX warmup superseded while it arms its hard timeout", function()
	helpers.it("sends nothing after a pause, and once after the resume", function()
		with_routes(function(world, api)
			inside_next_arming(function() pause(world, api) end)
			api.warmup("m", nil)
			helpers.assert_eq({ sent(world), #world.live() }, { 0, 0 })
			helpers.assert_eq(world.logged("error", "timer of a superseded warmup"), 0, "the timer left")
			resume(world, api)
			helpers.assert_eq(sent(world), 1)
			last_post(world).answer(200, READY_BODY)
			helpers.assert_eq(api.is_ready(), true)
		end)
	end)

	helpers.it("leaves the warmup a reset started to its own timer", function()
		with_routes(function(world, api)
			inside_next_arming(function()
				api.reset_endpoints()
				api.warmup("m", nil)
			end)
			api.warmup("m", nil)
			helpers.assert_eq({ sent(world), #world.live() }, { 1, 1 }, "one request, one hard timeout")
			last_post(world).answer(500, "")
			helpers.assert_eq(#world.live(RETRY_SEC), 1, "the answer of the newer request is read")
			helpers.assert_eq(#world.live(), 1, "and releases its own hard timeout")
		end)
	end)

	helpers.it("does not hold back the next warmup after a reset", function()
		with_routes(function(world, api)
			inside_next_arming(function() api.reset_endpoints() end)
			api.warmup("m", nil)
			helpers.assert_eq({ sent(world), #world.live() }, { 0, 0 })
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(sent(world), 1)
		end)
	end)
end)

helpers.describe("MLX warmup superseded while it arms its retry", function()
	helpers.it("retries nothing during a pause, and once after the resume", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			inside_next_arming(function() pause(world, api) end)
			last_post(world).answer(500, "")
			helpers.assert_eq(#world.live(), 0)
			resume(world, api)
			helpers.assert_eq(sent(world), 2)
		end)
	end)

	helpers.it("asks for nothing more after a reset", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			inside_next_arming(function() api.reset_endpoints() end)
			last_post(world).answer(500, "")
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(Steps.keeps_intention(world, api, double), false)
		end)
	end)

	helpers.it("keeps the retry of the warmup a reset started", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			local first = last_post(world)
			inside_next_arming(function()
				api.reset_endpoints()
				api.warmup("m", nil)
				last_post(world).answer(500, "")
			end)
			first.answer(500, "")
			helpers.assert_eq(#world.live(RETRY_SEC), 1)
			world.fire(RETRY_SEC)
			helpers.assert_eq(sent(world), 3, "the newer warmup still retries")
			helpers.assert_eq(Steps.keeps_intention(world, api, double), true)
		end)
	end)

	helpers.it("says so when the system keeps the timer of the superseded warmup", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			inside_next_arming(function()
				pause(world, api)
				world.cancel_outcomes = { "false" }
			end)
			last_post(world).answer(500, "")
			helpers.assert_eq(world.logged("error", "timer of a superseded warmup"), 1)
			world.fire(RETRY_SEC)
			helpers.assert_eq(sent(world), 1, "it fires for nothing")
		end)
	end)
end)

helpers.describe("MLX warmup superseded while it stages its resume", function()
	helpers.it("is staged again by the next resume", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			pause(world, api)
			inside_next_arming(function() api.pause_warmup() end)
			helpers.assert_eq(api.resume_warmup(), false, "a pause took this resume back")
			helpers.assert_eq(#world.live(), 0)
			resume(world, api)
			helpers.assert_eq(sent(world), 2)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ During Pause =======
-- ===============================
-- ===============================

helpers.describe("MLX warmup asked during a pause", function()
	helpers.it("leaves the pause of a ready model able to resume", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(200, READY_BODY)
			pause(world, api)
			helpers.assert_eq(api.warmup("m", nil), true, "a ready model needs nothing")
			resume(world, api)
			helpers.assert_eq(api.reset_endpoints(), true)
			helpers.assert_eq(api.warmup("m", nil), true, "warmups run again")
			helpers.assert_eq(sent(world), 2)
		end)
	end)

	helpers.it("leaves the pause of a failed model able to resume", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			pause(world, api)
			api.mark_load_failed("m", false)
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(api.resume_warmup(), true)
		end)
	end)

	helpers.it("answers for a ready model that was switched off, without a pause to restore", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			last_post(world).answer(200, READY_BODY)
			api.stop_warmup()
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(sent(world), 1)
		end)
	end)
end)

helpers.describe("MLX warmup paused again while its resume sends it", function()
	helpers.it("is sent once more by the next resume", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			pause(world, api)
			local client = world.warmup_client
			local post = client.post
			client.post = function(...)
				client.post = post
				local accepted = post(...)
				pause(world, api)
				return accepted
			end
			resume(world, api)
			helpers.assert_eq({ sent(world), #world.live() }, { 2, 0 }, "the second pause holds")
			resume(world, api)
			helpers.assert_eq(sent(world), 3)
		end)
	end)

	helpers.it("waits for the next resume when the pause lands before it is sent", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			pause(world, api)
			local reopen = double.resume
			double.resume = function()
				double.resume = reopen
				pause(world, api)
				return reopen()
			end
			resume(world, api)
			helpers.assert_eq({ sent(world), #world.live() }, { 1, 0 }, "nothing is sent during the pause")
			resume(world, api)
			helpers.assert_eq(sent(world), 2)
		end)
	end)

	helpers.it("is discovered once more when the pause lands in the discovery", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			pause(world, api)
			double.discovered = false
			local discover = double.discover
			double.discover = function(...)
				double.discover = discover
				local accepted = discover(...)
				pause(world, api)
				return accepted
			end
			resume(world, api)
			local asked = double.calls.discover
			resume(world, api)
			helpers.assert_eq(double.calls.discover, asked + 1)
		end)
	end)
end)

--- tests/unit/ai/engine/mlx/test_mlx_inference_deadline.lua

--- ==============================================================================
--- MODULE: MLX request engine — deadline of a plain POST
--- DESCRIPTION:
--- Pins that one POST ends exactly once, by its answer or by its deadline, that
--- a superseded one stays silent, and that a deadline whose native timer is not
--- proven stopped keeps the next request from leaving.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

local HELLO = World.body({ text = "hello" })





-- =============================
-- =============================
-- ======= 1/ Expiry ===========
-- =============================
-- =============================

helpers.describe("MLX POST deadline", function()
	helpers.it("fails the request once and ignores its late answer", function()
		World.inference(function(world)
			local request = world.post()
			helpers.assert_eq({ #world.timers, world.timers[1].delay }, { 1, World.NON_STREAM_DEADLINE })
			world.fire(world.timers[1])
			helpers.assert_eq(world.failures, 1)
			helpers.assert_true(world.logged_exactly("warn", "[short-name] #1 TIMEOUT after 8s"))
			request.answer(200, HELLO)
			helpers.assert_eq({ world.failures, #world.successes }, { 1, 0 })
		end)
	end)

	helpers.it("is cancelled by the answer and silent afterwards", function()
		World.inference(function(world)
			world.post().answer(200, HELLO)
			helpers.assert_eq(#world.cancels, 1)
			helpers.assert_true(rawequal(world.cancels[1], world.timers[1].handle))
			world.fire(world.timers[1])
			helpers.assert_eq({ world.failures, #world.successes, world.logged("warn", "TIMEOUT") }, { 0, 1, 0 })
		end)
	end)

	helpers.it("stays silent for a superseded request", function()
		World.inference(function(world)
			local first = world.post()
			world.post()
			world.fire(world.timers[1])
			helpers.assert_eq({ world.failures, world.logged("warn", "TIMEOUT") }, { 0, 0 })
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #1 timeout ignored — superseded by #2."))
			first.answer(200, HELLO)
			helpers.assert_eq(#world.successes, 0)
			world.fire(world.timers[2])
			helpers.assert_eq(world.failures, 1)
		end)
	end)

	helpers.it("stays silent once a stream superseded the request", function()
		World.inference(function(world)
			world.post()
			world.stream()
			world.fire(world.timers[1])
			helpers.assert_eq(world.failures, 0)
			helpers.assert_eq(world.logged("debug", "superseded by #2."), 1)
		end)
	end)

	helpers.it("tolerates a caller without a failure callback", function()
		World.inference(function(world)
			world.post({ on_fail = false })
			world.fire(world.timers[1])
			world.after_outcomes = { "refuse" }
			world.post({ on_fail = false })
			helpers.assert_eq({ #world.posts, world.logged("error", "raised") }, { 1, 0 })
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Refused Deadline ========
-- ====================================
-- ====================================

helpers.describe("MLX POST without a committed deadline", function()
	for _, outcome in ipairs({ "refuse", "throw" }) do
		helpers.it("does not leave when the scheduler answers " .. outcome, function()
			World.inference(function(world)
				world.after_outcomes = { outcome }
				world.post()
				helpers.assert_eq({ world.failures, #world.posts }, { 1, 0 })
				helpers.assert_eq(world.logged("error",
					"MLX request timeout did not commit — HTTP dispatch refused: "), 1)
				local detail = outcome == "throw" and "SCRIPTED_AFTER" or tostring(world.timers[1].handle)
				helpers.assert_eq(world.logged("error", detail), 1)
				world.post()
				helpers.assert_eq({ world.failures, #world.posts, #world.cancels }, { 1, 1, 0 },
					"a settled refusal leaves no debt")
			end)
		end)
	end
end)





-- ==============================
-- ==============================
-- ======= 3/ Timer Debt ========
-- ==============================
-- ==============================

helpers.describe("MLX POST after a deadline that is not proven stopped", function()
	-- Each way one native timer outlives its request
	local ORIGINS = {
		["refused at scheduling"] = function(world)
			world.after_outcomes = { "debt" }
			world.post()
			return world.timers[1]
		end,
		["still live when it fired"] = function(world)
			world.post()
			world.fire(world.timers[1], true)
			return world.timers[1]
		end,
		["cancellation answered false"] = function(world)
			world.cancel_outcomes = { "false" }
			world.post().answer(200, HELLO)
			return world.timers[1]
		end,
		["cancellation answered nothing"] = function(world)
			world.cancel_outcomes = { "nil" }
			world.post().answer(200, HELLO)
			return world.timers[1]
		end,
		["cancellation raised"] = function(world)
			world.cancel_outcomes = { "throw" }
			world.post().answer(200, HELLO)
			return world.timers[1]
		end,
	}

	for name, origin in pairs(ORIGINS) do
		helpers.it("waits for the exact timer: " .. name, function()
			World.inference(function(world)
				local debt = origin(world)
				local sent, failed, cancelled = #world.posts, world.failures, #world.cancels
				world.cancel_outcomes = { "false" }
				world.post()
				helpers.assert_eq({ #world.posts, world.failures, #world.timers }, { sent, failed + 1, 1 })
				helpers.assert_true(rawequal(world.cancels[cancelled + 1], debt.handle))
				helpers.assert_true(world.logged_exactly("error",
					"MLX request refused — predecessor timeout cleanup is still pending."))
				helpers.assert_true(world.logged_exactly("error",
					"Non-stream timeout cleanup was refused; retained exact handle: false."))
				world.post()
				helpers.assert_eq({ #world.posts, world.failures, #world.cancels }, { sent + 1, failed + 1, cancelled + 2 })
				world.post()
				helpers.assert_eq({ #world.posts, #world.cancels }, { sent + 2, cancelled + 2 },
					"a settled timer is never cancelled again")
			end)
		end)
	end

	helpers.it("still delivers the answer whose deadline it could not cancel", function()
		World.inference(function(world)
			world.cancel_outcomes = { "throw" }
			world.post().answer(200, HELLO)
			helpers.assert_eq(world.typed(), { " hello" })
			helpers.assert_eq(world.logged("error", "SCRIPTED_CANCEL"), 1)
		end)
	end)

	helpers.it("retries every timer and leaves only when all are stopped", function()
		for _, outcomes in ipairs({ { "ok", "false" }, { "false", "ok" } }) do
			World.inference(function(world)
				local first, second = world.post(), world.post()
				world.cancel_outcomes = { "false", "false" }
				first.answer(200, HELLO)
				second.answer(200, HELLO)
				world.cancel_outcomes = outcomes
				world.post()
				helpers.assert_eq({ #world.posts, #world.cancels, world.failures }, { 2, 4, 1 })
				world.post()
				helpers.assert_eq({ #world.posts, #world.cancels, world.failures }, { 3, 5, 1 })
			end)
		end
	end)

	helpers.it("leaves once the scheduler released the timer by itself", function()
		World.inference(function(world)
			world.after_outcomes = { "debt" }
			world.post()
			world.timers[1].handle.timer = nil
			world.post()
			helpers.assert_eq({ #world.posts, #world.cancels }, { 1, 0 })
		end)
	end)

	for _, settlement in ipairs({ "cancelled", "released" }) do
		helpers.it("forgets a " .. settlement .. " timer", function()
			World.inference(function(world)
				world.after_outcomes = { "debt" }
				world.post()
				local weak = setmetatable({ world.timers[1].handle }, { __mode = "v" })
				if settlement == "released" then world.timers[1].handle.timer = nil end
				world.timers = {}
				collectgarbage()
				helpers.assert_not_nil(weak[1], "a live debt is owned by the request engine")
				world.post()
				world.cancels = {}
				collectgarbage()
				helpers.assert_nil(weak[1])
			end)
		end)
	end
end)

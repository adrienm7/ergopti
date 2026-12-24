--- tests/unit/ai/engine/mlx/test_mlx_warmup_recovery.lua

--- ==============================================================================
--- MODULE: MLX warmup — recovery after retained cleanup debt
--- DESCRIPTION:
--- A resumed warmup whose dispatch and rollback were both refused may not start
--- a successor. Pins that the retained intention is offered again only when the
--- exact native debt settles, once, and only for the same resume and model.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

local SCRIPT_CONTROL = "shortcuts.engine.script_control"

--- Runs one scenario with routes already discovered.
--- @param scenario function Receives (world, api, discovery_double).
local function with_routes(scenario)
	local double = World.known_discovery()
	World.run({ discovery = double }, function(world, api) scenario(world, api, double) end)
end

--- Returns the number of warmup POSTs sent so far.
local function sent(world) return #world.warmup_client.requests end

--- Stages the resume of a running warmup and publishes the global resume.
local function stage(world, api)
	api.warmup("m", nil)
	world.paused = true
	assert(api.pause_warmup() == true)
	assert(api.resume_warmup() == true)
	world.paused = false
end

--- Leaves the activation with an HTTP request it can neither send nor cancel.
local function strand_request(world, api)
	stage(world, api)
	world.warmup_client.post_outcomes = { "false" }
	world.warmup_client.cancel_outcomes = { "ok", "false", "false", "false", "false" }
	world.fire(0)
	helpers.assert_eq({ sent(world), #world.live() }, { 2, 0 })
end

--- Leaves the activation with a hard timeout it can neither arm nor cancel.
local function strand_timeout(world, api)
	stage(world, api)
	world.after_outcomes = { "debt" }
	world.cancel_outcomes = "false"
	world.fire(0)
	helpers.assert_eq({ sent(world), #world.live(30) }, { 1, 1 })
end

--- Settles the stranded request natively.
local function settle_request(world)
	world.warmup_client.cancel_outcomes = nil
	world.warmup_client.settle()
end





-- =============================
-- =============================
-- ======= 1/ Exact Trigger ====
-- =============================
-- =============================

helpers.describe("MLX warmup recovery trigger", function()
	helpers.it("waits for the stranded request, then retries once after two seconds", function()
		with_routes(function(world, api)
			strand_request(world, api)
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			helpers.assert_eq(world.logged("error", "no exact settlement trigger"), 0)
			helpers.assert_eq(#world.warmup_client.observers, 1)
			settle_request(world)
			helpers.assert_eq({ #world.live(), #world.live(2) }, { 1, 1 })
			world.fire(2)
			helpers.assert_eq(sent(world), 3)
			world.warmup_client.requests[3].answer(200, '{"choices":[]}')
			helpers.assert_eq(api.is_ready(), true)
		end)
	end)

	helpers.it("waits for the stranded timeout, then retries once", function()
		with_routes(function(world, api)
			strand_timeout(world, api)
			helpers.assert_eq(world.observe_calls, 1)
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			world.settle_timer(world.live(30)[1].handle)
			world.cancel_outcomes = nil
			helpers.assert_eq({ #world.live(), #world.live(2) }, { 1, 1 })
			world.fire(2)
			helpers.assert_eq(sent(world), 2)
		end)
	end)

	helpers.it("waits for a discovery owner that could not stop", function()
		with_routes(function(world, api, double)
			stage(world, api)
			world.warmup_client.post_outcomes = { "false" }
			double.debt = true
			double.stop = function() return not double.debt end
			world.fire(0)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(double.calls.onSettled, 1)
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			double.debt = false
			double.observer()
			helpers.assert_eq(#world.live(2), 1)
			double.observer()
			helpers.assert_eq(#world.live(), 1, "a consumed recovery is inert")
			world.fire(2)
			helpers.assert_eq(sent(world), 3)
		end)
	end)

	helpers.it("waits for every debt, observing each one once", function()
		with_routes(function(world, api, double)
			stage(world, api)
			world.after_outcomes = { "debt" }
			world.cancel_outcomes = "false"
			world.warmup_client.cancel_outcomes = { "ok", "false", "false", "false", "false" }
			double.debt = true
			double.stop = function() return not double.debt end
			world.fire(0)
			local function observed()
				return { world.observe_calls, #world.warmup_client.observers, double.calls.onSettled }
			end
			helpers.assert_eq(observed(), { 1, 1, 1 })
			settle_request(world)
			helpers.assert_eq(#world.live(2), 0)
			helpers.assert_eq(observed(), { 1, 0, 1 })
			double.debt = false
			double.observer()
			helpers.assert_eq(#world.live(2), 0)
			helpers.assert_eq(observed(), { 1, 0, 1 })
			helpers.assert_eq(world.logged("error", "non-observable"), 0)
			world.settle_timer(world.live(30)[1].handle)
			helpers.assert_eq(#world.live(2), 1)
		end)
	end)

	helpers.it("arms one retry when its own cleanup settles the observed timer", function()
		with_routes(function(world, api, double)
			stage(world, api)
			world.after_outcomes = { "debt" }
			world.cancel_outcomes = "false"
			double.debt = true
			double.stop = function() return not double.debt end
			world.fire(0)
			world.cancel_outcomes = nil
			double.debt = false
			local stops = 0
			double.stop = function() stops = stops + 1; return true end
			-- The rejoin cancels the timer, whose settlement re-enters the recovery.
			double.observer()
			helpers.assert_eq({ #world.live(), #world.live(2), stops }, { 1, 1, 1 })
		end)
	end)

	helpers.it("retries through the timer its own retry could not commit", function()
		with_routes(function(world, api)
			strand_request(world, api)
			world.after_outcomes = { "debt" }
			world.cancel_outcomes = "false"
			settle_request(world)
			helpers.assert_eq(#world.live(2), 1)
			helpers.assert_eq(world.logged("error", "could not stage or observe its retry"), 0)
			local debt = world.live(2)[1]
			world.settle_timer(debt.handle)
			helpers.assert_eq(#world.live(2), 1)
			world.cancel_outcomes = nil
			world.fire(2)
			helpers.assert_eq(sent(world), 3)
		end)
	end)

	helpers.it("tries a clean retry refusal once more, then says it cannot", function()
		for _, case in ipairs({ { { "refuse" }, 1 }, { { "refuse", "refuse" }, 0 } }) do
			with_routes(function(world, api)
				strand_request(world, api)
				local arms = world.after_calls
				world.after_outcomes = case[1]
				settle_request(world)
				helpers.assert_eq(world.after_calls - arms >= 2, true)
				helpers.assert_eq(#world.live(2), case[2])
			end)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Stale Recovery =======
-- =================================
-- =================================

helpers.describe("MLX warmup stale recovery", function()
	local fences = {
		["another pause"] = function(world) world.paused = true end,
		["another epoch"] = function(world) world.epoch = world.epoch + 1 end,
		["no publication"] = function() package.loaded[SCRIPT_CONTROL] = nil end,
		["an unreadable publication"] = function() package.loaded[SCRIPT_CONTROL].get_pause_epoch = nil end,
	}
	for name, change in pairs(fences) do
		helpers.it("is dropped behind " .. name, function()
			with_routes(function(world, api)
				strand_request(world, api)
				change(world)
				settle_request(world)
				helpers.assert_eq({ sent(world), #world.live() }, { 2, 0 })
				helpers.assert_eq(world.logged("debug", "discarded behind a stale RESUMED fence"), 1)
			end)
		end)
	end

	for name, revoke in pairs({
		stop = function(api) api.stop_warmup() end,
		pause = function(api) api.pause_warmup() end,
		reset = function(api) api.reset_endpoints() end,
		failure = function(api) api.mark_load_failed("m", false) end,
	}) do
		helpers.it("is dropped by a " .. name, function()
			with_routes(function(world, api)
				strand_request(world, api)
				revoke(api)
				settle_request(world)
				helpers.assert_eq({ sent(world), #world.live() }, { 2, 0 })
			end)
		end)
	end

	helpers.it("is replaced by an explicit resume", function()
		with_routes(function(world, api)
			strand_request(world, api)
			world.warmup_client.cancel_outcomes = nil
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq({ sent(world), #world.live(2) }, { 3, 0 })
		end)
	end)

	helpers.it("is not kept for a resume that no pause publication authorised", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			api.pause_warmup()
			package.loaded[SCRIPT_CONTROL] = nil
			world.warmup_client.post_outcomes = { "false" }
			world.warmup_client.cancel_outcomes = { "ok", "ok", "false" }
			helpers.assert_eq(api.resume_warmup(), false)
			helpers.assert_eq(#world.warmup_client.observers, 0)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Refused Observation ===
-- ==================================
-- ==================================

helpers.describe("MLX warmup refused observation", function()
	for _, outcome in ipairs({ "false", "nil", "throw" }) do
		helpers.it("reports a timer observation answering " .. outcome, function()
			with_routes(function(world, api, double)
				double.onSettled = nil
				world.observe_outcomes = { outcome }
				world.warmup_client.onSettled = nil
				strand_timeout(world, api)
				helpers.assert_eq(world.logged("error", "Warmup recovery could not attach to exact timer"), 1)
				helpers.assert_eq(world.logged("error", "activation debt has no exact settlement trigger"), 1)
			end)
		end)

		helpers.it("reports a request observation answering " .. outcome, function()
			with_routes(function(world, api, double)
				double.onSettled = nil
				world.warmup_client.observe_outcomes = { outcome }
				strand_request(world, api)
				helpers.assert_eq(world.logged("error", "could not observe exact HTTP settlement"), 1)
				helpers.assert_eq(world.logged("error", "activation debt has no exact settlement trigger"), 1)
			end)
		end)

		helpers.it("reports a discovery observation answering " .. outcome, function()
			with_routes(function(world, api, double)
				double.onSettled = function()
					if outcome == "throw" then error("OBSERVE") end
					if outcome == "false" then return false end
					return nil
				end
				world.warmup_client.onSettled = nil
				strand_request(world, api)
				helpers.assert_eq(world.logged("error", "could not observe discovery settlement"), 1)
				helpers.assert_eq(world.logged("error", "activation debt has no exact settlement trigger"), 1)
			end)
		end)
	end

	helpers.it("reports owners that expose no settlement port", function()
		with_routes(function(world, api, double)
			double.onSettled = nil
			world.warmup_client.onSettled = nil
			require("core.events.timer_scheduler").onSettled = nil
			strand_timeout(world, api)
			helpers.assert_eq(world.logged("error", "cannot observe exact timer settlement"), 1)
			helpers.assert_eq(world.logged("error", "activation debt has no exact settlement trigger"), 1)
		end)
	end)

	helpers.it("retries each refused observation when another debt settles", function()
		with_routes(function(world, api, double)
			stage(world, api)
			world.after_outcomes = { "debt" }
			world.cancel_outcomes = "false"
			world.observe_outcomes = { "false" }
			world.warmup_client.cancel_outcomes = { "ok", "false", "false", "false", "false" }
			world.warmup_client.observe_outcomes = { "false" }
			double.debt = true
			world.fire(0)
			helpers.assert_eq({ world.observe_calls, #world.warmup_client.observers }, { 1, 0 })
			double.observer()
			helpers.assert_eq({ world.observe_calls, #world.warmup_client.observers }, { 2, 1 })
		end)
	end)

	helpers.it("says so when a settled request still refuses its cleanup", function()
		with_routes(function(world, api, double)
			double.onSettled = nil
			strand_request(world, api)
			world.warmup_client.cancel_outcomes = "false"
			world.warmup_client.settle()
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(world.logged("error", "recovery retained non-observable cleanup debt"), 1)
		end)
	end)
end)

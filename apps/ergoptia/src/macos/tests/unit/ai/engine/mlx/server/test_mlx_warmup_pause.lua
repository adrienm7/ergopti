--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_pause.lua

--- ==============================================================================
--- MODULE: MLX warmup — revocation and remembered intention
--- DESCRIPTION:
--- Pins which refusals keep a stopped warmup unsettled and which intention a
--- pause remembers for its resume.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")
local Json = require("core.fs.adapters.json_codec")

local with_routes = Steps.with_routes
local sent = Steps.sent
local pause_active = Steps.pause_active
local SCRIPT_CONTROL = Steps.SCRIPT_CONTROL
local REFUSALS = Steps.REFUSALS





-- =============================
-- =============================
-- ======= 1/ Revocation =======
-- =============================
-- =============================

helpers.describe("MLX warmup revocation", function()
	helpers.it("stops every local owner and refuses the next warmup", function()
		with_routes(function(world, api, double)
			api.warmup("m", nil)
			helpers.assert_eq(api.stop_warmup(), true)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(world.warmup_client.cancel_calls, 1)
			helpers.assert_eq(double.calls.stop, 1)
			helpers.assert_eq(world.logged("debug", "stop_warmup() — gen bumped to 1"), 1)
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(sent(world), 1)
			helpers.assert_eq(world.logged("debug", "warmup stopped (paused or LLM disabled)"), 1)
		end)
	end)

	for _, operation in ipairs({ "stop_warmup", "pause_warmup" }) do
		for name, refusal in pairs(REFUSALS) do
			helpers.it(operation .. " is false while discovery answers " .. name, function()
				with_routes(function(world, api, double)
					double.stop = refusal or nil
					helpers.assert_eq(api[operation](), false)
					helpers.assert_eq(world.logged("error", "discovery cancellation retained exact cleanup debt"), 1)
					helpers.assert_eq(world.logged("error", "MLX warmup owner remains unsettled"), 1)
				end)
			end)

			helpers.it(operation .. " is false while its HTTP client answers " .. name, function()
				with_routes(function(world, api)
					world.warmup_client.cancel = refusal or nil
					helpers.assert_eq(api[operation](), false)
					helpers.assert_eq(world.logged("error", "Warmup POST cancellation retained exact HTTP debt"), 1)
					helpers.assert_eq(world.logged("error", "MLX warmup owner remains unsettled"), 1)
				end)
			end)
		end
	end

	helpers.it("commits over a poll task whose exit is pending, and only then", function()
		with_routes(function(world, api, double)
			double.stop = function() return false, "pending" end
			helpers.assert_eq(api.stop_warmup(), true)
			helpers.assert_eq(world.logged("debug", "awaits the poll task's native exit"), 1)
			helpers.assert_eq(world.logged("error", ""), 0)
			double.stop = function() return false, "refused" end
			helpers.assert_eq(api.stop_warmup(), false)
		end)
	end)

	for _, delay in ipairs({ 30, 2 }) do
		helpers.it("is false while its " .. delay .. " s timer cannot be cancelled", function()
			with_routes(function(world, api)
				api.warmup("m", nil)
				if delay == 2 then world.warmup_client.requests[1].answer(500) end
				world.cancel_outcomes = { "false" }
				helpers.assert_eq(api.stop_warmup(), false)
				helpers.assert_eq(#world.live(delay), 1)
				helpers.assert_eq(api.stop_warmup(), true)
				helpers.assert_eq(#world.live(), 0)
			end)
		end)
	end
end)





-- ====================================
-- ====================================
-- ======= 2/ Remembered Intent =======
-- ====================================
-- ====================================

--- Pauses then resumes a running script and reports the restarted warmups.
local function cycle(prepare)
	local restarted, resumed
	with_routes(function(world, api, double)
		prepare(world, api, double)
		local before = sent(world)
		api.pause_warmup()
		world.warmup_client.active = false
		resumed = api.resume_warmup()
		restarted = sent(world) - before
	end)
	return restarted, resumed
end

helpers.describe("MLX warmup intention across a pause, part 1", function()
	helpers.it("restarts the last model and profile of a running warmup", function()
		with_routes(function(world, api)
			api.warmup("m", { prompt = "plain" })
			api.pause_warmup()
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(sent(world), 2)
			local payload = Json.decode(world.warmup_client.requests[2].body)
			helpers.assert_eq({ payload.model, payload.prompt }, { "m", "plain" })
			helpers.assert_eq(world.logged("debug", "resume_warmup() — self-retry chain re-enabled."), 1)
			world.warmup_client.requests[2].answer(200, '{"choices":[]}')
			helpers.assert_eq(api.is_ready(), true)
			helpers.assert_eq(api.pause_warmup(), true)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(sent(world), 2, "a consumed intention is not replayed")
		end)
	end)

	helpers.it("restarts nothing that was idle, but accepts the next warmup", function()
		with_routes(function(world, api)
			helpers.assert_eq(api.pause_warmup(), true)
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(sent(world), 0)
			helpers.assert_eq(api.warmup("m", nil), true)
			helpers.assert_eq(sent(world), 1)
		end)
	end)

	helpers.it("counts any native owner that is alive or unreadable", function()
		helpers.assert_eq({ cycle(function(world) world.warmup_client.active = true end) }, { 1, true })
		helpers.assert_eq({ cycle(function(world) world.warmup_client.active_outcome = "throw" end) }, { 1, true })
		helpers.assert_eq({ cycle(function(world) world.warmup_client.isActive = nil end) }, { 0, true })
		helpers.assert_eq({ cycle(function(_, _, double) double.is_active = function() return true end end) }, { 1, true })
		helpers.assert_eq({ cycle(function(_, _, double) double.is_active = function() error("A") end end) }, { 1, true })
		helpers.assert_eq({ cycle(function(_, _, double) double.is_active = nil end) }, { 0, true })
	end)

	helpers.it("invents no model for work it never named", function()
		with_routes(function(world, api)
			world.warmup_client.active = true
			api.pause_warmup()
			api.resume_warmup()
			helpers.assert_nil(Json.decode(world.warmup_client.requests[1].body).model)
			helpers.assert_eq(#world.profile_calls, 0)
		end)
	end)

	helpers.it("forgets every timer a declared failure released", function()
		for _, delay in ipairs({ 30, 2 }) do
			with_routes(function(world, api)
				api.warmup("m", nil)
				if delay == 2 then world.warmup_client.requests[1].answer(500) end
				api.mark_load_failed("m", false)
				world.warmup_client.active = false
				api.pause_warmup()
				helpers.assert_eq(api.resume_warmup(), true, "nothing was left to restart")
			end)
		end
	end)
end)

helpers.describe("MLX warmup intention across a pause, part 2", function()
	helpers.it("forgets a refused timer that settled on its own", function()
		for _, delay in ipairs({ 30, 2 }) do
			with_routes(function(world, api)
				if delay == 30 then world.after_outcomes = { "debt" } end
				api.warmup("m", nil)
				if delay == 2 then
					world.after_outcomes = { "debt" }
					world.warmup_client.requests[1].answer(500)
				end
				world.settle_timer(world.live(delay)[1].handle)
				api.mark_load_failed("m", false)
				api.pause_warmup()
				helpers.assert_eq(api.resume_warmup(), true, "nothing was left to restart")
			end)
		end
	end)

	helpers.it("counts a timer its refused arming left alive", function()
		helpers.assert_eq({ cycle(function(world, api)
			world.after_outcomes = { "debt" }
			api.warmup("m", nil)
			helpers.assert_eq(#world.live(30), 1)
		end) }, { 1, true })
		helpers.assert_eq({ cycle(function(world, api)
			api.warmup("m", nil)
			world.after_outcomes = { "debt" }
			world.warmup_client.requests[1].answer(500)
			helpers.assert_eq(#world.live(2), 1)
		end) }, { 1, true })
	end)

	helpers.it("remembers the first of two pauses", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			api.pause_warmup()
			api.pause_warmup()
			api.resume_warmup()
			helpers.assert_eq(sent(world), 2)
		end)
	end)

	helpers.it("preserves an explicit stop made before the pause", function()
		with_routes(function(world, api, double)
			api.stop_warmup()
			world.warmup_client.active = true
			api.pause_warmup()
			local stops = double.calls.stop
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(double.calls.stop, stops + 1)
			helpers.assert_nil(double.calls.resume)
			helpers.assert_eq(world.logged("debug", "preserved the pre-pause stopped state"), 1)
			helpers.assert_eq(api.warmup("m", nil), false)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(double.calls.resume, 1)
			helpers.assert_eq(api.warmup("m", nil), true)
		end)
	end)

	helpers.it("remembers nothing of a warmup stopped before a resume", function()
		helpers.assert_eq({ cycle(function(_, api)
			api.warmup("m", nil)
			api.stop_warmup()
			helpers.assert_eq(api.resume_warmup(), true)
		end) }, { 0, true })
	end)

	helpers.it("forgets an idle pause once it is resumed", function()
		helpers.assert_eq({ cycle(function(world, api)
			api.pause_warmup()
			helpers.assert_eq(api.resume_warmup(), true)
			world.warmup_client.active = true
		end) }, { 1, true })
	end)
end)

helpers.describe("MLX warmup intention across a pause, part 3", function()
	helpers.it("remembers nothing of the model before a reset", function()
		helpers.assert_eq({ cycle(function(_, api)
			api.warmup("old", nil)
			api.reset_endpoints()
		end) }, { 0, true })
		with_routes(function(world, api)
			pause_active(world, api)
			api.reset_endpoints()
			world.paused = false
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(sent(world), 1, "the replaced model must not be warmed")
			helpers.assert_eq(api.warmup("new", nil), true)
		end)
	end)

	helpers.it("lets a stop during the pause win over the later resume", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			api.pause_warmup()
			api.stop_warmup()
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(sent(world), 1)
			helpers.assert_eq(api.warmup("m", nil), false)
		end)
	end)

	helpers.it("touches nothing when neither paused nor stopped", function()
		with_routes(function(world, api, double)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(double.calls, {})
			helpers.assert_eq(world.warmup_client.cancel_calls, 0)
		end)
	end)

	helpers.it("belongs to the model a reset replaced", function()
		local function warm_after_reset(prepare, paused)
			local accepted
			with_routes(function(world, api)
				prepare(api)
				api.pause_warmup()
				world.paused = paused
				api.reset_endpoints()
				world.paused = false
				accepted = api.warmup("new", nil)
				helpers.assert_eq(#world.live(0), 0)
			end)
			return accepted
		end
		local function running(api) api.warmup("old", nil) end
		helpers.assert_eq(warm_after_reset(running, false), true)
		helpers.assert_eq(warm_after_reset(running, true), false)
		helpers.assert_eq(warm_after_reset(function(api) api.stop_warmup() end, false), false)
	end)

	helpers.it("stays closed after a reset that cannot read the pause", function()
		with_routes(function(world, api)
			api.pause_warmup()
			package.loaded[SCRIPT_CONTROL].get_pause_epoch = nil
			api.reset_endpoints()
			helpers.assert_eq(api.warmup("new", nil), false)
			helpers.assert_eq(sent(world), 0)
		end)
	end)
end)

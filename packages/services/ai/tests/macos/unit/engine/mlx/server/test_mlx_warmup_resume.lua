--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_resume.lua

--- ==============================================================================
--- MODULE: MLX warmup — staged resume
--- DESCRIPTION:
--- Pins how a resume waits for the global RESUMED publication and how a
--- refused activation is offered again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")
local Json = require("core.fs.adapters.json_codec")

local with_routes = Steps.with_routes
local sent = Steps.sent
local pause_active = Steps.pause_active
local commit_resume = Steps.commit_resume
local SCRIPT_CONTROL = Steps.SCRIPT_CONTROL
local REFUSALS = Steps.REFUSALS





-- ==============================
-- ==============================
-- ======= 1/ Pause Fence =======
-- ==============================
-- ==============================

local unreadable = {
	["no pause predicate"] = function(control) control.is_paused = nil end,
	["no pause epoch"] = function(control) control.get_pause_epoch = nil end,
	["a raising predicate"] = function(control) control.is_paused = function() error("P") end end,
	["a non-boolean pause"] = function(control) control.is_paused = function() return "no" end end,
	["a raising epoch"] = function(control) control.get_pause_epoch = function() error("E") end end,
	["a non-numeric epoch"] = function(control) control.get_pause_epoch = function() return "7" end end,
}

local reasons = {
	["no pause predicate"] = "global pause fence API unavailable",
	["no pause epoch"] = "global pause fence API unavailable",
	["a raising predicate"] = "global pause state unreadable: ",
	["a non-boolean pause"] = "global pause state unreadable: no",
	["a raising epoch"] = "global pause epoch unreadable: ",
	["a non-numeric epoch"] = "global pause epoch unreadable: 7",
}

helpers.describe("MLX warmup pause fence, part 1", function()
	for name, breakage in pairs(unreadable) do
		helpers.it("refuses to resume behind " .. name .. " and keeps the intention", function()
			with_routes(function(world, api)
				pause_active(world, api)
				world.paused = false
				local control = package.loaded[SCRIPT_CONTROL]
				local intact = { is_paused = control.is_paused, get_pause_epoch = control.get_pause_epoch }
				breakage(control)
				helpers.assert_eq(api.resume_warmup(), false)
				helpers.assert_eq({ sent(world), #world.live() }, { 1, 0 })
				helpers.assert_eq(world.logged("error", "resume_warmup() refused: " .. reasons[name]), 1)
				control.is_paused, control.get_pause_epoch = intact.is_paused, intact.get_pause_epoch
				helpers.assert_eq(api.resume_warmup(), true)
				helpers.assert_eq(sent(world), 2)
			end)
		end)
	end

	helpers.it("resumes at once where no pause publication exists", function()
		with_routes(function(world, api)
			api.warmup("m", nil)
			api.pause_warmup()
			package.loaded[SCRIPT_CONTROL] = nil
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq({ sent(world), #world.live(0) }, { 2, 0 })
		end)
	end)

	helpers.it("cannot stage a stopped warmup that no pause captured", function()
		with_routes(function(world, api)
			api.stop_warmup()
			world.paused = true
			helpers.assert_eq(api.resume_warmup(), false)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(world.logged("error", "refused to stage without a pause snapshot"), 1)
		end)
	end)

	for name, refusal in pairs(REFUSALS) do
		helpers.it("stages nothing while discovery stop answers " .. name, function()
			with_routes(function(world, api, double)
				pause_active(world, api)
				double.stop = refusal or nil
				helpers.assert_eq(api.resume_warmup(), false)
				helpers.assert_eq(#world.live(), 0)
				helpers.assert_eq(world.logged("error", "refused while exact cleanup remains pending"), 1)
			end)
		end)

		helpers.it("stays closed while discovery resume answers " .. name, function()
			with_routes(function(world, api, double)
				pause_active(world, api)
				world.paused = false
				local real = double.resume
				double.resume = refusal or nil
				helpers.assert_eq(api.resume_warmup(), false)
				helpers.assert_eq(sent(world), 1)
				helpers.assert_eq(api.warmup("m", nil), false)
				helpers.assert_eq(world.logged("error", "Warmup activation retained discovery cleanup debt"), 1)
				double.resume = real
				helpers.assert_eq(api.resume_warmup(), true)
				helpers.assert_eq(sent(world), 2)
			end)
		end)
	end
end)

helpers.describe("MLX warmup pause fence, part 2", function()
	helpers.it("resumes nothing while a local owner refuses its cleanup", function()
		with_routes(function(world, api)
			pause_active(world, api)
			world.paused = false
			world.warmup_client.cancel_outcomes = { "false" }
			helpers.assert_eq(api.resume_warmup(), false)
			helpers.assert_eq(sent(world), 1)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(sent(world), 2)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Staged Resume =======
-- ================================
-- ================================

local mismatches = {
	["still paused"] = function(world) world.paused = true end,
	["another epoch"] = function(world) world.epoch = world.epoch + 1 end,
	["no publication"] = function() package.loaded[SCRIPT_CONTROL] = nil end,
	["an unreadable publication"] = function() package.loaded[SCRIPT_CONTROL].get_pause_epoch = nil end,
}

local reasons = {
	["still paused"] = "true", ["another epoch"] = "false", ["no publication"] = "nil",
	["an unreadable publication"] = "global pause fence API unavailable",
}

helpers.describe("MLX warmup staged resume, part 1", function()
	helpers.it("waits on one zero-delay timer for the global resume", function()
		with_routes(function(world, api)
			pause_active(world, api)
			helpers.assert_eq(api.resume_warmup(), true)
			local arms = world.after_calls
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(world.after_calls, arms, "the staged timer is kept, not replaced")
			helpers.assert_eq(#world.live(), 1)
			helpers.assert_eq(#world.live(0), 1)
			helpers.assert_eq(sent(world), 1)
			local entry = commit_resume(world)
			helpers.assert_eq(sent(world), 2)
			entry.fn()
			helpers.assert_eq(sent(world), 2)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	for name, change in pairs(mismatches) do
		helpers.it("is discarded, not lost, behind " .. name, function()
			with_routes(function(world, api)
				pause_active(world, api)
				local control = package.loaded[SCRIPT_CONTROL]
				local epoch = control.get_pause_epoch
				api.resume_warmup()
				world.paused = false
				change(world)
				local entry = world.fire(0)
				helpers.assert_eq({ sent(world), #world.live() }, { 1, 0 })
				helpers.assert_eq(world.logged("debug", "global RESUMED fence did not match: " .. reasons[name] .. "."), 1)
				package.loaded[SCRIPT_CONTROL] = control
				control.get_pause_epoch = epoch
				world.paused = false
				world.epoch = 7
				entry.fn()
				helpers.assert_eq(sent(world), 1, "a discarded stage cannot be delivered again")
				helpers.assert_eq(api.resume_warmup(), true)
				helpers.assert_eq(sent(world), 2)
			end)
		end)
	end

	helpers.it("does nothing while its fired timer holds cleanup debt", function()
		with_routes(function(world, api)
			pause_active(world, api)
			api.resume_warmup()
			world.paused = false
			world.live(0)[1].fn()
			helpers.assert_eq(sent(world), 1)
			helpers.assert_eq(world.logged("error", "Staged warmup resume fired with exact timer cleanup debt"), 1)
		end)
	end)
end)

helpers.describe("MLX warmup staged resume, part 2", function()
	for name, revoke in pairs({
		stop = function(api) return api.stop_warmup() end,
		pause = function(api) return api.pause_warmup() end,
		reset = function(api) return api.reset_endpoints() end,
	}) do
		helpers.it("is revoked by a " .. name .. ", even one that could not cancel it", function()
			with_routes(function(world, api)
				pause_active(world, api)
				api.resume_warmup()
				helpers.assert_eq(revoke(api), true)
				helpers.assert_eq(#world.live(), 0)
			end)
			with_routes(function(world, api)
				pause_active(world, api)
				api.resume_warmup()
				world.cancel_outcomes = { "false" }
				helpers.assert_eq(revoke(api), false)
				helpers.assert_eq(world.logged("error", "Warmup resume timer cleanup was refused"), 1)
				commit_resume(world)
				helpers.assert_eq(sent(world), 1)
			end)
		end)
	end

	for _, outcome in ipairs({ "refuse", "throw", "nil", "debt" }) do
		helpers.it("is refused, without a retry, when its timer answers " .. outcome, function()
			with_routes(function(world, api)
				pause_active(world, api)
				local arms = world.after_calls
				world.after_outcomes = { outcome }
				helpers.assert_eq(api.resume_warmup(), false)
				helpers.assert_eq(world.after_calls, arms + 1)
				helpers.assert_eq(#world.live(0), outcome == "debt" and 1 or 0)
				helpers.assert_eq(world.logged("error", "Warmup resume staging did not commit: "
					.. (({ refuse = "false.", debt = "false.", ["nil"] = "false.", throw = "" })[outcome])), 1)
				helpers.assert_eq(world.logged("error", "SCRIPTED_AFTER"), outcome == "throw" and 1 or 0)
				helpers.assert_eq(api.resume_warmup(), true)
				helpers.assert_eq(#world.live(0), 1)
				commit_resume(world)
				helpers.assert_eq(sent(world), 2)
			end)
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 3/ Refused Activation =======
-- =====================================
-- =====================================

--- Stages a resume whose activation cannot dispatch its request.
local function refuse_activation(world, api)
	pause_active(world, api)
	api.resume_warmup()
	world.warmup_client.post_outcomes = { "false" }
end

helpers.describe("MLX warmup refused activation, part 1", function()
	helpers.it("offers the same intention again two seconds later", function()
		with_routes(function(world, api)
			refuse_activation(world, api)
			commit_resume(world)
			helpers.assert_eq(sent(world), 2)
			helpers.assert_eq(world.logged("error", "activation did not commit; intention retained"), 1)
			helpers.assert_eq(#world.live(), 1)
			helpers.assert_eq(#world.live(2), 1)
			helpers.assert_eq(api.warmup("m", nil), false, "the owner stays closed until the retry")
			world.fire(2)
			helpers.assert_eq(sent(world), 3)
			helpers.assert_eq(Json.decode(world.warmup_client.requests[3].body).prompt, "plain")
			world.warmup_client.requests[3].answer(200, '{"choices":[]}')
			helpers.assert_eq(api.is_ready(), true)
			helpers.assert_eq(#world.live(), 0)
		end)
	end)

	helpers.it("arms no retry when discovery itself did not reopen", function()
		with_routes(function(world, api, double)
			pause_active(world, api)
			api.resume_warmup()
			double.resume = function() return false end
			commit_resume(world)
			helpers.assert_eq({ sent(world), #world.live() }, { 1, 0 })
		end)
	end)

	helpers.it("arms no retry for a model given up meanwhile", function()
		with_routes(function(world, api)
			pause_active(world, api)
			api.resume_warmup()
			world.now = world.now + 500
			commit_resume(world)
			helpers.assert_eq(api.is_load_failed(), true)
			helpers.assert_eq({ sent(world), #world.live() }, { 1, 0 })
			local cancels = world.warmup_client.cancel_calls
			api.resume_warmup()
			helpers.assert_eq(world.warmup_client.cancel_calls, cancels + 1)
			helpers.assert_eq(world.logged("debug", "already marked as failed"), 0, "its intention was dropped")
		end)
	end)

	helpers.it("arms the retry on the second try, never a third", function()
		for refusals, live in pairs({ [1] = 1, [2] = 0 }) do
			with_routes(function(world, api)
				refuse_activation(world, api)
				world.after_outcomes = refusals == 1 and { "ok", "refuse" } or { "ok", "refuse", "refuse" }
				local arms = world.after_calls
				commit_resume(world)
				helpers.assert_eq(world.after_calls, arms + 3)
				helpers.assert_eq(#world.live(2), live)
				helpers.assert_eq(world.logged("debug", "Retrying one clean warmup stage acquisition"), 1)
				helpers.assert_eq(world.logged("error", "Warmup activation retry staging did not commit"), 1 - live)
				helpers.assert_eq(world.observe_calls, 0)
			end)
		end
	end)
end)

helpers.describe("MLX warmup refused activation, part 2", function()
	helpers.it("waits for the retry timer it could neither commit nor release", function()
		with_routes(function(world, api)
			refuse_activation(world, api)
			world.after_outcomes = { "ok", "debt" }
			world.cancel_outcomes = { "ok", "false", "false", "false", "false", "false" }
			commit_resume(world)
			helpers.assert_eq(#world.live(2), 1)
			helpers.assert_eq(world.logged("error", "Warmup activation retry staging did not commit"), 1)
			local debt = world.live(2)[1]
			helpers.assert_eq(debt.handle.committed, false, "the refused timer is still the live one")
			world.settle_timer(debt.handle)
			helpers.assert_eq(#world.live(2), 1, "the settled debt releases one fresh retry")
			world.fire(2)
			helpers.assert_eq(sent(world), 3)
		end)
	end)

	helpers.it("sends nothing once discovery lost its resume port", function()
		with_routes(function(world, api, double)
			pause_active(world, api)
			world.paused = false
			double.resume = function()
				double.resume = nil
				return true
			end
			helpers.assert_eq(api.resume_warmup(), false)
			helpers.assert_eq(sent(world), 1)
		end)
	end)

	helpers.it("checks discovery again before it sends the retained request", function()
		with_routes(function(world, api, double)
			pause_active(world, api)
			world.paused = false
			local answers = { true, false }
			double.resume = function() return table.remove(answers, 1) end
			helpers.assert_eq(api.resume_warmup(), false)
			helpers.assert_eq(sent(world), 1)
			helpers.assert_eq(world.logged("error",
				"re-offer refused while exact activation debt remains (local=true, discovery=false)"), 1)
		end)
		with_routes(function(world, api)
			pause_active(world, api)
			world.paused = false
			world.warmup_client.cancel_outcomes = { "ok", "false" }
			helpers.assert_eq(api.resume_warmup(), false)
			helpers.assert_eq(sent(world), 1)
			helpers.assert_eq(world.logged("error", "(local=false, discovery=true)"), 1)
		end)
	end)
end)

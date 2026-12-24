--- tests/unit/ai/engine/mlx/test_mlx_warmup_lifecycle.lua

--- ==============================================================================
--- MODULE: MLX warmup — stop, pause and staged resume
--- DESCRIPTION:
--- Pins which intention a pause remembers, which refusals keep the owner
--- unsettled, how a resume waits for the global RESUMED publication, and how a
--- failed activation is offered again without racing retained cleanup.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")
local Json = require("core.fs.adapters.json_codec")

local SCRIPT_CONTROL = "shortcuts.engine.script_control"

--- Runs one scenario with routes already discovered.
--- @param scenario function Receives (world, api, discovery_double).
local function with_routes(scenario)
	local double = World.known_discovery()
	World.run({ discovery = double }, function(world, api) scenario(world, api, double) end)
end

--- Returns the number of warmup POSTs sent so far.
local function sent(world) return #world.warmup_client.requests end

--- Pauses a running warmup behind a paused script.
local function pause_active(world, api)
	api.warmup("m", { prompt = "plain" })
	world.paused = true
	helpers.assert_eq(api.pause_warmup(), true)
	helpers.assert_eq(#world.live(), 0)
end

--- Publishes the global resume and fires the staged activation.
local function commit_resume(world)
	world.paused = false
	return world.fire(0)
end

local REFUSALS = {
	["false"] = function() return false end,
	["nil"] = function() return nil end,
	["throw"] = function() error("SCRIPTED") end,
	["missing"] = false,
}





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





-- =================================
-- =================================
-- ======= 2/ Remembered Intent ====
-- =================================
-- =================================

helpers.describe("MLX warmup intention across a pause", function()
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





-- ===========================
-- ===========================
-- ======= 3/ Pause Fence ====
-- ===========================
-- ===========================

helpers.describe("MLX warmup pause fence", function()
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





-- =============================
-- =============================
-- ======= 4/ Staged Resume ====
-- =============================
-- =============================

helpers.describe("MLX warmup staged resume", function()
	helpers.it("waits on one zero-delay timer for the global resume", function()
		with_routes(function(world, api)
			pause_active(world, api)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(api.resume_warmup(), true)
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

	local mismatches = {
		["still paused"] = function(world) world.paused = true end,
		["another epoch"] = function(world) world.epoch = world.epoch + 1 end,
		["no publication"] = function() package.loaded[SCRIPT_CONTROL] = nil end,
		["an unreadable publication"] = function() package.loaded[SCRIPT_CONTROL].get_pause_epoch = nil end,
	}
	for name, change in pairs(mismatches) do
		helpers.it("is discarded, not lost, behind " .. name, function()
			with_routes(function(world, api)
				pause_active(world, api)
				local control = package.loaded[SCRIPT_CONTROL]
				local epoch = control.get_pause_epoch
				api.resume_warmup()
				world.paused = false
				change(world)
				world.fire(0)
				helpers.assert_eq({ sent(world), #world.live() }, { 1, 0 })
				helpers.assert_eq(world.logged("debug", "global RESUMED fence did not match"), 1)
				package.loaded[SCRIPT_CONTROL] = control
				control.get_pause_epoch = epoch
				world.paused = false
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
				helpers.assert_eq(world.logged("error", "Warmup resume staging did not commit: "), 1)
				helpers.assert_eq(world.logged("error", "SCRIPTED_AFTER"), outcome == "throw" and 1 or 0)
				helpers.assert_eq(api.resume_warmup(), true)
				helpers.assert_eq(#world.live(0), 1)
				commit_resume(world)
				helpers.assert_eq(sent(world), 2)
			end)
		end)
	end
end)





-- =================================
-- =================================
-- ======= 5/ Refused Activation ===
-- =================================
-- =================================

helpers.describe("MLX warmup refused activation", function()
	--- Stages a resume whose activation cannot dispatch its request.
	local function refuse_activation(world, api)
		pause_active(world, api)
		api.resume_warmup()
		world.warmup_client.post_outcomes = { "false" }
	end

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

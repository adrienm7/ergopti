--- tests/unit/ai/engine/remote/test_remote_warmup_recovery.lua

--- ==============================================================================
--- MODULE: Remote Warmup Recovery (macOS)
--- DESCRIPTION:
--- A pause that interrupted a warmup keeps its intent. Pins how that intent
--- comes back: the staging timer while the script is still paused, the retry
--- when a timer or the probe cannot start, the wait for a native timer or
--- client that has not settled, and everything that makes a late delivery
--- obsolete (another pause epoch, a stop, another entry).
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

local MODELS = '{"data":[]}'
local PENDING, STAGE_DELAY = "keychain:a", 0.05

--- Runs a callback over a world whose warmup a pause interrupted.
--- @param token string|nil The entry's stored key.
--- @param callback function Receives (world, remote, timers added, probes added).
local function interrupted(token, callback)
	World.with(nil, function(world)
		world.select({ id = "a", provider = "openai", token = token or "plain", model = "m" })
		helpers.assert_eq(world.remote.warmup("m", "p"), true)
		helpers.assert_eq(world.remote.pause_warmup(), true)
		world.logs = {}
		local first_probe = #world.requests
		callback(world, world.remote, function() return #world.timers end, function() return #world.requests - first_probe end)
	end)
end

--- Stages the resume while the script is still paused, then lifts the pause.
local function stage(world)
	world.paused = true
	local staged = world.remote.resume_warmup()
	world.paused = false
	return staged, world.timers[#world.timers]
end




-- =========================================
-- =========================================
-- ======= 1/ Staged Resume ================
-- =========================================
-- =========================================

helpers.describe("remote warmup recovery: the staged resume", function()
	helpers.it("waits for the pause to end, then probes once and forgets the intent", function()
		interrupted(nil, function(world, remote, timers, probes)
			local staged, timer = stage(world)
			helpers.assert_eq(staged, true)
			helpers.assert_eq(timers(), 1)
			helpers.assert_eq(timer.delay, STAGE_DELAY)
			helpers.assert_eq(probes(), 0)
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_eq(timers(), 1, "a committed stage is not doubled")
			timer.fire()
			helpers.assert_eq(probes(), 1)
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq(remote.is_ready(), true)
			helpers.assert_eq(timers(), 1, "the intent is consumed")
			timer.fire()
			helpers.assert_eq(probes(), 1, "a late second delivery does nothing")
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("probes at once when nothing is paused any more", function()
		interrupted(nil, function(world, remote, timers, probes)
			local got = {}
			local warmup = remote.warmup
			remote.warmup = function(model, profile, done) got = { model, profile }; return warmup(model, profile, done) end
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq(got, { "m", "p" }, "the interrupted warmup's own arguments")
			helpers.assert_eq(timers(), 0)
			helpers.assert_eq(probes(), 1)
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq(probes(), 1, "nothing left to resume")
		end)
	end)

	helpers.it("a second resume replaces the stage instead of adding one", function()
		interrupted(nil, function(world, _, timers, probes)
			local _, first = stage(world)
			local _, second = stage(world)
			helpers.assert_eq(timers(), 2)
			helpers.assert_eq(world.timer_cancels, 1)
			first.fire()
			helpers.assert_eq(probes(), 0, "the replaced stage is inert")
			second.fire()
			helpers.assert_eq(probes(), 1)
		end)
	end)

	for _, state in ipairs({ { "is paused again", true, 0 }, { "cannot be read", "throw", 0 } }) do
		helpers.it("stages again when the script " .. state[1] .. " at delivery", function()
			interrupted(nil, function(world, _, timers, probes)
				local _, timer = stage(world)
				world.paused = state[2]
				timer.fire()
				helpers.assert_eq(timers(), 2)
				helpers.assert_eq(probes(), 0)
				world.paused = false
				world.timers[2].fire()
				helpers.assert_eq(probes(), 1)
			end)
		end)

		helpers.it("never probes directly when the script " .. state[1] .. " and no timer can be armed", function()
			interrupted(nil, function(world, _, timers, probes)
				local _, timer = stage(world)
				world.paused = state[2]
				world.after_modes = { "refuse", "refuse" }
				timer.fire()
				world.paused = false
				helpers.assert_eq(timers(), 1)
				helpers.assert_eq(probes(), 0)
				helpers.assert_eq(world.logged("error", "Remote warmup resume staging failed"), 2)
			end)
		end)
	end

	helpers.it("is dropped by another pause epoch, a stop or another entry", function()
		interrupted(nil, function(world, _, timers, probes)
			local _, timer = stage(world)
			world.epoch = 1
			timer.fire()
			helpers.assert_eq(timers() + probes(), 1)
		end)
		interrupted(nil, function(world, remote, timers, probes)
			local _, timer = stage(world)
			helpers.assert_eq(remote.stop_warmup(), true)
			timer.fire()
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_eq(timers() + probes(), 1)
		end)
		interrupted(nil, function(world, remote, timers, probes)
			local _, timer = stage(world)
			remote.set_active_entry_id("")
			timer.fire()
			remote.set_active_entry_id("a")
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_eq(timers() + probes(), 1, "the new identity owes no resume")
		end)
	end)

	helpers.it("a failed cancellation of the stage is reported by every owner", function()
		for _, outcome in ipairs({ false, "throw" }) do
			interrupted(nil, function(world, remote, timers)
				stage(world)
				world.timer_cancel = outcome
				helpers.assert_eq(remote.stop_warmup(), false)
				helpers.assert_eq(remote.resume_warmup(), false)
				remote.set_active_entry_id("")
				helpers.assert_eq(world.logged("error", "resume-stage cancellation failed during identity change"), 1)
				world.timer_cancel = true
				helpers.assert_eq(remote.stop_warmup(), true, "the same timer is settled later")
				local cancels = world.timer_cancels
				helpers.assert_eq(remote.stop_warmup(), true)
				helpers.assert_eq(world.timer_cancels, cancels, "and then forgotten")
				helpers.assert_eq(timers(), 1)
			end)
		end
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Refused Timers ===============
-- =========================================
-- =========================================

helpers.describe("remote warmup recovery: timers that cannot be armed", function()
	for _, mode in ipairs({ "refuse", "throw" }) do
		helpers.it("a stage that answers " .. mode .. " leaves the intent for the next readiness read", function()
			interrupted(nil, function(world, remote, timers, probes)
				world.after_modes = { mode }
				local staged = stage(world)
				helpers.assert_eq(staged, false)
				helpers.assert_eq(world.logged("error", "Remote warmup resume staging failed"), 1)
				helpers.assert_eq(remote.is_ready(), false)
				helpers.assert_eq(timers(), 1)
				world.timers[1].fire()
				helpers.assert_eq(probes(), 1)
			end)
		end)

		helpers.it("tries once more after " .. mode .. ", then probes directly", function()
			interrupted(nil, function(world, remote, timers, probes)
				world.after_modes = { mode }
				helpers.assert_eq(remote.is_ready(), false)
				helpers.assert_eq(timers(), 1, "the replacement is armed")
				helpers.assert_eq(probes(), 0)
			end)
			interrupted(nil, function(world, remote, timers, probes)
				world.after_modes = { mode, mode }
				helpers.assert_eq(remote.is_ready(), false)
				helpers.assert_eq(timers(), 0)
				helpers.assert_eq(probes(), 1)
				world.reply(world.last(), 200, MODELS)
				helpers.assert_eq(remote.is_ready(), true)
				helpers.assert_eq(probes(), 1)
			end)
		end)
	end

	helpers.it("the readiness read recovers nothing while paused or unreadable", function()
		interrupted(nil, function(world, remote, timers, probes)
			for _, paused in ipairs({ true, "throw" }) do
				world.paused = paused
				helpers.assert_eq(remote.is_ready(), false)
			end
			helpers.assert_eq(timers() + probes(), 0)
		end)
	end)

	helpers.it("a direct probe is refused when the state changed during the attempts", function()
		for _, change in ipairs({ "epoch", "paused", "unreadable" }) do
			interrupted(nil, function(world, remote, timers, probes)
				local scheduler = require("core.events.timer_scheduler")
				local after = scheduler.after
				world.after_modes = { "refuse", "refuse" }
				scheduler.after = function(...)
					if change == "epoch" then world.epoch = 5
					elseif change == "paused" then world.paused = true
					else world.paused = "throw" end
					return after(...)
				end
				helpers.assert_eq(remote.is_ready(), false)
				helpers.assert_eq(timers() + probes(), 0, change)
			end)
		end
	end)

	helpers.it("a half-armed timer is kept, replaced by nothing, and followed once it settles", function()
		interrupted(nil, function(world, remote, timers, probes)
			world.after_modes = { "partial" }
			world.timer_cancel = false
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_eq(timers(), 1, "no second timer beside a live one")
			helpers.assert_eq(world.logged("error", "Remote warmup resume staging failed"), 1)
			world.timer_cancel = true
			world.timers[1].settle()
			helpers.assert_eq(timers(), 2, "one successor")
			helpers.assert_eq(probes(), 0)
			world.timers[2].fire()
			helpers.assert_eq(probes(), 1)
		end)
	end)

	helpers.it("a half-armed second attempt is kept too, without a direct probe", function()
		interrupted(nil, function(world, remote, timers, probes)
			world.after_modes = { "refuse", "partial" }
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_eq(timers(), 1)
			helpers.assert_eq(probes(), 0)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Unsettled Timers =============
-- =========================================
-- =========================================

helpers.describe("remote warmup recovery: a delivered timer that did not stop", function()
	helpers.it("probes only after it settles, with one successor for repeated deliveries", function()
		interrupted(nil, function(world, _, timers, probes)
			local _, timer = stage(world)
			timer.fire(true)
			timer.fire(true)
			helpers.assert_eq(timers(), 1)
			helpers.assert_eq(probes(), 0)
			timer.settle()
			helpers.assert_eq(timers(), 2)
			world.timers[2].fire()
			helpers.assert_eq(probes(), 1)
		end)
	end)

	helpers.it("probes directly when it settles and no other timer can be armed", function()
		interrupted(nil, function(world, _, timers, probes)
			local _, timer = stage(world)
			timer.fire(true)
			world.after_modes = { "refuse", "refuse" }
			timer.settle()
			helpers.assert_eq(timers(), 1)
			helpers.assert_eq(probes(), 1)
		end)
	end)

	for _, case in ipairs({
		{ "the script is paused", function(world) world.paused = true end },
		{ "the pause state cannot be read", function(world) world.paused = "throw" end },
		{ "the pause epoch changed", function(world) world.epoch = 9 end },
		{ "the warmup was stopped", function(world) world.timer_cancel = false; world.remote.stop_warmup() end },
		{ "another warmup started", function(world) world.timer_cancel = false; world.remote.warmup("m") end, 1 },
	}) do
		helpers.it("recovers nothing when it settles while " .. case[1], function()
			interrupted(nil, function(world, _, timers, probes)
				local _, timer = stage(world)
				timer.fire(true)
				case[2](world)
				timer.settle()
				helpers.assert_eq(timers(), 1)
				helpers.assert_eq(probes(), case[3] or 0)
			end)
		end)
	end

	helpers.it("keeps the intent when its settlement cannot be observed", function()
		for _, observe in ipairs({ false, "throw", "absent" }) do
			interrupted(nil, function(world, remote, timers, probes)
				local _, timer = stage(world)
				if observe == "absent" then require("core.events.timer_scheduler").onSettled = nil
				else world.timer_observe = observe end
				timer.fire(true)
				timer.settle()
				helpers.assert_eq(timers() + probes(), 1, tostring(observe))
				helpers.assert_eq(remote.is_ready(), false)
				helpers.assert_eq(timers(), 2, "the next readiness read stages again")
			end)
		end
	end)

	helpers.it("observes again after a refused observation", function()
		interrupted(nil, function(world, _, timers)
			local _, timer = stage(world)
			world.timer_observe = false
			timer.fire(true)
			world.timer_observe = true
			timer.fire(true)
			timer.settle()
			helpers.assert_eq(timers(), 2)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 4/ Refused Probes ===============
-- =========================================
-- =========================================

helpers.describe("remote warmup recovery: a resumed probe that cannot start", function()
	helpers.it("is staged again at once over a settled client", function()
		interrupted(nil, function(world, remote, timers, probes)
			world.clients.warmup.dispatch = false
			helpers.assert_eq(remote.resume_warmup(), true, "recovered by a stage")
			helpers.assert_eq(timers(), 1)
			world.clients.warmup.dispatch = true
			world.timers[1].fire()
			helpers.assert_eq(probes(), 2)
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq(remote.is_ready(), true)
		end)
	end)

	helpers.it("waits for a client that has not settled, once", function()
		interrupted(nil, function(world, remote, timers, probes)
			local client = world.clients.warmup
			client.dispatch, client.unsettled = false, true
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq(timers(), 0)
			local observer = client.observer
			client.observer = nil
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_nil(client.observer, "one wait at a time")
			helpers.assert_eq(probes(), 1)
			client.dispatch, client.unsettled = true, false
			observer()
			helpers.assert_eq(timers(), 1)
			observer()
			helpers.assert_eq(timers(), 1, "a wait ends once")
			world.timers[1].fire()
			helpers.assert_eq(probes(), 2)
		end)
	end)

	for _, observe in ipairs({ "refused", "raised", "absent" }) do
		helpers.it("stages at once when that wait is " .. observe, function()
			interrupted(nil, function(world, remote, timers)
				local client = world.clients.warmup
				client.dispatch, client.unsettled = false, true
				if observe == "absent" then client.onSettled = nil
				elseif observe == "raised" then client.observe_result = "throw"
				else client.observe_result = false end
				helpers.assert_eq(remote.resume_warmup(), true)
				helpers.assert_eq(timers(), 1)
				if client.observer then client.observer() end
				helpers.assert_eq(timers(), 1, "the refused wait is forgotten")
			end)
		end)
	end

	for _, case in ipairs({
		{ "the script is paused", function(world) world.paused = true end },
		{ "the pause state cannot be read", function(world) world.paused = "throw" end },
		{ "the pause epoch changed", function(world) world.epoch = 9 end },
		{ "the warmup was stopped", function(world) world.remote.stop_warmup() end },
		{ "the warmup was stopped over a refused client", function(world)
			world.clients.warmup.cancel_result = false
			world.remote.stop_warmup()
		end },
		{ "another warmup replaced it", function(world) world.remote.warmup("m") end },
	}) do
		helpers.it("recovers nothing when the client settles while " .. case[1], function()
			interrupted(nil, function(world, remote, timers)
				local client = world.clients.warmup
				client.dispatch, client.unsettled = false, true
				remote.resume_warmup()
				local observer = client.observer
				client.dispatch, client.unsettled = true, false
				case[2](world)
				observer()
				helpers.assert_eq(timers(), 0)
			end)
		end)
	end

	helpers.it("a warmup that raises or refuses without an answer is staged again", function()
		interrupted(nil, function(world, remote, timers)
			remote.warmup = function() error("warmup exploded") end
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq(world.logged("error", "Remote resumed warmup raised"), 1)
			helpers.assert_eq(timers(), 1)
		end)
		interrupted(nil, function(world, remote, timers)
			remote.warmup = function() return false end
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq(world.logged("error", ""), 0)
			helpers.assert_eq(timers(), 1)
		end)
	end)

	helpers.it("a warmup that answers after its refusal changes nothing", function()
		interrupted(nil, function(world, remote, timers)
			local answer
			remote.warmup = function(_, _, done) answer = done; return false end
			remote.resume_warmup()
			answer(true)
			answer(false)
			helpers.assert_eq(timers(), 1)
			remote.is_ready()
			world.timers[1].fire()
			helpers.assert_eq(timers(), 2, "the intent is still owed")
		end)
	end)

	helpers.it("a warmup refused without any timer reports that nothing was recovered", function()
		interrupted(nil, function(world, remote)
			world.clients.warmup.onSettled = nil
			world.after_modes = { "refuse", "refuse" }
			remote.warmup = function(_, _, done) world.epoch = 3; done(false); return true end
			helpers.assert_eq(remote.resume_warmup(), false)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 5/ Pending Keys =================
-- =========================================
-- =========================================

helpers.describe("remote warmup recovery: a resumed warmup still reading its key", function()
	helpers.it("keeps the intent until the probe leaves, without a second attempt", function()
		interrupted(PENDING, function(world, remote, timers, probes)
			local reads = #world.reads
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq(#world.reads, reads + 1)
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_eq(timers(), 0)
			helpers.assert_eq(#world.reads, reads + 1, "one attempt at a time")
			world.reads[#world.reads].done(true, "clear")
			helpers.assert_eq(probes(), 1)
			remote.is_ready()
			helpers.assert_eq(timers(), 0, "consumed once the probe left")
		end)
	end)

	helpers.it("stages again when the key cannot be read", function()
		interrupted(PENDING, function(world, remote, timers, probes)
			remote.resume_warmup()
			world.reads[#world.reads].done(false, nil, "locked")
			helpers.assert_eq(probes(), 0)
			helpers.assert_eq(timers(), 1)
		end)
	end)

	helpers.it("reports a waiter that refuses its cancellation, and settles it later", function()
		for _, outcome in ipairs({ "false", "throw", "no function" }) do
			interrupted(nil, function(world, remote)
				local result, cancels = false, 0
				local lease = { cancel = function()
					cancels = cancels + 1
					if result == "throw" then error("lease exploded") end
					return result
				end }
				local cancel = lease.cancel
				remote.resolve_active_entry = function() return lease end
				helpers.assert_eq(remote.warmup("m"), true)
				if outcome == "throw" then result = "throw" elseif outcome == "no function" then lease.cancel = "none" end
				helpers.assert_eq(remote.stop_warmup(), false)
				remote.set_active_entry_id("")
				helpers.assert_eq(world.logged("error", "Remote token-waiter cancellation failed during identity change"), 1)
				lease.cancel, result = cancel, true
				helpers.assert_eq(remote.stop_warmup(), true)
				local settled = cancels
				helpers.assert_eq(remote.stop_warmup(), true)
				helpers.assert_eq(cancels, settled, "a settled waiter is forgotten")
			end)
		end
	end)
end)

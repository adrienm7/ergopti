--- tests/unit/ai/engine/remote_api/test_remote_warmup_recovery.lua

--- ==============================================================================
--- MODULE: Remote Warmup Recovery (macOS)
--- DESCRIPTION:
--- Pins how an interrupted warmup comes back when a native timer or the HTTP
--- client has not settled, when the resumed probe cannot start, and while its
--- key is still being read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local interrupted, stage = Cases.interrupted, Cases.stage

local MODELS = '{"data":[]}'
local PENDING = "keychain:a"




-- =========================================
-- =========================================
-- ======= 1/ Unsettled Timers =============
-- =========================================
-- =========================================

helpers.describe("remote warmup recovery: a delivered timer that did not stop", function()
	helpers.it("probes only after it settles, with one successor for repeated deliveries", function()
		interrupted(nil, function(world, _, timers, probes)
			local _, timer = stage(world)
			timer.fire(true)
			timer.fire(true)
			helpers.assert_eq(#timer.handle.observers, 1, "observed once")
			helpers.assert_eq(timers(), 1)
			helpers.assert_eq(probes(), 0)
			timer.settle()
			helpers.assert_eq(timers(), 2)
			world.timers[2].fire()
			helpers.assert_eq(probes(), 1)
		end)
	end)

	helpers.it("has one successor when a new stage settles it", function()
		interrupted(nil, function(world, remote, timers, probes)
			local _, timer = stage(world)
			timer.fire(true)
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_eq(timers(), 2, "the settlement staged it; the stage that settled it adds none")
			remote.is_ready()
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
end)

helpers.describe("remote warmup recovery: a late settlement", function()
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
-- ======= 2/ Refused Probes ===============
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

	helpers.it("probes directly once, never in a loop, when no timer can be armed either", function()
		interrupted(nil, function(world, remote, timers, probes)
			world.clients.warmup.dispatch = false
			world.after_modes = { "refuse", "refuse", "refuse", "refuse" }
			remote.resume_warmup()
			helpers.assert_eq(probes(), 2)
			helpers.assert_eq(timers(), 0)
		end)
		interrupted(nil, function(world, _, timers, probes)
			local _, timer = stage(world)
			world.clients.warmup.dispatch = false
			world.after_modes = { "refuse", "refuse", "refuse", "refuse" }
			timer.fire()
			helpers.assert_eq(probes(), 2)
			helpers.assert_eq(timers(), 1)
		end)
	end)

	for _, case in ipairs({
		{ "a stage", {}, true }, { "a second stage", { "refuse" }, true },
		{ "a half-armed stage", { "partial" }, false }, { "a half-armed second stage", { "refuse", "partial" }, false },
		{ "a second refused probe", { "refuse", "refuse", "refuse", "refuse" }, false },
	}) do
		helpers.it("answers " .. tostring(case[3]) .. " when all it left is " .. case[1], function()
			interrupted(nil, function(world, remote)
				world.clients.warmup.dispatch = false
				world.clients.warmup.onSettled = nil
				world.after_modes = { table.unpack(case[2]) }
				helpers.assert_eq(remote.resume_warmup(), case[3])
			end)
		end)
	end
end)

helpers.describe("remote warmup recovery: a client that has not settled", function()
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
end)

helpers.describe("remote warmup recovery: a resumed warmup that raises or refuses", function()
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
-- ======= 3/ Pending Keys =================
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

--- tests/unit/ai/engine/remote_api/test_remote_warmup_stage.lua

--- ==============================================================================
--- MODULE: Remote Warmup Staged Resume (macOS)
--- DESCRIPTION:
--- A pause that interrupted a warmup keeps its intent. Pins the timer that
--- brings it back while the script is still paused, the retry when that timer
--- cannot be armed, and what makes a late delivery obsolete.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local interrupted, stage = Cases.interrupted, Cases.stage

local MODELS = '{"data":[]}'
local STAGE_DELAY = 0.05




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

	helpers.it("reads an absent script control as a running script at its first epoch", function()
		interrupted(nil, function(world, _, _, probes)
			world.control.get_pause_epoch = nil
			local _, timer = stage(world)
			package.loaded["shortcuts.engine.script_control"] = nil
			timer.fire()
			helpers.assert_eq(probes(), 1)
		end)
		interrupted(nil, function(world, _, _, probes)
			local _, timer = stage(world)
			world.control.get_pause_epoch = nil
			timer.fire()
			helpers.assert_eq(probes(), 1)
		end)
	end)
end)

helpers.describe("remote warmup recovery: a stage delivered over another state", function()
	helpers.it("refuses to resume while the pause state cannot be read", function()
		for _, state in ipairs({ { "throw", 0 }, { false, "throw" } }) do
			interrupted(nil, function(world, remote, timers, probes)
				world.paused, world.epoch = state[1], state[2]
				helpers.assert_eq(remote.resume_warmup(), false)
				helpers.assert_eq(timers() + probes(), 0)
			end)
		end
	end)

	helpers.it("a second pause makes a stage it could not cancel obsolete", function()
		interrupted(nil, function(world, remote, timers, probes)
			local _, timer = stage(world)
			world.timer_cancel = false
			helpers.assert_eq(remote.pause_warmup(), false)
			timer.fire()
			helpers.assert_eq(timers() + probes(), 1)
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
				-- The pause ends during the attempts: only a new resume may probe
				local scheduler = require("core.events.timer_scheduler")
				local after = scheduler.after
				scheduler.after = function(...) world.paused = false; return after(...) end
				timer.fire()
				helpers.assert_eq(timers(), 1)
				helpers.assert_eq(probes(), 0)
				helpers.assert_eq(world.logged("error", "Remote warmup resume staging failed: false."), 2)
			end)
		end)
	end
end)

helpers.describe("remote warmup recovery: a stage made obsolete", function()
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
				local warmups = 0
				remote.warmup = function() warmups = warmups + 1; return false end
				scheduler.after = function(...)
					if change == "epoch" then world.epoch = 5
					elseif change == "paused" then world.paused = true
					else world.paused = "throw" end
					return after(...)
				end
				helpers.assert_eq(remote.is_ready(), false)
				helpers.assert_eq(timers() + probes() + warmups, 0, change)
			end)
		end
	end)
end)

helpers.describe("remote warmup recovery: timers armed by half", function()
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

	helpers.it("a half-armed timer is not replaced in the same attempt, even once it can stop", function()
		interrupted(nil, function(world, remote, timers, probes)
			world.after_modes = { "partial" }
			helpers.assert_eq(remote.is_ready(), false)
			helpers.assert_eq(timers() + probes(), 1)
		end)
	end)

	helpers.it("an answer without a timer handle is a refusal", function()
		interrupted(nil, function(world, remote, timers)
			world.after_modes = { "hollow" }
			helpers.assert_eq(stage(world), false)
			helpers.assert_eq(world.logged("error", "Remote warmup resume staging failed"), 1)
			remote.is_ready()
			helpers.assert_eq(timers(), 1)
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

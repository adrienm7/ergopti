--- tests/unit/ai/engine/remote_api/test_remote_spent_stages.lua

--- ==============================================================================
--- MODULE: Remote Warmup, Stages That Are Over (macOS)
--- DESCRIPTION:
--- A resume staged on a timer is over once the timer was canceled, settled or
--- delivered: a late delivery probes nothing, a late settlement stages nothing
--- for a newer intent, and it never makes the backend forget the stage that
--- replaced it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local interrupted, stage = Cases.interrupted, Cases.stage




-- ===========================================
-- ===========================================
-- ======= 1/ Late Deliveries ================
-- ===========================================
-- ===========================================

helpers.describe("remote stage: a late delivery of one that is over", function()
	for _, case in ipairs({
		{ "canceled by a resume that then could not read the pause state", function(world, _)
			world.paused = "throw"
			helpers.assert_eq(world.remote.resume_warmup(), false)
			world.paused = false
		end },
		{ "settled during a pause", function(world, timer)
			timer.fire(true)
			world.paused = true
			timer.settle()
			world.paused = false
		end },
		{ "settled unobserved, then dropped by a resume", function(world, timer)
			world.timer_observe = false
			timer.fire(true)
			timer.settle()
			world.paused = "throw"
			helpers.assert_eq(world.remote.resume_warmup(), false)
			world.paused = false
		end },
		{ "delivered under another pause epoch", function(world, timer)
			world.epoch = 1
			timer.fire()
			world.epoch = 0
		end },
	}) do
		helpers.it("probes nothing once " .. case[1], function()
			interrupted(nil, function(world, remote, timers, probes)
				local _, timer = stage(world)
				case[2](world, timer)
				timer.fire()
				helpers.assert_eq({ timers(), probes() }, { 1, 0 })
				remote.is_ready()
				helpers.assert_eq(timers(), 2, "the warmup is still owed, to a new stage")
			end)
		end)
	end
end)




-- ===========================================
-- ===========================================
-- ======= 2/ Late Settlements ===============
-- ===========================================
-- ===========================================

helpers.describe("remote stage: a late settlement", function()
	helpers.it("stages nothing for the warmup of an entry chosen since", function()
		interrupted(nil, function(world, remote, timers)
			local _, timer = stage(world)
			timer.fire(true)
			world.timer_cancel = false
			remote.set_active_entry_id("")
			remote.set_active_entry_id("a")
			helpers.assert_eq(remote.warmup("m"), true)
			helpers.assert_eq(remote.pause_warmup(), false, "the old timer still runs")
			timer.settle()
			helpers.assert_eq(timers(), 1)
		end)
	end)

	helpers.it("stages nothing when a caller resumes while the entry is changing", function()
		interrupted("keychain:a", function(world, remote, timers)
			local _, timer = stage(world)
			timer.fire(true)
			local resumed
			remote.resolve_active_entry(function() resumed = remote.resume_warmup() end)
			remote.set_active_entry_id("")
			helpers.assert_eq(resumed, false)
			helpers.assert_eq(timers(), 1)
		end)
	end)

	helpers.it("leaves the stage that replaced its timer in place", function()
		interrupted(nil, function(world, remote, timers, probes)
			world.after_modes = { "partial", "partial" }
			remote.is_ready()
			-- Settling the first half-armed timer leaves a second one, then a full stage
			remote.is_ready()
			helpers.assert_eq(timers(), 3)
			world.timers[2].settle()
			helpers.assert_eq(timers(), 3, "the standing stage is still known")
			world.timers[3].fire()
			helpers.assert_eq(probes(), 1)
		end)
	end)
end)




-- ===========================================
-- ===========================================
-- ======= 3/ One Stage At A Time ============
-- ===========================================
-- ===========================================

--- While the first warmup ping is being refused, a second resume arrives under
--- a pause and leaves a stage behind; the failed ping's recovery then meets it.
--- @param world table
--- @param mode string|nil How that stage's timer is armed.
local function refuse_ping_over_stage(world, mode)
	local client = world.clients.warmup
	local get = client.get
	client.onSettled = nil
	client.get = function()
		client.get = get
		world.paused = true
		world.after_modes = { mode }
		world.remote.resume_warmup()
		world.paused = false
		return false
	end
end

helpers.describe("remote stage: a recovery that finds one already standing", function()
	helpers.it("reports the resume carried by an armed stage", function()
		interrupted(nil, function(world, remote, timers, probes)
			refuse_ping_over_stage(world, nil)
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq({ timers(), probes() }, { 1, 0 })
		end)
	end)

	helpers.it("reports the resume carried by the successor a cancellation armed", function()
		interrupted(nil, function(world, remote, timers, probes)
			refuse_ping_over_stage(world, "partial")
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq({ timers(), probes() }, { 2, 0 }, "the half-armed timer, then one successor")
		end)
	end)

	for _, mode in ipairs({ "refuse", "throw" }) do
		helpers.it("adds no stage beside a half-armed one when the next timer answers " .. mode, function()
			interrupted(nil, function(world, remote, timers, probes)
				world.after_modes = { "partial", "partial", mode }
				remote.is_ready()
				remote.is_ready()
				helpers.assert_eq({ timers(), probes() }, { 2, 0 })
			end)
		end)
	end
end)

return true

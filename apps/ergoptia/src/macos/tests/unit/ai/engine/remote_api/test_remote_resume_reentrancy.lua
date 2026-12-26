--- tests/unit/ai/engine/remote_api/test_remote_resume_reentrancy.lua

--- ==============================================================================
--- MODULE: Remote Warmup Resume, Re-entrant Deliveries (macOS)
--- DESCRIPTION:
--- A port may call back into the backend while a resume is still on the stack:
--- a second resume during the dispatch, a settlement during a cancellation, a
--- client wait answered before it is registered. The resume then keeps one
--- attempt, one timer, and reports truthfully whether its intent is carried.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local interrupted, stage = Cases.interrupted, Cases.stage

--- The first warmup ping is not sent; while the client is being asked, a second
--- resume arrives under a pause and leaves a half-armed timer behind.
--- @param world table
--- @param remote table
--- @param then_do function Arranges what the failed ping's recovery meets.
local function stage_during_first_ping(world, remote, then_do)
	local client = world.clients.warmup
	local get = client.get
	client.get = function()
		client.get = get
		world.paused = true
		world.after_modes = { "partial" }
		helpers.assert_eq(remote.resume_warmup(), false, "a half-armed stage is not a resume")
		world.paused = false
		then_do(client)
		return false
	end
end





-- ===========================================
-- ===========================================
-- ======= 1/ A Stage Already Standing =======
-- ===========================================
-- ===========================================

helpers.describe("remote resume re-entry: a timer that will not stop", function()
	helpers.it("is never doubled by a later readiness read", function()
		interrupted(nil, function(world, remote, timers, probes)
			world.after_modes = { "partial" }
			world.timer_cancel = false
			remote.is_ready()
			remote.is_ready()
			helpers.assert_eq(timers() + probes(), 1)
		end)
	end)

	helpers.it("makes the resume that could not replace it report failure", function()
		interrupted(nil, function(world, remote, timers)
			world.clients.warmup.onSettled = nil
			stage_during_first_ping(world, remote, function() world.timer_cancel = false end)
			helpers.assert_eq(remote.resume_warmup(), false)
			helpers.assert_eq(timers(), 1)
		end)
	end)
end)

helpers.describe("remote resume re-entry: a cancellation that resumes by itself", function()
	helpers.it("arms no second timer once the settlement already probed", function()
		interrupted(nil, function(world, remote, timers, probes)
			local _, timer = stage(world)
			timer.fire(true)
			world.after_modes = { "refuse", "refuse" }
			remote.is_ready()
			helpers.assert_eq(probes(), 1)
			helpers.assert_eq(timers(), 1, "nothing is owed, so nothing is staged")
		end)
	end)

	helpers.it("reports the resume carried when the settlement probed", function()
		interrupted(nil, function(world, remote, timers, probes)
			world.clients.warmup.onSettled = nil
			stage_during_first_ping(world, remote, function() world.after_modes = { "refuse", "refuse" } end)
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq(probes(), 1, "the settlement's probe")
			helpers.assert_eq(timers(), 1)
		end)
	end)

	helpers.it("starts no second attempt while the one it started reads its key", function()
		interrupted(nil, function(world, remote, _, probes)
			world.clients.warmup.onSettled = nil
			stage_during_first_ping(world, remote, function()
				world.after_modes = { "refuse", "refuse", "refuse", "refuse" }
				remote.get_active_entry().token = "keychain:a"
			end)
			helpers.assert_eq(remote.resume_warmup(), true, "the pending attempt carries the intent")
			helpers.assert_eq(#world.reads, 1)
			helpers.assert_eq(world.reads[1].cancels, 0)
			world.reads[1].done(true, "clear")
			helpers.assert_eq(probes(), 1)
		end)
	end)
end)




-- ===========================================
-- ===========================================
-- ======= 2/ Client Waits ===================
-- ===========================================
-- ===========================================

--- A client that answers its first wait before refusing its registration.
--- @param client table
--- @param before function Runs ahead of the early answer.
local function answer_then_refuse(client, before)
	local waits = 0
	client.onSettled = function(observer)
		waits = waits + 1
		if waits > 1 then client.observer = observer; return true end
		before()
		observer()
		return false
	end
end

helpers.describe("remote resume re-entry: a client wait answered before it is refused", function()
	helpers.it("leaves the newer wait in charge", function()
		interrupted(nil, function(world, remote, timers)
			local client = world.clients.warmup
			client.dispatch = false
			world.after_modes = { "refuse", "refuse" }
			answer_then_refuse(client, function() end)
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq(timers(), 0, "no stage beside the newer wait")
		end)
	end)

	helpers.it("leaves the pending key read in charge", function()
		interrupted(nil, function(world, remote, timers)
			local client = world.clients.warmup
			client.dispatch = false
			world.after_modes = { "refuse", "refuse" }
			answer_then_refuse(client, function() remote.get_active_entry().token = "keychain:a" end)
			helpers.assert_eq(remote.resume_warmup(), true)
			helpers.assert_eq(#world.reads, 1)
			helpers.assert_eq(timers(), 0, "no stage beside the key read")
		end)
	end)

	helpers.it("stages nothing when a settlement arrives during the newer wait", function()
		interrupted(nil, function(world, remote, timers)
			local client = world.clients.warmup
			stage_during_first_ping(world, remote, function() client.unsettled = true end)
			helpers.assert_eq(remote.resume_warmup(), true)
			world.timers[1].settle()
			helpers.assert_eq(timers(), 1, "only the half-armed timer")
		end)
	end)

	helpers.it("ignores a second delivery of a wait already answered", function()
		interrupted(nil, function(world, remote, timers, probes)
			local client = world.clients.warmup
			client.dispatch, client.unsettled = false, true
			remote.resume_warmup()
			local observer = client.observer
			client.dispatch, client.unsettled = true, false
			world.paused = true
			observer()
			world.paused = false
			observer()
			helpers.assert_eq(timers(), 0)
			helpers.assert_eq(probes(), 1)
		end)
	end)
end)




-- ===========================================
-- ===========================================
-- ======= 3/ Pause and Replacement ==========
-- ===========================================
-- ===========================================

helpers.describe("remote resume: a key read a pause or a warmup takes over", function()
	helpers.it("is recovered by the readiness read after a second pause", function()
		interrupted("keychain:a", function(world, remote, timers)
			remote.resume_warmup()
			helpers.assert_eq(remote.pause_warmup(), true)
			remote.is_ready()
			helpers.assert_eq(timers(), 1, "the intent is staged again")
		end)
	end)

	helpers.it("still reports to the warmup that replaced it", function()
		interrupted("keychain:a", function(world, remote)
			remote.resume_warmup()
			local done, calls = Cases.recorder()
			helpers.assert_eq(remote.warmup("m", nil, done), true)
			world.reads[#world.reads].done(true, "clear")
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(calls[1][1], true)
		end)
	end)

	helpers.it("needs no report of its own from the replacing warmup", function()
		interrupted("keychain:a", function(world, remote, _, probes)
			remote.resume_warmup()
			helpers.assert_eq(remote.warmup("m"), true)
			world.reads[#world.reads].done(true, "clear")
			helpers.assert_eq(probes(), 1)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)
end)

helpers.describe("remote resume: what a failed stage reports", function()
	helpers.it("names the error the scheduler raised", function()
		interrupted(nil, function(world)
			world.after_modes = { "throw" }
			stage(world)
			helpers.assert_eq(world.logged("error", "timer acquisition exploded"), 1)
		end)
	end)

	helpers.it("stages again when the pause epoch cannot be read at delivery", function()
		interrupted(nil, function(world, _, timers, probes)
			local _, timer = stage(world)
			world.epoch = "throw"
			timer.fire()
			helpers.assert_eq(timers(), 2)
			helpers.assert_eq(probes(), 0)
		end)
	end)
end)

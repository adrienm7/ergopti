--- tests/unit/keyboard/engine/regeneration/test_layout_live_rules.lua

--- ==============================================================================
--- MODULE: Layout Change Over Live Rules Tests
--- DESCRIPTION:
--- Pins the layout change that finds Ergopti's rules in force. They are built
--- again once, the shortcuts follow only when the new rules are live, a failure
--- stops the rules of the old layout, and an answer that comes twice or too late
--- changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local acknowledge = Fixture.acknowledge
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local change_and_settle = Fixture.change_and_settle
local layout_timers = Fixture.layout_timers
local recorder = Fixture.recorder
local replays_when_settled = Fixture.replays_when_settled
local watch_rebinds = Fixture.watch_rebinds
local with_remap = Fixture.with_remap





-- =============================
-- =============================
-- ======= 1/ Live Rules =======
-- =============================
-- =============================

--- Replaces the coordinator's own regeneration for one scenario.
--- @param body function Receives (calls, ports, seen, remap).
local function with_active(body)
	with_remap(nil, function(remap, calls, ports)
		local seen = watch_rebinds(ports)
		activate(remap, calls)
		body(calls, ports, seen, remap)
	end)
end

helpers.describe("a layout change over live rules", function()
	helpers.it("rebinds only when an activation already carried that layout", function()
		with_remap(nil, function(remap, calls, ports)
			local seen = watch_rebinds(ports)
			calls.change_layout("layout-b")
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(seen.rebinds, 0)
			acknowledge(calls)
			assert_answered(answers, true, "resumed")
			for _ = 1, 3 do calls.fire_next_async_timer() end
			helpers.assert_eq(#calls.builds, 1, "one layout change, one build")
			helpers.assert_eq(seen.rebinds, 1)
			helpers.assert_eq(calls.log_count("debug", "already deployed by the layout-fenced activation"), 1)
			change_and_settle(calls, "layout-c")
			helpers.assert_eq(#calls.builds, 2, "the next change is built")
		end)
	end)

	helpers.it("retries when the generation is gone before the build", function()
		for label, later in pairs({
			["status lost"] = function() error("status lost") end,
			["no snapshot"] = function() return "active", nil end,
			["no token"] = function() return "active", { activation_blocked = false } end,
			["stopping"] = function(token) return "stopping", { token = token, activation_blocked = false } end,
		}) do
			with_active(function(calls, ports)
				local status, reads = ports.lease.status, 0
				ports.lease.status = function()
					reads = reads + 1
					if reads > calls.reads_allowed then return later(calls.status_token) end
					return status()
				end
				calls.reads_allowed = math.huge
				calls.change_layout("layout-b")
				reads, calls.reads_allowed = 0, 1
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(#calls.builds, 1, label)
				helpers.assert_eq(calls.log_count("error", "lost its exact ACTIVE generation before build"), 1, label)
				helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (active-generation-unavailable)"), 1, label)
			end)
		end
	end)
end)

helpers.describe("the regeneration a layout change asks for", function()
	helpers.it("acts on each answer of the regeneration", function()
		for label, case in pairs({
			["done"] = { answer = { true, "resumed" }, rebinds = 1 },
			["done, paused"] = { answer = { true, "ready-paused-by-user-intent" }, rebinds = 0 },
			["later"] = { answer = { false, "pause-intent-pending" }, rebinds = 0, replays = 1 },
			["disable running"] = { answer = { false, "disable-in-progress" }, rebinds = 0, replays = 1 },
			["switch moving"] = { answer = { false, "enabled-transition-in-progress" }, rebinds = 0, replays = 1 },
			["lease moving"] = { answer = { false, "lease-transition-in-progress" }, rebinds = 0, replays = 1 },
			["failed"] = { answer = { false, "deploy-failed" }, rebinds = 0, fences = 1, retry = "regeneration-failed:deploy-failed",
				logged = "Settled Layout-change Karabiner regeneration failed: deploy-failed" },
			["refused"] = { returns = false, rebinds = 0, fences = 1, retry = "regeneration-failed:regeneration-request-rejected",
				logged = "regeneration failed: regeneration-request-rejected" },
			["raised"] = { raises = true, rebinds = 0, fences = 1, retry = "regeneration-raised", logged = "Karabiner regeneration raised" },
		}) do
			with_active(function(calls, ports, seen, remap)
				local fences = {}
				ports.lease.stop_exact = function(token, reason) fences[#fences + 1] = { token, reason }; return true end
				remap.regenerate = function(on_done)
					if case.raises then error("no generator") end
					if case.answer then on_done(case.answer[1], case.answer[2]) end
					return case.returns ~= false
				end
				change_and_settle(calls)
				helpers.assert_eq(seen.rebinds, case.rebinds, label .. ": rebinds")
				helpers.assert_eq(#fences, case.fences or 0, label .. ": fences")
				if case.fences then helpers.assert_eq(fences[1], { calls.status_token, "layout_refresh_failed" }, label) end
				helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (" .. tostring(case.retry) .. ")"), case.retry and 1 or 0, label)
				if case.logged then helpers.assert_eq(calls.log_count("error", case.logged), 1, label) end
				if case.raises then helpers.assert_eq(calls.log_count("warn", "regeneration-raised:"), 1, label) end
				helpers.assert_eq(calls.log_count("info", "Deferred Layout-change layout refresh"), case.replays or 0, label)
				if not case.retry then helpers.assert_eq(replays_when_settled(calls), case.replays or 0, label) end
			end)
		end
	end)

	helpers.it("ignores a second answer, and one that comes too late", function()
		with_active(function(calls, _, seen, remap)
			local answer = nil
			remap.regenerate = function(on_done) answer = on_done; return true end
			change_and_settle(calls)
			helpers.assert_eq(seen.rebinds, 0, "nothing is rebound before the rules are live")
			answer(true, "resumed")
			helpers.assert_eq(calls.log_count("warn"), 0)
			answer(false, "worker-lost")
			helpers.assert_eq(seen.rebinds, 1)
			helpers.assert_eq(calls.log_count("warn", "Duplicate settled Layout-change regeneration callback"), 1)
			helpers.assert_eq(#calls.stop_exact_tokens, 0)

			change_and_settle(calls, "layout-c")
			calls.change_layout("layout-d")
			answer(false, "worker-lost")
			helpers.assert_eq(#calls.stop_exact_tokens, 0, "the newer change owns what follows")
			helpers.assert_eq(#layout_timers(calls), 1)
			layout_timers(calls)[1]:fire()
			remap.revoke("reload")
			calls.stop_exact_tokens = {}
			answer(false, "worker-lost")
			helpers.assert_eq(#calls.stop_exact_tokens, 0, "a torn down bridge fences nothing more")
			helpers.assert_eq(seen.rebinds, 1)
		end)
	end)
end)

helpers.describe("a layout change its lease woke up before the regeneration answered", function()
	--- Asks for a regeneration, then lets the lease replay the same event.
	--- @param calls table Observations of the scenario.
	local function settle_and_replay(calls)
		layout_timers(calls)[1]:fire()
		calls.phase_listener("active", calls.status_token)
		helpers.assert_eq(#layout_timers(calls), 1, "the event was not answered yet, so it is replayed")
	end

	helpers.it("is over with one answer, however often it was replayed", function()
		with_active(function(calls, _, seen, remap)
			local asked = {}
			remap.regenerate = function(on_done) asked[#asked + 1] = on_done; return true end
			calls.change_layout("layout-b")
			settle_and_replay(calls)
			asked[1](true, "resumed")
			helpers.assert_eq(seen.rebinds, 1)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(#asked, 1, "the replay has nothing left to do")
		end)
	end)

	helpers.it("counts its failures in one budget and stops its last timer", function()
		with_active(function(calls, ports, seen, remap)
			local answer = nil
			ports.lease.stop_exact = function() return true end
			remap.regenerate = function(on_done) answer = on_done; return true end
			calls.change_layout("layout-b")
			for attempt = 1, 3 do
				settle_and_replay(calls)
				answer(false, "deploy-failed")
				helpers.assert_eq(calls.log_count("warn", "retry " .. attempt .. "/3"), 1)
			end
			settle_and_replay(calls)
			answer(false, "deploy-failed")
			helpers.assert_eq(calls.log_count("error", "exhausted after 3 retry attempt(s)"), 1)
			helpers.assert_eq(#layout_timers(calls), 0)
			helpers.assert_eq(seen.rebinds, 0)
		end)
	end)
end)

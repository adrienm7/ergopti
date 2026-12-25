--- tests/unit/ai/engine/remote/late/test_remote_late_warmup_pause.lua

--- ==============================================================================
--- MODULE: Remote API Warmup Pause, Resume And Stop
--- DESCRIPTION:
--- A pause must stop the warmup's network work and bring back exactly the
--- warmup it stopped. These tests pin which work a pause retains, what each
--- unsettled owner answers, and how a resume restarts the ping.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.active

local STORED = Fixture.KEYCHAIN_PREFIX .. "e1"

--- Hands the warmup a token lease whose cancellation the test decides.
--- @return table lease { cancel_result }
local function hold_lease(w)
	local lease = { cancel_result = false }
	lease.cancel = function() return lease.cancel_result end
	local resolve = w.api.resolve_active_entry
	w.api.resolve_active_entry = function() return lease end
	w.api.warmup("m")
	w.api.resolve_active_entry = resolve
	return lease
end

--- Arms the timer of a resume staged while the script is still paused.
local function stage_resume(w)
	w.api.warmup("m")
	w.api.pause_warmup()
	w.paused = true
	helpers.assert_eq(w.api.resume_warmup(), true)
	helpers.assert_eq(#w.timers, 1, "a resume during a pause waits on a timer")
end

helpers.describe("remote warmup: stop and pause", function()

	helpers.it("a stop fences the ping in flight and leaves nothing to resume", function()
		local w = world_of()
		w.api.warmup("m")
		local cancels, checks = w.clients.warmup.cancels, w.clients.check.cancels
		helpers.assert_eq(w.api.stop_warmup(), true)
		helpers.assert_eq(w.clients.warmup.cancels, cancels + 1)
		helpers.assert_eq(w.clients.check.cancels, checks, "a stop leaves the availability check alone")
		helpers.assert_eq(w.logged("debug", "Remote warmup stopped (generation "), 1)
		helpers.assert_eq(w.logged("error", ""), 0)
		w.sent[1].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), false)
		w.api.pause_warmup()
		w.api.resume_warmup()
		w.fire_timers()
		helpers.assert_eq(#w.sent, 1)
	end)

	helpers.it("a stop between a pause and its resume cancels the resume", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.pause_warmup()
		w.api.stop_warmup()
		helpers.assert_eq(w.api.resume_warmup(), true)
		w.fire_timers()
		w.api.is_ready()
		w.fire_timers()
		helpers.assert_eq(#w.sent, 1)
	end)

	helpers.it("a stop outlives a request the HTTP client still counts as active", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.stop_warmup()
		w.clients.warmup.active = true
		Fixture.assert_nothing_to_resume(w)
	end)

	helpers.it("a stop leaves nothing for the readiness check to restart", function()
		for _, order in ipairs({ { "pause_warmup", "stop_warmup" }, { "stop_warmup", "pause_warmup" } }) do
			local w = world_of()
			w.api.warmup("m")
			w.clients.warmup.active = order[1] == "stop_warmup"
			for _, action in ipairs(order) do w.api[action]() end
			w.api.is_ready()
			helpers.assert_eq(#w.timers, 0, order[1] .. " then " .. order[2])
		end
	end)

	helpers.it("keeps the state of a stop and of a cancelled inference to itself", function()
		local w = world_of()
		Fixture.assert_no_new_global(function()
			w.api.warmup("m")
			helpers.assert_eq(w.api.stop_warmup(), true)
			w.api.pause_warmup()
			w.clients.infer.cancel_result, w.clients.infer.cancel_detail = false, "pending"
			helpers.assert_eq(w.api.cancel_streaming(), true)
		end)
	end)

	helpers.it("two pauses of an answered warmup bring nothing back", function()
		local w = world_of()
		w.api.warmup("m")
		w.sent[1].answer(Fixture.models_answer("a"))
		Fixture.assert_nothing_to_resume(w)
		Fixture.assert_nothing_to_resume(w)
	end)
end)

helpers.describe("remote warmup: stop and pause (part 2)", function()

	helpers.it("a key read it settles tells its waiter nothing", function()
		for _, action in ipairs({ "stop_warmup", "pause_warmup", "resume_warmup" }) do
			local w = world_of(Fixture.entry({ token = STORED }))
			local calls, on_resolved = Fixture.recorder()
			w.api.resolve_active_entry(on_resolved)
			helpers.assert_eq(w.api[action](), true)
			helpers.assert_eq(w.reads[1].cancels, 1, action)
			helpers.assert_eq(#calls, 0, action)
		end
	end)

	helpers.it("answers false while the HTTP client refuses its cancellation", function()
		for _, action in ipairs({ "stop_warmup", "pause_warmup" }) do
			local w = world_of()
			w.api.warmup("m")
			w.clients.warmup.cancel_result = false
			helpers.assert_eq(w.api[action](), false, action)
			w.assert_logged("error", "Remote warmup cancellation failed: false.")
			helpers.assert_eq(w.logged("debug", "Remote warmup stopped"), 0)
			w.clients.warmup.cancel_result, w.clients.warmup.cancel_raise = true, "native gone"
			helpers.assert_eq(w.api[action](), false, action)
			helpers.assert_eq(w.logged("error", "Remote warmup cancellation failed: native gone"), 1)
		end
	end)

	helpers.it("answers false while a key read refuses its cancellation", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		w.api.warmup("m")
		w.reads[1].cancel_result = false
		helpers.assert_eq(w.api.stop_warmup(), false)
		w.reads[1].cancel_result = true
		helpers.assert_eq(w.api.stop_warmup(), true)
	end)

	helpers.it("answers false while the warmup's token lease refuses its cancellation", function()
		local w = world_of()
		local lease = hold_lease(w)
		helpers.assert_eq(w.api.stop_warmup(), false)
		lease.cancel_result = true
		helpers.assert_eq(w.api.stop_warmup(), true)
	end)

	helpers.it("answers false while the staged resume timer refuses its cancellation", function()
		local w = world_of()
		stage_resume(w)
		w.refuse_timer_cancel = true
		helpers.assert_eq(w.api.stop_warmup(), false)
		w.refuse_timer_cancel = false
		helpers.assert_eq(w.api.stop_warmup(), true)
		w.paused = false
		helpers.assert_eq(w.fire_timers(), 0, "the staged timer is cancelled")
	end)

	helpers.it("a pause cancels the availability check and tells its caller", function()
		local w = world_of()
		local cancelled, on_cancelled = Fixture.recorder()
		w.api.check_availability(nil, nil, nil, on_cancelled)
		local before = w.clients.check.cancels
		helpers.assert_eq(w.api.pause_warmup(), true)
		helpers.assert_eq(w.clients.check.cancels, before + 1)
		helpers.assert_eq(#cancelled, 1)
		helpers.assert_eq(cancelled[1][1], "paused")
	end)
end)

helpers.describe("remote warmup: stop and pause (part 3)", function()

	helpers.it("a check the pause could not cancel blocks the pause, the resume and the next check", function()
		local w = world_of()
		w.api.check_availability(nil)
		w.clients.check.cancel_result = false
		helpers.assert_eq(w.api.pause_warmup(), false)
		w.assert_logged("error", "Remote availability cancellation failed: false.")
		helpers.assert_eq(w.api.resume_warmup(), false)
		helpers.assert_eq(w.api.check_availability(nil), false)
		helpers.assert_eq(#w.sent, 1, "no check may overlap the one still running")
		w.clients.check.cancel_result, w.clients.check.cancel_raise = true, "native gone"
		helpers.assert_eq(w.api.resume_warmup(), false)
		w.clients.check.cancel_raise = nil
		helpers.assert_eq(w.api.resume_warmup(), true)
		local settled = w.clients.check.cancels
		helpers.assert_eq(w.api.check_availability(nil), true)
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(w.clients.check.cancels, settled, "a settled cancellation is not repeated")
	end)
end)

helpers.describe("remote warmup: resume", function()

	helpers.it("restarts the ping a pause stopped, with the same model and profile", function()
		local w = world_of()
		local profile = { id = "p" }
		w.api.warmup("the-model", profile)
		helpers.assert_eq(w.api.pause_warmup(), true)
		local warmup, asked = w.api.warmup, {}
		w.api.warmup = function(model, given, on_acquired)
			asked[#asked + 1] = { model = model, profile = given }
			return warmup(model, given, on_acquired)
		end
		helpers.assert_eq(w.api.resume_warmup(), true)
		helpers.assert_eq(#asked, 1)
		helpers.assert_eq(asked[1].model, "the-model")
		helpers.assert_eq(asked[1].profile, profile)
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(#w.timers, 0, "outside a pause the resume is immediate")
		w.sent[2].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), true)
		helpers.assert_eq(w.api.resume_warmup(), true)
		helpers.assert_eq(#w.sent, 2, "a resume happens once")
	end)

	helpers.it("keeps the retained warmup through a second pause", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.pause_warmup()
		w.api.pause_warmup()
		w.api.resume_warmup()
		helpers.assert_eq(#w.sent, 2)
	end)

	helpers.it("retains a warmup still reading its key, or only holding its lease", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		w.api.warmup("m")
		w.api.pause_warmup()
		w.api.resume_warmup()
		helpers.assert_eq(#w.reads, 2)

		local held = world_of()
		local lease = hold_lease(held)
		held.api.pause_warmup()
		lease.cancel_result = true
		held.api.resume_warmup()
		helpers.assert_eq(#held.sent, 1)
	end)

	helpers.it("retains a request the HTTP client still counts as active", function()
		local cases = {
			{ is_active = function() return true end, pings = 1 },
			{ is_active = function() return false end, pings = 0 },
			{ is_active = function() return "yes" end, pings = 0 },
			{ is_active = function() error("no state") end, pings = 0 },
			{ is_active = nil, pings = 0 },
		}
		for index = 1, #cases do
			local w = world_of()
			-- Selecting an entry counts as a stop: a refused warmup lifts it
			w.clients.warmup.accept = false
			w.api.warmup("m")
			w.clients.warmup.accept = true
			local refused = #w.sent
			w.clients.warmup.isActive = cases[index].is_active
			w.api.pause_warmup()
			w.api.resume_warmup()
			w.fire_timers()
			helpers.assert_eq(#w.sent - refused, cases[index].pings, "case " .. index)
		end
	end)
end)

helpers.describe("remote warmup: resume (part 2)", function()

	helpers.it("waits for every owner the pause left unsettled", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		w.api.warmup("m")
		w.api.pause_warmup()

		w.clients.warmup.cancel_result = false
		helpers.assert_eq(w.api.resume_warmup(), false)
		w.assert_logged("error", "Remote warmup resume is waiting for prior cancellation: false.")
		w.clients.warmup.cancel_result, w.clients.warmup.cancel_raise = true, "native gone"
		helpers.assert_eq(w.api.resume_warmup(), false)
		w.clients.warmup.cancel_raise = nil

		-- A key read another caller started
		w.api.resolve_active_entry(function() end)
		w.reads[#w.reads].cancel_result = false
		helpers.assert_eq(w.api.resume_warmup(), false)
		helpers.assert_eq(#w.sent, 0)
		w.reads[#w.reads].cancel_result = true
		helpers.assert_eq(w.api.resume_warmup(), true)
	end)

	helpers.it("waits for a token lease and a staged timer that refuse their cancellation", function()
		local w = world_of()
		local lease = hold_lease(w)
		w.api.pause_warmup()
		helpers.assert_eq(w.api.resume_warmup(), false)
		lease.cancel_result = true
		helpers.assert_eq(w.api.resume_warmup(), true)
		helpers.assert_eq(#w.sent, 1)

		local staged = world_of()
		stage_resume(staged)
		staged.refuse_timer_cancel = true
		staged.paused = false
		helpers.assert_eq(staged.api.resume_warmup(), false)
		helpers.assert_eq(#staged.sent, 1)
	end)

	helpers.it("answers false while the pause state is unreadable, and keeps the intent", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.pause_warmup()
		w.paused = "unknown"
		helpers.assert_eq(w.api.resume_warmup(), false)
		helpers.assert_eq(#w.sent, 1)
		w.paused = false
		helpers.assert_eq(w.api.resume_warmup(), true)
		helpers.assert_eq(#w.sent, 2)
	end)

	helpers.it("stages the ping of a resume committed after the script's own", function()
		local w = world_of()
		stage_resume(w)
		helpers.assert_eq(#w.sent, 1)
		w.paused = false
		w.fire_timers()
		helpers.assert_eq(#w.sent, 2)
	end)

	helpers.it("sends a refused restart directly when no timer can be armed", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.pause_warmup()
		w.refuse_timers = true
		w.clients.warmup.accept = false
		w.api.resume_warmup()
		helpers.assert_eq(#w.sent, 3, "one restart, then one direct attempt")
	end)
end)

helpers.describe("remote warmup: resume (part 3)", function()

	helpers.it("reports a restart the HTTP client refuses", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.pause_warmup()
		w.clients.warmup.accept = false
		w.api.resume_warmup()
		helpers.assert_eq(w.api.is_ready(), false)
		w.clients.warmup.accept = true
		w.fire_timers()
		helpers.assert_eq(#w.sent, 3, "the refused restart is staged again")
	end)
end)

--- A backend whose pause retained a ping and whose resume never came.
local function pending_world(entry)
	local w = world_of(entry)
	w.api.warmup("m")
	w.api.pause_warmup()
	return w
end

helpers.describe("remote warmup: readiness recovers a pending resume", function()

	helpers.it("stages the retained ping once", function()
		local w = pending_world()
		helpers.assert_eq(w.api.is_ready(), false)
		w.api.is_ready()
		helpers.assert_eq(#w.timers, 1)
		w.fire_timers()
		helpers.assert_eq(#w.sent, 2)
	end)

	helpers.it("sends it directly when no timer can be armed", function()
		local w = pending_world()
		w.refuse_timers = true
		w.api.is_ready()
		helpers.assert_eq(#w.sent, 2)
	end)

	helpers.it("does nothing during a pause or while its state is unreadable", function()
		for _, state in ipairs({ true, "unknown" }) do
			local w = pending_world()
			w.paused = state
			w.api.is_ready()
			helpers.assert_eq(#w.timers, 0)
			helpers.assert_eq(#w.sent, 1)
		end
	end)

	helpers.it("registers no wait on an unsettled client during a pause", function()
		for _, state in ipairs({ true, "unknown" }) do
			local w = pending_world()
			w.clients.warmup.settled = false
			w.paused = state
			w.api.is_ready()
			helpers.assert_eq(#w.clients.warmup.observers, 0)
		end
	end)

	helpers.it("does nothing without a pending resume", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.is_ready()
		helpers.assert_eq(#w.timers, 0)
	end)

	helpers.it("registers one wait on an unsettled client", function()
		local w = pending_world()
		w.clients.warmup.settled = false
		w.api.is_ready()
		w.api.is_ready()
		helpers.assert_eq(#w.clients.warmup.observers, 1)
		helpers.assert_eq(#w.timers, 0)
		w.clients.warmup.observers[1]()
		helpers.assert_eq(#w.timers, 1)
	end)

	helpers.it("keeps its wait through a pause the client did not settle", function()
		local w = pending_world()
		w.clients.warmup.settled = false
		w.api.is_ready()
		w.clients.warmup.cancel_result = false
		helpers.assert_eq(w.api.pause_warmup(), false)
		w.api.is_ready()
		helpers.assert_eq(#w.clients.warmup.observers, 1)
	end)
end)

helpers.describe("remote warmup: readiness recovers a pending resume (part 2)", function()

	helpers.it("leaves a restart already reading its key alone", function()
		local w = pending_world(Fixture.entry({ token = STORED }))
		w.api.resume_warmup()
		helpers.assert_eq(#w.reads, 2)
		w.clients.warmup.settled = false
		w.api.is_ready()
		helpers.assert_eq(#w.timers, 0)
		helpers.assert_eq(#w.clients.warmup.observers, 0)
	end)

	helpers.it("a pause forgets the wait it settled, so a later check can stage again", function()
		local w = pending_world()
		w.clients.warmup.settled = false
		w.api.is_ready()
		w.clients.warmup.settled = true
		w.api.pause_warmup()
		w.api.is_ready()
		helpers.assert_eq(#w.timers, 1)
	end)

	helpers.it("a second pause during a restart's key read keeps the restart due", function()
		local w = pending_world(Fixture.entry({ token = STORED }))
		w.api.resume_warmup()
		w.api.pause_warmup()
		w.api.resume_warmup()
		helpers.assert_eq(#w.reads, 3, "the pause ended the activation the first resume began")
	end)
end)

helpers.describe("remote inference cancellation", function()

	helpers.it("answers true once settled or logically revoked, false for a refused native task", function()
		for _, case in ipairs({
			{ result = true, returned = true, errors = 0 },
			{ result = false, detail = "pending", returned = true, errors = 0 },
			{ result = false, returned = false, errors = 1 },
			{ result = false, detail = "refused", returned = false, errors = 1 },
			{ detail = "pending", returned = false, errors = 1 },
			{ raise = "native gone", returned = false, errors = 1 },
		}) do
			local w = world_of()
			local before = w.clients.infer.cancels
			w.clients.infer.cancel_result, w.clients.infer.cancel_detail = case.result, case.detail
			w.clients.infer.cancel_raise = case.raise
			helpers.assert_eq(w.api.cancel_streaming(), case.returned)
			helpers.assert_eq(w.clients.infer.cancels, before + 1)
			helpers.assert_eq(w.logged("error", "Remote inference cancellation failed: "), case.errors)
		end
	end)
end)

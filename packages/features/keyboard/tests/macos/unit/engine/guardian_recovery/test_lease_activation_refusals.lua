--- tests/unit/keyboard/engine/guardian_recovery/test_lease_activation_refusals.lua

--- ==============================================================================
--- MODULE: Lease Activation Refusals
--- DESCRIPTION:
--- A ready lease goes live only when every step proves it. Each step that fails
--- answers its caller once with its reason, names its cause, and takes the inputs
--- back: a public rebuild fences its lease, a resume keeps a paused one.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local Probe = require("tests.support.keyboard.lease_inputs_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

local LEASE = "keyboard.adapters.karabiner.lease_controller"
local CLASSIFIER = "metrics.adapters.kc_bridge"
local MOUNT, RELEASE, ENDED = Probe.MOUNT, Probe.RELEASE, Probe.ENDED
local MOUNTED = Probe.join(ENDED, MOUNT, "classifier.refresh")
local TAKEN_BACK = Probe.join("classifier.clear", RELEASE)
local FAILED = "lease-input-start-failed"
local STALE = "stale-lease-input-start"

--- Checks the only answer the caller got.
local function assert_answer(answers, ok, reason)
	helpers.assert_eq(#answers, 1)
	helpers.assert_eq(answers[1].ok, ok)
	helpers.assert_eq(answers[1].reason, reason)
end

--- Checks the one mount failure the log reports, and its cause.
local function assert_cause(calls, cause)
	helpers.assert_eq(count_logs(calls, "error", "input startup failed: " .. cause), 1,
		"the log must name: " .. cause)
	helpers.assert_eq(count_logs(calls, "error", "input startup failed"), 1)
end

--- Checks that the lease was fenced once, by its own token, for a failed mount.
local function assert_fenced(probe, token, wants_recovery)
	helpers.assert_eq(#probe.fences, 1)
	helpers.assert_eq(probe.fences[1].token, token)
	helpers.assert_eq(probe.fences[1].reason, "lease_input_bind_failed")
	helpers.assert_eq(type(probe.fences[1].on_fenced), wants_recovery and "function" or "nil")
end





-- ===================================================
-- ===================================================
-- ======= 1/ A Lease Whose Status Is Unproven =======
-- ===================================================
-- ===================================================

local UNPROVEN = {
	{ "raises", function() error("synthetic-status") end },
	{ "gives no snapshot", function() return "paused", nil end },
	{ "names no text token", function() return "paused", { token = 7 } end },
}

helpers.describe("a ready lease whose status cannot be proven", function()
	for _, opening in ipairs({ "public", "resume" }) do
		for _, status in ipairs(UNPROVEN) do
			helpers.it("starts nothing when the first look " .. status[1] .. " (" .. opening .. ")", function()
				Probe.with_started_lease(opening, function(calls, probe, answers)
					probe.on_status(1, status[2])
					calls.deliver_ready()
					probe.expect(ENDED)
					assert_answer(answers, false, "activation-token-unavailable")
				end)
			end)

			helpers.it("starts nothing when the second look " .. status[1] .. " (" .. opening .. ")", function()
				Probe.with_started_lease(opening, function(calls, probe, answers)
					probe.on_status(2, status[2])
					calls.deliver_ready()
					probe.expect(ENDED)
					assert_answer(answers, false, STALE)
					assert_cause(calls, "activation did not expose an exact settled generation")
				end)
			end)

			helpers.it("starts nothing when the mount's own look " .. status[1] .. " (" .. opening .. ")", function()
				Probe.with_started_lease(opening, function(calls, probe, answers)
					probe.on_status(3, status[2])
					calls.deliver_ready()
					probe.expect(ENDED)
					assert_answer(answers, false, STALE)
					assert_cause(calls, "exact paused lease snapshot is unavailable")
				end)
			end)
		end
	end

	for nth, cause in ipairs({ false, "activation did not expose an exact settled generation",
		"exact paused lease snapshot is unavailable" }) do
		if cause then
			local function still_starting(status)
				local _, snapshot = status()
				return "starting", snapshot
			end
			helpers.it("fences a rebuild that is not settled at look " .. nth, function()
				Probe.with_started_lease("public", function(calls, probe, answers)
					probe.on_status(nth, still_starting)
					calls.deliver_ready()
					probe.expect(ENDED, "fence", ENDED, ENDED)
					assert_fenced(probe, TOKENS[2], false)
					assert_answer(answers, false, FAILED)
					assert_cause(calls, cause)
				end)
			end)

			helpers.it("keeps the paused lease of a resume not settled at look " .. nth, function()
				Probe.with_started_lease("resume", function(calls, probe, answers)
					probe.on_status(nth, still_starting)
					calls.deliver_ready()
					probe.expect(ENDED, ENDED)
					helpers.assert_eq(calls.phase, "paused")
					assert_answer(answers, false, FAILED)
					assert_cause(calls, cause)
				end)
			end)
		end
	end
end)





-- ==============================================
-- ==============================================
-- ======= 2/ A Step That Fails Before It =======
-- ==============================================
-- ==============================================

-- Each fault, the events after the mount, and the cause the log names.
local STEPS = {
	{ "the classifier raises", function(_, probe) probe.faults["classifier.refresh"] = "raise" end,
		{ "classifier.refresh" }, "managed-output classifier unavailable: ", {} },
	{ "the classifier refuses", function(_, probe) probe.faults["classifier.refresh"] = "false" end,
		{ "classifier.refresh" }, "managed-output classifier unavailable: false", {} },
	{ "the classifier has no refresh", function() package.loaded[CLASSIFIER].refresh_managed_set = nil end,
		{}, "managed-output classifier unavailable: classifier-unavailable", {} },
	{ "the resume request raises", function(_, probe) probe.faults.resume = "raise" end,
		{ "classifier.refresh", "resume" }, "prepared lease resume raised: ", { "classifier.clear" } },
	{ "the resume request is refused", function(_, probe) probe.faults.resume = "false" end,
		{ "classifier.refresh", "resume" }, "prepared lease resume request was rejected", { "classifier.clear" } },
	{ "the resume request answers nothing", function(_, probe) probe.faults.resume = "nil" end,
		{ "classifier.refresh", "resume" }, "prepared lease resume request was rejected", { "classifier.clear" } },
	{ "no resume request exists", function()
		package.loaded[LEASE].resume, package.loaded[LEASE].resume_prepared = nil, nil
	end, { "classifier.refresh" }, "prepared lease resume raised: ", { "classifier.clear" } },
}

helpers.describe("a mounted lease that cannot be resumed", function()
	for _, step in ipairs(STEPS) do
		local label, apply, reached, cause, cleared_again = table.unpack(step)

		helpers.it("is fenced when " .. label, function()
			Probe.with_started_lease("public", function(calls, probe, answers)
				apply(calls, probe)
				calls.deliver_ready()
				probe.expect(ENDED, MOUNT, reached, "fence", TAKEN_BACK, ENDED)
				assert_fenced(probe, TOKENS[2], false)
				assert_answer(answers, false, FAILED)
				assert_cause(calls, cause)
			end)
		end)

		helpers.it("stays paused for a resume when " .. label, function()
			Probe.with_started_lease("resume", function(calls, probe, answers)
				apply(calls, probe)
				calls.deliver_ready()
				probe.expect(ENDED, MOUNT, reached, TAKEN_BACK, cleared_again)
				helpers.assert_eq(#probe.fences, 0)
				helpers.assert_eq(calls.phase, "paused")
				assert_answer(answers, false, FAILED)
				assert_cause(calls, cause)
			end)
		end)
	end

	helpers.it("names what the classifier and the resume request raised", function()
		for _, event in ipairs({ "classifier.refresh", "resume" }) do
			Probe.with_started_lease("public", function(calls, probe)
				probe.faults[event] = "raise"
				calls.deliver_ready()
				helpers.assert_eq(count_logs(calls, "error", "input startup failed: "), 1)
				helpers.assert_true(count_logs(calls, "error", "synthetic-" .. event) >= 1)
			end)
		end
	end)

	for _, fault in ipairs({ "raise", "false" }) do
		helpers.it("reports a classifier that answered " .. fault .. " on its own line", function()
			Probe.with_started_lease("public", function(calls, probe)
				probe.faults["classifier.refresh"] = fault
				calls.deliver_ready()
				helpers.assert_eq(count_logs(calls, "error", "classifier refresh failed"), 1)
			end)
		end)
	end

	helpers.it("names a worker that has no way to resume it", function()
		Probe.with_started_lease("public", function(calls)
			package.loaded[LEASE].resume, package.loaded[LEASE].resume_prepared = nil, nil
			calls.deliver_ready()
			helpers.assert_true(count_logs(calls, "error", "resume api is unavailable") >= 1)
		end)
	end)

	helpers.it("answers its caller when a step breaks outright", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			package.loaded["shortcuts.engine"] = true
			calls.deliver_ready()
			probe.expect(ENDED)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1].ok, false)
			helpers.assert_true(answers[1].reason:find("attempt to index", 1, true) ~= nil, answers[1].reason)
		end)
	end)

	helpers.it("reports a classifier without its refresh function", function()
		Probe.with_started_lease("public", function(calls)
			package.loaded[CLASSIFIER].refresh_managed_set = nil
			calls.deliver_ready()
			helpers.assert_eq(count_logs(calls, "error", "refresh api is unavailable"), 1)
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ The Answer to a Resume =======
-- =========================================
-- =========================================

--- Answers the pending resume request once, in a chosen phase.
local function answer_resume(calls, phase, ...)
	local pending = table.remove(calls.resume_callbacks, 1)
	calls.phase = phase
	pending.callback(...)
	return pending.callback
end

-- { label, opening, phase, ok, reason } then { events, answer ok, answer reason, fenced, recovery, cause }.
local ANSWERS = {
	{ "goes live", "public", { "active", true, "resumed" }, {}, true, "resumed" },
	{ "goes live without a stated reason", "public", { "active", true }, {}, true, "resumed" },
	{ "goes live with its own reason", "resume", { "active", true, "worker-said-so" }, {}, true, "worker-said-so" },
	{ "is fenced when the worker refuses", "public", { "resuming", false, "worker-lost" },
		{ "fence", TAKEN_BACK }, false, "worker-lost", "resuming", "prepared lease resume failed: worker-lost" },
	{ "is fenced for a resume too while it may be live", "resume", { "resuming", false, "worker-lost" },
		{ "fence", TAKEN_BACK }, false, "worker-lost", "resuming", "prepared lease resume failed: worker-lost" },
	{ "is fenced when the refusal has no reason", "public", { "paused", false },
		{ "fence", TAKEN_BACK, ENDED }, false, FAILED, "paused", "prepared lease resume failed: nil" },
	{ "stays paused for a resume refused while paused", "resume", { "paused", false, "worker-lost" },
		{ TAKEN_BACK, "classifier.clear" }, false, "worker-lost", nil, "prepared lease resume failed: worker-lost" },
	{ "stays paused when a pause came first", "public", { "paused", false, "pause-intent-pending" },
		{ TAKEN_BACK }, true, "ready-paused-by-user-intent" },
	{ "is fenced when a pause came first but it is not paused", "public",
		{ "resuming", false, "pause-intent-pending" }, { "fence", TAKEN_BACK }, false, "pause-intent-pending",
		"resuming", "prepared lease resume failed: pause-intent-pending" },
	{ "does not take that pause for a resume", "resume", { "paused", false, "pause-intent-pending" },
		{ TAKEN_BACK, "classifier.clear" }, false, "pause-intent-pending", nil,
		"prepared lease resume failed: pause-intent-pending" },
	{ "is fenced when it is paused after all", "public", { "paused", true, "resumed" },
		{ "fence", TAKEN_BACK, ENDED }, false, FAILED, "paused", "resumed did not publish the captured active generation" },
	{ "is fenced when it is not live after all", "public", { "resuming", true, "resumed" },
		{ "fence", TAKEN_BACK }, false, FAILED, "resuming", "resumed did not publish the captured active generation" },
}

helpers.describe("the answer to a lease's resume request", function()
	for _, case in ipairs(ANSWERS) do
		local label, opening, answer, events, ok, reason, fenced_in, cause = table.unpack(case, 1, 8)
		helpers.it(label .. " (" .. opening .. ")", function()
			Probe.with_started_lease(opening, function(calls, probe, answers)
				local token = calls.current_token
				calls.deliver_ready()
				probe.expect(MOUNTED, "resume")
				answer_resume(calls, table.unpack(answer, 1, 3))
				local flat = {}
				for _, part in ipairs(events) do flat = Probe.join(flat, part) end
				probe.expect(flat)
				assert_answer(answers, ok, reason)
				if fenced_in then assert_fenced(probe, token, false) else helpers.assert_eq(#probe.fences, 0) end
				if cause then
					assert_cause(calls, cause)
				else
					helpers.assert_eq(count_logs(calls, "error", ""), 0, "nothing failed")
				end
			end)
		end)
	end

	helpers.it("only counts once", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			calls.deliver_ready()
			local late = answer_resume(calls, "active", true, "resumed")
			probe.take()
			late(false, "worker-lost")
			probe.expect({})
			assert_answer(answers, true, "resumed")
			helpers.assert_eq(count_logs(calls, "warn", "duplicate prepared-lease resume"), 1)
		end)
	end)

	helpers.it("may come before the request returns", function()
		for _, accepted in ipairs({ true, false }) do
			Probe.with_started_lease("public", function(calls, probe, answers)
				probe.faults.resume = function(_, _, on_done)
					calls.phase = "paused"
					on_done(false, "pause-intent-pending")
					return accepted
				end
				calls.deliver_ready()
				probe.expect(MOUNTED, "resume", TAKEN_BACK)
				assert_answer(answers, true, "ready-paused-by-user-intent")
				helpers.assert_eq(count_logs(calls, "error", ""), 0)
			end)
		end
	end)

	helpers.it("is recovered from when a live lease is not the proven one", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			calls.deliver_ready()
			probe.take()
			calls.status_failures_remaining = 1
			answer_resume(calls, "active", true, "resumed")
			probe.expect("fence", TAKEN_BACK)
			assert_fenced(probe, TOKENS[2], true)
			assert_answer(answers, false, FAILED)
		end)
	end)

	helpers.it("is dropped when another lease went live", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			calls.deliver_ready()
			probe.take()
			calls.current_token = TOKENS[5]
			answer_resume(calls, "active", true, "resumed")
			probe.expect({})
			helpers.assert_eq(#probe.fences, 0)
			assert_answer(answers, false, STALE)
			helpers.assert_eq(count_logs(calls, "warn", "superseded token " .. TOKENS[2]), 1)
		end)
	end)
end)

helpers.describe("the answer to a lease's resume request", function()
	helpers.it("is no error when the lease's own stop gave it", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			calls.deliver_ready()
			probe.take()
			answer_resume(calls, "resuming", false, "lease-stopping")
			probe.expect({})
			helpers.assert_eq(#probe.fences, 0, "the stop that answered already fences it")
			assert_answer(answers, false, "lease-stopping")
			helpers.assert_eq(count_logs(calls, "error", ""), 0)
			helpers.assert_eq(count_logs(calls, "info", TOKENS[2] .. " superseded by its exact stop: "
				.. "prepared lease resume answered lease-stopping"), 1)
		end)
	end)

	helpers.it("releases the inputs of a lease its stop left paused", function()
		Probe.with_started_lease("public", function(calls, probe)
			calls.deliver_ready()
			probe.take()
			answer_resume(calls, "paused", false, "lease-stopping")
			probe.expect(TAKEN_BACK, "classifier.clear")
			helpers.assert_eq(#probe.fences, 0)
		end)
	end)
end)

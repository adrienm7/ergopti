--- tests/unit/keyboard/engine/guardian_recovery/test_guardian_questions.lua

--- ==============================================================================
--- MODULE: Guardian Questions
--- DESCRIPTION:
--- A rebuild and a recovery both ask the remap guardian before they touch
--- Karabiner. Whatever goes wrong with the question, they wait and ask again
--- every three seconds; only « ready » lets them go on, and an answer that comes
--- too late changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

local LEASE = "keyboard.adapters.karabiner.lease_controller"

-- Who asks, how, and what a ready guardian lets it do.
local ASKERS = {
	{
		name = "a recovery", proceeds = "arm:1.0", remains = "recovery remains fail-closed",
		ask = function(_, calls) calls.publish_failed(TOKENS[1]) end,
	},
	{
		name = "a rebuild", proceeds = "attempt", remains = "regeneration remains fail-closed",
		ask = function(remap, _, answers)
			remap.regenerate(function(ok, reason) answers[#answers + 1] = { ok = ok, reason = reason } end)
		end,
	},
}

--- Runs a body over an engine whose guardian answers when the test says so.
--- @param asker table One of ASKERS.
--- @param arrange function|nil Called with (probe, calls) before the question.
--- @param body function Called with (calls, probe, remap, answers).
local function with_question(asker, arrange, body)
	local options = { guardian_status = "ready", guardian_probe_deferred = true }
	fixture.with_remap(options, function(remap, calls)
		local probe = RecoveryProbe.attach()
		local answers = {}
		if arrange then arrange(probe, calls) end
		local original = { regenerate = remap.regenerate }
		probe.hold_attempts(remap)
		asker.ask(original, calls, answers)
		body(calls, probe, remap, answers)
	end)
end

for _, asker in ipairs(ASKERS) do





-- =============================
-- =============================
-- ======= 1/ The Answer =======
-- =============================
-- =============================

helpers.describe(asker.name .. " that asks the guardian", function()
	helpers.it("goes on once it is ready, and only then", function()
		with_question(asker, nil, function(calls, probe)
			probe.expect("ask:probe", "arm:2.0")
			calls.deliver_guardian_probe("ready")
			probe.expect("cancel:2.0", asker.proceeds)
			calls.deliver_guardian_probe("ready")
			calls.deliver_guardian_probe("unavailable")
			probe.expect()
			helpers.assert_eq(count_logs(calls, "warn", asker.remains), 0)
		end)
	end)

	for _, case in ipairs({
		{ "requires_approval", nil, "status 'requires_approval'" }, { "unavailable", nil, "status 'unavailable'" },
		{ "READY", nil, "status 'ready'" }, { nil, "synthetic-helper-crash", "synthetic-helper-crash" },
		{ nil, nil, "status 'nil'" },
	}) do
		local status, err, named = table.unpack(case, 1, 3)
		helpers.it("asks again every three seconds after " .. named, function()
			with_question(asker, nil, function(calls, probe)
				probe.take()
				calls.deliver_guardian_probe(status, err)
				probe.expect("cancel:2.0", "arm:3.0")
				helpers.assert_eq(count_logs(calls, "warn", named), 1)
				helpers.assert_eq(count_logs(calls, "warn", asker.remains), 1)
				probe.fire()
				probe.expect("ask:probe", "arm:2.0")
				calls.deliver_guardian_probe(status, err)
				probe.expect("cancel:2.0", "arm:3.0")
				helpers.assert_eq(count_logs(calls, "warn", asker.remains), 1, "the same answer warns once")
				probe.fire()
				calls.deliver_guardian_probe("ready")
				probe.expect("ask:probe", "arm:2.0", "cancel:2.0", asker.proceeds)
			end)
		end)
	end

	helpers.it("warns again when the answer changes", function()
		with_question(asker, nil, function(calls, probe)
			for index, status in ipairs({ "unavailable", "requires_approval", "unavailable" }) do
				calls.deliver_guardian_probe(status)
				helpers.assert_eq(count_logs(calls, "warn", asker.remains), index)
				probe.fire(3.0)
			end
		end)
	end)

	helpers.it("tells the user when the guardian needs their approval", function()
		with_question(asker, nil, function(calls)
			helpers.assert_eq(#calls.notices, 0)
			calls.deliver_guardian_probe("requires_approval")
			helpers.assert_eq(#calls.notices, 1)
		end)
	end)

	helpers.it("takes an answer given before the question returns", function()
		for _, status in ipairs({ "ready", "unavailable" }) do
			with_question(asker, function(_, calls)
				calls.guardian_probe_statuses[1] = { status = status, deferred = false }
			end, function(_, probe)
				probe.expect("ask:probe", status == "ready" and asker.proceeds or "arm:3.0")
			end)
		end
	end)

	helpers.it("registers the guardian first when it is due, and gives that longer", function()
		with_question(asker, function(_, calls) calls.guardian_registration_due = true end, function(calls, probe)
			probe.expect("ask:register", "arm:40.0")
			calls.deliver_guardian_probe("unavailable")
			probe.expect("cancel:40.0", "arm:3.0")
			probe.fire()
			probe.expect("ask:probe", "arm:2.0")
		end)
	end)
end)

helpers.describe(asker.name .. " that asks the guardian", function()
	for _, state in ipairs({ "raises", "nil", "text" }) do
		helpers.it("asks nothing while the registration state is unknown (" .. state .. ")", function()
			with_question(asker, function()
				package.loaded[LEASE].guardian_registration_required = function()
					if state == "raises" then error("synthetic-registration-failure") end
					return state == "text" and "yes" or nil
				end
			end, function(calls, probe)
				probe.expect("arm:3.0")
				helpers.assert_eq(count_logs(calls, "warn", "guardian-registration-state-unavailable: "
					.. (state == "nil" and "nil" or state == "text" and "yes" or "")), 1)
			end)
		end)
	end
end)





-- ====================================
-- ====================================
-- ======= 2/ A Broken Question =======
-- ====================================
-- ====================================

helpers.describe("the guardian question of " .. asker.name, function()
	for _, case in ipairs({
		{ "raise", "guardian-status-probe-raised: " }, { "raise", "synthetic-ask-failure" },
		{ "nil", "guardian-status-probe-rejected" }, { "refused", "synthetic-ask-refusal" },
	}) do
		helpers.it("is asked again after " .. case[2], function()
			with_question(asker, function(probe) probe.ask_faults = { case[1] } end, function(calls, probe)
				probe.expect("ask:probe", "arm:3.0")
				helpers.assert_eq(count_logs(calls, "warn", case[2]), 1)
				probe.fire()
				probe.expect("ask:probe", "arm:2.0")
				calls.deliver_guardian_probe("ready")
				probe.expect("cancel:2.0", asker.proceeds)
			end)
		end)
	end

	helpers.it("is given up after two seconds, and its late answer is not heard", function()
		with_question(asker, nil, function(calls, probe)
			probe.take()
			probe.fire()
			probe.expect("give-up", "arm:3.0")
			helpers.assert_eq(count_logs(calls, "warn", "guardian-status-probe-timeout"), 1)
			calls.deliver_guardian_probe("ready")
			probe.expect()
			probe.fire(2.0, true)
			probe.expect()
		end)
	end)

	for _, fault in ipairs(RecoveryProbe.ARM_FAULTS) do
		helpers.it("is given up when it cannot be bounded (" .. fault .. ")", function()
			with_question(asker, function(probe) probe.arm_faults = { fault } end, function(calls, probe)
				if RecoveryProbe.ARM_FAULTS_WITH_TIMER[fault] then
					probe.expect("ask:probe", "arm:2.0", "cancel:2.0", "give-up", "arm:3.0")
				else
					probe.expect("ask:probe", "arm:2.0", "give-up", "arm:3.0")
				end
				helpers.assert_eq(count_logs(calls, "warn", fault == "raise"
					and "guardian-status-timeout-arm-raised: " or "guardian-status-timeout-invalid-handle"), 1)
				if fault == "raise" then
					helpers.assert_eq(count_logs(calls, "warn", "synthetic-arm-failure"), 1)
				end
				calls.deliver_guardian_probe("ready")
				probe.expect()
			end)
		end)
	end
end)

helpers.describe("the guardian question of " .. asker.name, function()
	for _, fault in ipairs(RecoveryProbe.ARM_FAULTS) do
		local held = RecoveryProbe.ARM_FAULTS_WITH_TIMER[fault]
		local cause = fault == "raise" and "synthetic-arm-failure" or "invalid timer handle"
		helpers.it("is asked again although its wait failed twice (" .. fault .. ")", function()
			with_question(asker, nil, function(calls, probe)
				probe.take()
				for _ = 1, 2 do
					probe.arm_faults = { fault, fault }
					calls.deliver_guardian_probe("unavailable")
					if held then
						probe.expect("cancel:2.0", "arm:3.0", "cancel:3.0", "arm:3.0", "cancel:3.0", "arm:3.0")
					else
						probe.expect("cancel:2.0", "arm:3.0", "arm:3.0", "arm:3.0")
					end
					probe.fire()
					probe.expect("ask:probe", "arm:2.0")
				end
				helpers.assert_eq(count_logs(calls, "warn", " arm 1/3 failed"), 2)
				helpers.assert_eq(count_logs(calls, "warn", " arm 2/3 failed"), 2)
				helpers.assert_eq(count_logs(calls, "warn", cause), 4)
			end)
		end)

		helpers.it("is dropped when its wait fails three times (" .. fault .. ")", function()
			with_question(asker, nil, function(calls, probe, _, answers)
				probe.take()
				probe.arm_faults = { fault, fault, fault }
				calls.deliver_guardian_probe("unavailable")
				helpers.assert_eq(#probe.take(), held and 7 or 4)
				helpers.assert_eq(count_logs(calls, "error", " after 3 "), 1)
				helpers.assert_eq(count_logs(calls, "error", cause), 1)
				if asker.name == "a rebuild" then
					helpers.assert_eq(#answers, 1)
					helpers.assert_eq(answers[1].ok, false)
					helpers.assert_eq(answers[1].reason, "guardian-status-timer-unavailable")
				else
					calls.publish_failed(TOKENS[1])
				end
				probe.expect()
			end)
		end)
	end
end)





-- ==========================================
-- ==========================================
-- ======= 3/ A Question That Lingers =======
-- ==========================================
-- ==========================================

helpers.describe("a guardian question " .. asker.name .. " no longer needs", function()
	helpers.it("is given up with its deadline, and its answer is not heard", function()
		with_question(asker, nil, function(calls, probe, remap)
			probe.take()
			remap.pause()
			probe.expect("cancel:2.0", "give-up")
			calls.deliver_guardian_probe("ready")
			calls.deliver_guardian_probe("unavailable")
			probe.fire(2.0, true)
			probe.expect()
			helpers.assert_eq(count_logs(calls, "error", ""), 0)
		end)
	end)

	helpers.it("is not asked again once the wait was canceled", function()
		with_question(asker, nil, function(calls, probe, remap)
			calls.deliver_guardian_probe("unavailable")
			probe.take()
			remap.pause()
			probe.expect("cancel:3.0")
			probe.fire(3.0, true)
			probe.expect()
		end)
	end)

	for _, fault in ipairs({ "false", "raise", "endless" }) do
		helpers.it("blocks the next question until its helper stops (" .. fault .. ")", function()
			with_question(asker, function(probe)
				if fault == "endless" then probe.ask_faults = { "endless" } else probe.give_up_fault = fault end
			end, function(calls, probe)
				probe.take()
				probe.fire()
				helpers.assert_eq(count_logs(calls, "error", "retained for termination retry"), 1)
				if fault == "raise" then
					helpers.assert_eq(count_logs(calls, "error", "synthetic-give-up-failure"), 1)
				end
				probe.take()
				probe.fire()
				if fault == "endless" then
					probe.expect("arm:3.0")
				else
					probe.expect("give-up", "arm:3.0")
				end
				helpers.assert_eq(count_logs(calls, "error", "termination retry failed"), 1)

				if fault == "endless" then
					probe.asked[1].terminate = function() return true end
				end
				probe.give_up_fault = nil
				probe.fire()
				if fault == "endless" then
					probe.expect("ask:probe", "arm:2.0")
				else
					probe.expect("give-up", "ask:probe", "arm:2.0")
				end
				calls.deliver_guardian_probe("ready")
				probe.expect("cancel:2.0", asker.proceeds)
			end)
		end)
	end
end)

helpers.describe("a guardian question " .. asker.name .. " no longer needs", function()
	for _, fault in ipairs({ "false", "raise" }) do
		for _, resource in ipairs({ "question", "deadline", "wait" }) do
			helpers.it("keeps a teardown from succeeding while its " .. resource .. " stays (" .. fault .. ")", function()
				with_question(asker, function(probe)
					if resource == "question" then
						probe.give_up_fault = fault
					else
						probe.cancel_faults[resource == "wait" and "3.0" or "2.0"] = fault
					end
				end, function(calls, probe, remap)
					if resource == "wait" then calls.deliver_guardian_probe("unavailable") end
					calls.publish_phase("idle", nil)
					remap.pause()
					helpers.assert_eq(count_logs(calls, "error", "could not stop")
						+ count_logs(calls, "error", "callback fenced by identity")
						- count_logs(calls, "error", "could not stop; callback fenced by identity"), 1)
					probe.take()
					helpers.assert_eq(remap.teardown_local(), false)
					helpers.assert_eq(#probe.take(), 1)

					probe.give_up_fault, probe.cancel_faults = nil, {}
					helpers.assert_eq(remap.teardown_local(), true)
					probe.expect(resource == "question" and "give-up"
						or resource == "wait" and "cancel:3.0" or "cancel:2.0")
					helpers.assert_eq(remap.teardown_local(), true)
					probe.expect()
				end)
			end)
		end

		helpers.it("still counts when only its deadline will not stop (" .. fault .. ")", function()
			with_question(asker, function(probe) probe.cancel_faults["2.0"] = fault end, function(calls, probe)
				probe.take()
				calls.deliver_guardian_probe("ready")
				local seen = probe.take()
				helpers.assert_eq(seen[1], "cancel:2.0")
				helpers.assert_eq(seen[#seen], asker.proceeds)
				helpers.assert_true(count_logs(calls, "error", "callback fenced by identity") == 1)
				probe.fire(2.0, true)
				probe.expect()
			end)
		end)
	end
end)

end

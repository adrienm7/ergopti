--- tests/unit/keyboard/engine/regeneration/test_admission.lua

--- ==============================================================================
--- MODULE: Regeneration Admission Tests
--- DESCRIPTION:
--- Pins every state in which M.regenerate() refuses to work: the caller learns
--- the named reason exactly once, nothing is read, built or written, and the
--- generation in force is left alone. Each refusal is followed by what must
--- still be accepted, so a refusal that grew too wide fails here as well.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local assert_answered = Fixture.assert_answered
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

--- Fails unless one request was refused without any work.
--- @param remap table Real remap coordinator.
--- @param calls table Observations of the scenario.
--- @param reason string Expected public reason.
--- @param capability any Private capability of the request.
--- @param context any Private context of the request.
--- @param proof any Private guardian proof of the request.
local function assert_refused(remap, calls, reason, capability, context, proof)
	local builds, deploys, resolves = #calls.builds, #calls.deploy_tokens, calls.resolve_count
	local on_done, answers = recorder()
	helpers.assert_eq(remap.regenerate(on_done, capability, context, proof), false,
		reason .. ": the request is refused to its caller")
	assert_answered(answers, false, reason, reason)
	helpers.assert_eq(#calls.builds, builds, reason .. ": nothing is built")
	helpers.assert_eq(#calls.deploy_tokens, deploys, reason .. ": nothing is written")
	helpers.assert_eq(calls.resolve_count, resolves, reason .. ": the layout is not even read")
	helpers.assert_eq(#calls.stop_exact_tokens, 0, reason .. ": no generation is fenced")
end





-- ===================================================
-- ===================================================
-- ======= 1/ Malformed And Foreign Capability =======
-- ===================================================
-- ===================================================

helpers.describe("a regeneration request without a valid capability", function()
	helpers.it("is refused by a bridge that was never initialized", function()
		with_remap(nil, function(_, calls)
			package.loaded["keyboard.engine"] = nil
			local uninitialized = require("keyboard.engine")
			assert_refused(uninitialized, calls, "not-initialized")
			helpers.assert_eq(calls.log_count("error", "regenerate"), 1, "the refusal names the call")
		end)
	end)

	helpers.it("is refused when its guardian proof is not the private one", function()
		with_remap(nil, function(remap, calls)
			assert_refused(remap, calls, "invalid-guardian-capability", nil, nil, {})
			helpers.assert_eq(calls.log_count("error", "guardian-ready capability"), 1)
		end)
	end)

	helpers.it("logs a caller that raises on its refusal", function()
		with_remap(nil, function(remap, calls)
			local function raise() error("closed window") end
			helpers.assert_eq(remap.regenerate(raise, nil, nil, {}), false)
			helpers.assert_eq(calls.log_count("error", "regenerate callback failed"), 1)
			helpers.assert_eq(remap.regenerate(raise, nil, 7), false)
			helpers.assert_eq(calls.log_count("error", "regenerate callback failed"), 2)
		end)
	end)

	helpers.it("is refused for any capability no transaction owns", function()
		with_remap(nil, function(remap, calls)
			local foreign = { {}, { kind = "enabling" }, { capability = {} }, "resume", 7 }
			for index, capability in ipairs(foreign) do
				assert_refused(remap, calls, "invalid-recovery-capability", capability)
				helpers.assert_eq(calls.log_count("error", "invalid private recovery capability"), index)
			end
		end)
	end)

	helpers.it("is refused once the recovery that owned it is over", function()
		with_remap(nil, function(remap, calls)
			Fixture.activate(remap, calls)
			local requests = Fixture.capture_requests(remap)
			calls.fail_generation()
			helpers.assert_true(calls.drain_until(function() return #requests == 1 end),
				"a lost generation is replaced by a private recovery")
			local recovery = requests[1].capability
			helpers.assert_type(recovery, "table")
			Fixture.acknowledge(calls)
			calls.stop_exact_tokens = {}
			assert_refused(remap, calls, "invalid-recovery-capability", recovery)
		end)
	end)

	helpers.it("accepts one well-formed retained context and no damaged one", function()
		with_remap(nil, function(remap, calls)
			local function retained(changes)
				local context = {
					epoch = 1, intent = "public", callbacks = {}, attempt = 0, settled = false,
					settle = function(self, ok, reason) self.answer = { ok = ok, reason = reason } end,
				}
				for key, value in pairs(changes or {}) do context[key] = value end
				return context
			end
			for _, damaged in ipairs({
				7,
				retained({ capability = {} }),
				retained({ settled = true }),
				retained({ epoch = 0 }),
			}) do
				assert_refused(remap, calls, "invalid-regeneration-context", nil, damaged)
			end

			local context = retained()
			helpers.assert_true(remap.regenerate(nil, nil, context))
			Fixture.acknowledge(calls)
			helpers.assert_eq(context.attempt, 1, "the retained context counts its new attempt")
			helpers.assert_eq(context.answer, { ok = true, reason = "resumed" })
		end)
	end)
end)





-- ===================================================
-- ===================================================
-- ======= 2/ Lifecycle And Switch Transitions =======
-- ===================================================
-- ===================================================

helpers.describe("a regeneration request while the switch forbids it", function()
	helpers.it("is refused while the app does not use Karabiner", function()
		with_remap({ enabled = false }, function(remap, calls)
			assert_refused(remap, calls, "integration-disabled")
			helpers.assert_eq(calls.log_count("debug", "integration is disabled"), 1)
		end)
	end)

	helpers.it("is refused once the bridge is shutting down", function()
		with_remap(nil, function(remap, calls)
			Fixture.activate(remap, calls)
			helpers.assert_true(remap.revoke(function() end))
			assert_refused(remap, calls, "shutdown-in-progress")
			helpers.assert_eq(calls.log_count("debug", "exact lease shutdown"), 1)
		end)
	end)

	helpers.it("is refused to everyone while the switch is being turned off", function()
		with_remap({ defer_disable_stop = true }, function(remap, calls)
			local requests = Fixture.capture_requests(remap)
			remap.resume()
			local resume_capability = requests[1].capability
			Fixture.acknowledge(calls)
			helpers.assert_true(remap.set_enabled(false, function() end))
			assert_refused(remap, calls, "disable-in-progress")
			assert_refused(remap, calls, "disable-in-progress", resume_capability)
			helpers.assert_eq(calls.log_count("debug", "disable fencing is in progress"), 2)
		end)
	end)

	helpers.it("is refused to outsiders while the switch is being turned on", function()
		with_remap({ enabled = false }, function(remap, calls)
			local on_enabled, enabled = recorder()
			local requests = Fixture.capture_requests(remap)
			helpers.assert_true(remap.set_enabled(true, on_enabled))
			helpers.assert_eq(#calls.builds, 1, "the switch's own request is admitted")
			assert_refused(remap, calls, "enabled-transition-in-progress")
			helpers.assert_eq(calls.log_count("debug", "enabled-state transition is in progress"), 1)
			helpers.assert_type(requests[1].capability, "table")
			Fixture.acknowledge(calls)
			assert_answered(enabled, true, "resumed", "turning the switch on")
			helpers.assert_true(remap.get_enabled())
		end)
	end)
end)





-- ================================================
-- ================================================
-- ======= 3/ Pause State And Owned Runtime =======
-- ================================================
-- ================================================

helpers.describe("a regeneration request behind a paused or absent runtime", function()
	helpers.it("is refused when the pause state cannot be read", function()
		for label, case in pairs({
			["raised"] = { answer = function() error("no pause state") end, cause = "no pause state" },
			["a word"] = { answer = function() return "paused" end, cause = "returned a non-boolean" },
			["nothing"] = { answer = function() return nil end, cause = "returned a non-boolean" },
			["no reader"] = { cause = "is_paused is unavailable" },
			["no module"] = { module = "not a module", cause = "is_paused is unavailable" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				ports.shortcuts.is_paused = case.answer
				if case.module then package.loaded["shortcuts.engine"] = case.module end
				assert_refused(remap, calls, "pause-state-unavailable")
				helpers.assert_eq(calls.log_count("error", "Karabiner regeneration pause-state query failed"), 1, label)
				helpers.assert_eq(calls.log_count("error", case.cause), 1, label)
			end)
		end
	end)

	helpers.it("is refused while the script is paused, except to the resume itself", function()
		with_remap({ paused = true }, function(remap, calls)
			assert_refused(remap, calls, "script-paused")
			helpers.assert_eq(calls.log_count("info", "script is paused"), 1)
			local on_resumed, resumed = recorder()
			helpers.assert_true(remap.resume(on_resumed))
			helpers.assert_eq(#calls.builds, 1, "resume prepares its rules while the script is still paused")
			Fixture.acknowledge(calls)
			assert_answered(resumed, true, "resumed", "resume")
		end)
	end)

	helpers.it("lets the switch prepare its rules while the script is paused", function()
		with_remap({ enabled = false, paused = true }, function(remap, calls)
			local on_enabled, enabled = recorder()
			helpers.assert_true(remap.set_enabled(true, on_enabled))
			helpers.assert_eq(#calls.builds, 1)
			helpers.assert_true(calls.deliver_ready(calls.current_token))
			assert_answered(enabled, true, "ready-paused-by-user-intent", "enabling while paused")
			helpers.assert_eq(calls.phase, "paused", "the rules stay inert until the script resumes")
		end)
	end)

	helpers.it("is refused until the app's own runtime is admitted", function()
		with_remap(nil, function(remap, calls)
			local admitted = false
			remap._owned.paths = { RUNTIME_OWNED = "shared" }
			helpers.assert_true(remap._owned.selected(), "this scenario runs the app's own runtime")
			assert_refused(remap, calls, "owned-runtime-not-admitted")
			remap._owned.owner = { admitted = function() return admitted end }
			assert_refused(remap, calls, "owned-runtime-not-admitted")
			helpers.assert_eq(calls.log_count("warn", "owned Karabiner runtime is not admitted"), 2)
			remap._owned.paths = { RUNTIME_OWNED = "owned" }
			helpers.assert_true(remap.regenerate(), "the shared runtime needs no admission")
			helpers.assert_eq(#calls.builds, 1)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Lease Transition =======
-- ===================================
-- ===================================

helpers.describe("a regeneration request while the lease is moving", function()
	helpers.it("is refused when the lease status proves nothing", function()
		for label, answer in pairs({
			["raised"] = function() error("no status") end,
			["no snapshot"] = function() return "active", nil end,
			["a word"] = function() return "active", "snapshot" end,
			["no intent"] = function() return "active", { token = "t" } end,
			["intent as text"] = function() return "active", { token = "t", activation_blocked = "no" } end,
		}) do
			with_remap(nil, function(remap, calls, ports)
				ports.lease.status = answer
				local on_done, answers = recorder()
				helpers.assert_eq(remap.regenerate(on_done), false, label)
				assert_answered(answers, false, "lease-status-unavailable", label)
				helpers.assert_eq(#calls.builds, 0, label)
			end)
		end
	end)

	helpers.it("is refused behind a pause or a stop the user already asked for", function()
		with_remap(nil, function(remap, calls, ports)
			ports.lease.status = function()
				return "active", { token = calls.current_token, activation_blocked = true }
			end
			assert_refused(remap, calls, "pause-intent-pending")
			helpers.assert_eq(calls.log_count("info", "pause or stop intent is pending"), 1)
		end)
	end)

	helpers.it("is refused in every phase that has not settled", function()
		for _, phase in ipairs({ "pausing", "resuming", "recovering", "fencing", "stopping" }) do
			with_remap({ initial_phase = phase }, function(remap, calls)
				assert_refused(remap, calls, "lease-transition-in-progress")
				helpers.assert_eq(calls.log_count("error", "'" .. phase .. "'"), 1, "the refusal names the phase")
			end)
		end
	end)

	helpers.it("leaves the phase to the resume that owns it", function()
		with_remap({ paused = true, initial_phase = "recovering" }, function(remap, calls)
			local on_resumed, resumed = recorder()
			helpers.assert_eq(remap.resume(on_resumed), false)
			helpers.assert_eq(#calls.builds, 1, "resume is not stopped by the outsiders' phase gate")
			assert_answered(resumed, false, "invalid-lease-phase", "resume")
		end)
	end)
end)

--- tests/unit/keyboard/engine/regeneration/test_layout_restart.lua

--- ==============================================================================
--- MODULE: Regeneration Restart After A Layout Change Tests
--- DESCRIPTION:
--- Pins a regeneration that a layout change caught: the generation built for the
--- old layout is stopped, the request is kept once, whoever asked for it, and it
--- is built again for the new layout as soon as the lease allows. A request that
--- can no longer be honored is answered instead of being forgotten.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local acknowledge = Fixture.acknowledge
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local layout_timers = Fixture.layout_timers
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

--- Runs a scenario whose regeneration waits for a layout that is settling.
--- @param options table|nil Options of the scenario.
--- @param body function Receives (remap, calls, ports, answers).
local function with_kept_request(options, body)
	with_remap(options, function(remap, calls, ports)
		calls.change_layout("layout-b")
		local on_done, answers = recorder()
		helpers.assert_eq(remap.regenerate(on_done), true)
		helpers.assert_eq(#answers, 0)
		calls.logs = {}
		body(remap, calls, ports, answers)
	end)
end





-- =============================================
-- =============================================
-- ======= 1/ When The Kept Request Runs =======
-- =============================================
-- =============================================

helpers.describe("a regeneration kept until the layout settles", function()
	helpers.it("runs from every settled phase", function()
		for _, phase in ipairs({ "paused", "prepared" }) do
			with_kept_request({ initial_phase = phase }, function(_, calls, _, answers)
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(#calls.builds, 1, phase)
				helpers.assert_eq(calls.builds[1].layout, "layout-b", phase)
				helpers.assert_eq(#layout_timers(calls), 0, phase .. ": the event has nothing left to do before the answer")
				helpers.assert_eq(calls.log_count("info", "Deferred"), 0, phase)
				acknowledge(calls)
				assert_answered(answers, true, "resumed", phase)
			end)
		end
		with_remap(nil, function(remap, calls)
			local token = activate(remap, calls)
			calls.change_layout("layout-b")
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			layout_timers(calls)[1]:fire()
			assert_answered(answers, true, "already-active", "active")
			helpers.assert_eq(#calls.builds, 2)
			helpers.assert_eq(calls.status_token, token, "live rules of the settled layout need no fence")
			helpers.assert_eq(#calls.stop_exact_tokens, 0)
		end)
	end)

	helpers.it("runs on a fresh generation when none is left", function()
		for _, phase in ipairs({ "idle", "failed" }) do
			with_kept_request(nil, function(_, calls, _, answers)
				calls.phase, calls.current_token, calls.status_token = phase, nil, nil
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(calls.token_index, 2, phase)
				acknowledge(calls)
				assert_answered(answers, true, "resumed", phase)
			end)
		end
	end)

	helpers.it("waits for a lease that is moving", function()
		for _, phase in ipairs({ "recovering", "fencing", "pausing", "resuming", "starting", "stopping" }) do
			with_kept_request(nil, function(_, calls, _, answers)
				calls.phase = phase
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(#calls.builds, 0, phase)
				helpers.assert_eq(#answers, 0, phase)
				helpers.assert_eq(#layout_timers(calls), 0, phase .. ": the lease wakes it, no timer")
				helpers.assert_eq(calls.log_count("error") + calls.log_count("warn"), 0, phase)
				helpers.assert_eq(calls.log_count("info", "Deferred"), 0, phase .. ": the request waits, not a plain refresh")
				calls.phase = "prepared"
				calls.phase_listener("prepared", calls.status_token)
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(#calls.builds, 1, phase)
				acknowledge(calls)
				assert_answered(answers, true, "resumed", phase)
			end)
		end
	end)

	helpers.it("retries a lease status it cannot read", function()
		for label, status in pairs({
			["raised"] = function() error("status lost") end,
			["no snapshot"] = function() return "prepared", nil end,
			["a word"] = function() return "prepared", "prepared" end,
		}) do
			with_kept_request(nil, function(_, calls, ports, answers)
				local healthy = ports.lease.status
				ports.lease.status = status
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(#answers, 0, label)
				helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (lease-status-unavailable)"), 1, label)
				helpers.assert_eq(calls.log_count("warn"), 1, label .. ": one failure, one retry")
				ports.lease.status = healthy
				layout_timers(calls)[1]:fire()
				acknowledge(calls)
				assert_answered(answers, true, "resumed", label)
			end)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ When It Cannot Run =======
-- =====================================
-- =====================================

helpers.describe("a kept regeneration that can no longer run", function()
	helpers.it("is answered in a phase nothing can start from", function()
		with_kept_request(nil, function(_, calls, _, answers)
			calls.phase = "uninitialized"
			layout_timers(calls)[1]:fire()
			assert_answered(answers, false, "layout-regeneration-unsafe-phase")
			helpers.assert_eq(calls.log_count("error", "reached unsafe lease phase 'uninitialized'"), 1)
			helpers.assert_eq(calls.log_count("info", "Deferred"), 0)
			helpers.assert_eq(#calls.builds, 0)
		end)
	end)

	helpers.it("is answered when the switch went off meanwhile, and the event still runs", function()
		with_remap(nil, function(remap, calls, ports)
			local state = nil
			local build = ports.generator.build_karabiner_json
			ports.generator.build_karabiner_json = function(live, ...) state = live; return build(live, ...) end
			activate(remap, calls)
			calls.change_layout("layout-b")
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			state.enabled = false
			layout_timers(calls)[1]:fire()
			assert_answered(answers, false, "layout-regeneration-intent-cancelled")
			helpers.assert_eq(#calls.builds, 1)
			helpers.assert_eq(calls.log_count("info", "bridge disabled, no redeploy"), 1)
		end)
	end)

	helpers.it("is answered when its own request raises or is refused, and the event still runs", function()
		for label, case in pairs({
			["raised"] = { regenerate = function() error("no generator") end, reason = "layout-regeneration-raised: " },
			["refused"] = { regenerate = function() return false end, reason = "layout-regeneration-request-rejected" },
		}) do
			with_kept_request(nil, function(remap, calls, _, answers)
				remap.regenerate = case.regenerate
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(#answers, 1, label)
				helpers.assert_eq(answers[1].ok, false, label)
				helpers.assert_eq(answers[1].reason:sub(1, #case.reason), case.reason, label)
				helpers.assert_eq(#layout_timers(calls), 1, label .. ": the event is replayed for the shortcuts")
				helpers.assert_eq(layout_timers(calls)[1].delay, 0, label)
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(calls.log_count("info", "exact lease inactive, no redeploy"), 1, label)
			end)
		end
	end)
end)

helpers.describe("what a kept regeneration leaves behind", function()
	helpers.it("leaves the way free for the next one", function()
		with_remap(nil, function(remap, calls, ports)
			local state, on_ready = nil, nil
			local build, start = ports.generator.build_karabiner_json, ports.lease.start_paused
			ports.generator.build_karabiner_json = function(live, ...) state = live; return build(live, ...) end
			ports.lease.start_paused = function(callback) on_ready = callback; return true end
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			calls.change_layout("layout-b")
			state.enabled = false
			on_ready(false, "worker-lost")
			assert_answered(answers, false, "worker-lost")

			state.enabled = true
			ports.lease.start_paused = start
			local on_next, next_answers = recorder()
			helpers.assert_eq(remap.regenerate(on_next), true)
			layout_timers(calls)[1]:fire()
			acknowledge(calls)
			assert_answered(next_answers, true, "resumed")
			helpers.assert_eq(calls.builds[2].layout, "layout-b")
		end)
	end)

	helpers.it("answers its own refusal once, and the event still runs", function()
		with_kept_request(nil, function(_, calls, _, answers)
			calls.next_build_failure = "false"
			layout_timers(calls)[1]:fire()
			assert_answered(answers, false, "generation-failed")
			helpers.assert_eq(#layout_timers(calls), 1)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(calls.log_count("info", "exact lease inactive, no redeploy"), 1)
		end)
	end)
end)





-- =================================================
-- =================================================
-- ======= 3/ A Change During The Activation =======
-- =================================================
-- =================================================

--- Runs a scenario whose activation is caught in one phase.
--- @param phase string "starting", "resuming" or "prepared".
--- @param body function Receives (remap, calls, ports, answers, token).
local function with_activation(phase, body)
	with_remap(nil, function(remap, calls, ports)
		local on_done, answers = recorder()
		local start = ports.lease.start_paused
		if phase == "prepared" then
			ports.lease.start_paused = function(on_ready) calls.answer_start = on_ready; return true end
		end
		remap.regenerate(on_done)
		ports.lease.start_paused = start
		local token = calls.current_token
		if phase == "resuming" then calls.deliver_ready(token) end
		helpers.assert_eq(calls.phase, phase)
		calls.logs = {}
		body(remap, calls, ports, answers, token)
	end)
end

helpers.describe("a layout change during an activation", function()
	helpers.it("stops the generation of the old layout at once and rebuilds", function()
		for _, phase in ipairs({ "starting", "resuming" }) do
			with_activation(phase, function(_, calls, _, answers, token)
				calls.change_layout("layout-b")
				helpers.assert_eq(calls.stop_exact_tokens, { token }, phase)
				helpers.assert_eq(calls.stop_reasons, { "layout_changed_during_activation" }, phase)
				helpers.assert_eq(#answers, 0, phase .. ": the caller is not told about an internal restart")
				helpers.assert_true(calls.log_count("info", "Retained public Karabiner regeneration until layout event 1 settles") > 0, phase)
				helpers.assert_eq(calls.log_count("error"), 0, phase)
				helpers.assert_eq(#layout_timers(calls), 1, phase)
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(calls.builds[2].layout, "layout-b", phase)
				acknowledge(calls)
				assert_answered(answers, true, "resumed", phase)
				helpers.assert_eq(#calls.builds, 2, phase)
			end)
		end
	end)

	helpers.it("stops rules that went live before their answer arrived", function()
		with_activation("resuming", function(_, calls, _, answers, token)
			calls.phase = "active"
			calls.change_layout("layout-b")
			helpers.assert_eq(calls.stop_exact_tokens, { token })
			helpers.assert_eq(#answers, 0)
		end)
	end)

	helpers.it("stops nothing that is inert or not its own", function()
		for label, status in pairs({
			["inert"] = function(token) return "prepared", { token = token, activation_blocked = false } end,
			["another token"] = function() return "active", { token = "another", activation_blocked = false } end,
			["no token"] = function() return "active", { activation_blocked = false } end,
			["no snapshot"] = function() return "active", nil end,
			["status lost"] = function() error("status lost") end,
		}) do
			with_activation("starting", function(_, calls, ports, answers, token)
				ports.lease.status = function() return status(token) end
				calls.change_layout("layout-b")
				helpers.assert_eq(#calls.stop_exact_tokens, 0, label)
				helpers.assert_eq(#answers, 0, label)
			end)
		end
	end)
end)

helpers.describe("a READY answer that comes after the request changed", function()
	helpers.it("never starts the rules of the old layout", function()
		with_activation("prepared", function(_, calls, _, answers, token)
			calls.change_layout("layout-b")
			calls.phase = "paused"
			calls.answer_start(true, "ready-paused")
			helpers.assert_eq(#calls.resume_tokens, 0, "keys resolved for the old layout must not go live")
			helpers.assert_eq(calls.stop_exact_tokens, { token })
			helpers.assert_eq(calls.log_count("error", "layout changed before lease-input preparation: layout-refresh-pending"), 1)
			helpers.assert_eq(#answers, 0, "the request is kept")
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(calls.builds[2].layout, "layout-b")
			acknowledge(calls)
			assert_answered(answers, true, "resumed")
		end)
	end)

	helpers.it("never starts rules the user stopped or the bridge gave up", function()
		for label, decide in pairs({
			["a stop"] = function(remap, calls)
				calls.change_layout("layout-b")
				remap.stop_lease()
			end,
			["a teardown"] = function(remap) remap.revoke("reload") end,
		}) do
			with_activation("prepared", function(remap, calls, ports)
				ports.lease.stop = function() return true end
				decide(remap, calls)
				calls.phase = "paused"
				calls.answer_start(true, "ready-paused")
				helpers.assert_eq(#calls.resume_tokens, 0, label)
				helpers.assert_true(calls.log_count("error", "layout-regeneration-cancelled") > 0, label)
			end)
		end
	end)
end)

helpers.describe("a layout change during an activation that cannot stop yet", function()
	helpers.it("tries the stop again once the layout settled", function()
		for label, stop in pairs({
			["refused"] = function() return false end,
			["raised"] = function() error("no worker") end,
		}) do
			for _, caught in ipairs({
				{ during = "starting", found = "starting" },
				{ during = "resuming", found = "resuming" },
				{ during = "resuming", found = "active" },
			}) do
				with_activation(caught.during, function(_, calls, ports, answers, token)
					local healthy, attempts = ports.lease.stop_exact, {}
					ports.lease.stop_exact = function(stopped, reason)
						attempts[#attempts + 1] = { stopped, reason }
						return stop()
					end
					calls.change_layout("layout-b")
					helpers.assert_eq(calls.log_count("error", "Could not fence in-flight layout-invalidated generation " .. token), 1, label)
					-- Its worker answered: the attempt is over, its generation still lives.
					local pending = caught.during == "starting" and calls.start_callbacks or calls.resume_callbacks
					table.remove(pending, 1).callback(false, "worker-lost")
					helpers.assert_eq(#answers, 0, label .. ": the request is kept")
					calls.phase = caught.found
					attempts = {}
					layout_timers(calls)[1]:fire()
					helpers.assert_eq(attempts[1], { token, "layout_changed_during_activation" }, label)
					helpers.assert_eq(calls.log_count("error", "Could not fence layout-invalidated generation " .. token), 1, label)
					helpers.assert_eq(calls.log_count("warn", "(layout-generation-fence-failed)"), 1, label)
					ports.lease.stop_exact = healthy
					layout_timers(calls)[1]:fire()
					helpers.assert_eq(calls.stop_exact_tokens[#calls.stop_exact_tokens], token, label)
					helpers.assert_eq(calls.log_count("warn", "(layout-generation-fence-failed)"), 1, label)
					helpers.assert_eq(calls.log_count("info", "re-resolved"), 0, label .. ": the event stays with the kept request")
					layout_timers(calls)[1]:fire()
					helpers.assert_eq(calls.builds[#calls.builds].layout, "layout-b", label)
					acknowledge(calls)
					assert_answered(answers, true, "resumed", label)
				end)
			end
		end
	end)

	helpers.it("waits until the caught attempt has ended", function()
		with_activation("prepared", function(_, calls, _, answers)
			calls.change_layout("layout-b")
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(#calls.builds, 1, "two attempts of one request never overlap")
			helpers.assert_eq(#answers, 0)
			helpers.assert_eq(calls.log_count("info", "re-resolved"), 0, "the event stays with the kept request")
			calls.answer_start(false, "worker-lost")
			helpers.assert_eq(#answers, 0)
			helpers.assert_eq(#layout_timers(calls), 1, "the end of the attempt wakes the kept request")
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(calls.builds[2].layout, "layout-b")
			acknowledge(calls)
			assert_answered(answers, true, "resumed")
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 4/ Requests Kept Together =======
-- =========================================
-- =========================================

helpers.describe("two requests kept by one layout change", function()
	helpers.it("become one build, a resume keeping its right to run while paused", function()
		for _, order in ipairs({ { "public", "resume" }, { "resume", "public" } }) do
			with_remap(nil, function(remap, calls)
				local requests = Fixture.capture_requests(remap)
				local answers = {}
				calls.change_layout("layout-b")
				for _, kind in ipairs(order) do
					local on_done, rows = recorder()
					answers[kind] = rows
					helpers.assert_eq((kind == "resume" and remap.resume or remap.regenerate)(on_done), true, kind)
				end
				local resume_capability = nil
				for _, request in ipairs(requests) do resume_capability = resume_capability or request.capability end
				helpers.assert_eq(calls.log_count("debug", "Joined an equivalent " .. order[2] .. " regeneration"), 1)
				calls.script_paused = true
				layout_timers(calls)[1]:fire()
				helpers.assert_true(requests[#requests].capability == resume_capability, "the build runs with the resume's right")
				helpers.assert_eq(#calls.builds, 1, order[1] .. " first")
				acknowledge(calls)
				assert_answered(answers.public, true, "resumed", order[1] .. " first: public")
				assert_answered(answers.resume, true, "resumed", order[1] .. " first: resume")
			end)
		end
	end)

	helpers.it("lose nothing to a third one that is refused", function()
		with_kept_request(nil, function(remap, calls, _, answers)
			local on_refused, refused = recorder()
			helpers.assert_eq(remap.regenerate(on_refused, {}), false)
			assert_answered(refused, false, "invalid-recovery-capability", "the refused one")
			helpers.assert_eq(#answers, 0)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(#calls.builds, 1, "the kept request still runs")
			acknowledge(calls)
			assert_answered(answers, true, "resumed", "the kept one")
		end)
	end)

	helpers.it("are both answered when the change caught both in flight", function()
		with_remap(nil, function(remap, calls)
			local first, first_answers = recorder()
			local second, second_answers = recorder()
			remap.regenerate(first)
			remap.regenerate(second)
			helpers.assert_eq(#calls.builds, 2)
			calls.change_layout("layout-b")
			helpers.assert_eq(#calls.stop_exact_tokens, 1)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(#calls.builds, 3, "one build serves both")
			acknowledge(calls)
			assert_answered(first_answers, true, "resumed")
			assert_answered(second_answers, true, "resumed")
		end)
	end)

	helpers.it("refuse the one that would cross a switch being restored", function()
		with_remap({ defer_disable_stop = true }, function(remap, calls)
			activate(remap, calls)
			local on_disabled, disabled = recorder()
			remap.set_enabled(false, on_disabled)
			calls.change_layout("layout-b")
			calls.fail_disable_stop("transport-lost")
			helpers.assert_eq(#disabled, 0, "the switch waits for its rules to be back")
			local on_resumed, resumed = recorder()
			helpers.assert_eq(remap.resume(on_resumed), false)
			assert_answered(resumed, true, "no-live-lease", "the script resumes without waiting for rules")
			helpers.assert_eq(calls.log_count("warn", "could not be provisioned on resume (layout-refresh-pending)"), 1)
			helpers.assert_true(calls.log_count("error", "A second layout-invalidated regeneration was rejected") > 0)
			layout_timers(calls)[1]:fire()
			acknowledge(calls)
			assert_answered(disabled, false, "transport-lost", "turning the switch off")
			helpers.assert_true(remap.get_enabled())
			helpers.assert_eq(calls.builds[#calls.builds].layout, "layout-b")
		end)
	end)
end)

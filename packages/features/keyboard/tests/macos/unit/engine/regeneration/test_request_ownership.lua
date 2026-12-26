--- tests/unit/keyboard/engine/regeneration/test_request_ownership.lua

--- ==============================================================================
--- MODULE: Regeneration Request Ownership Tests
--- DESCRIPTION:
--- Pins who owns a regeneration while it is under way. Requests that cannot
--- start yet are kept, joined and answered once; an automatic recovery that the
--- user, the layout or a newer generation overtook must not start its rules, and
--- a generation the user activated by hand ends the recovery it makes useless.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local acknowledge = Fixture.acknowledge
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local layout_timers = Fixture.layout_timers
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

--- Loses the generation in force and lets the automatic recovery deploy the next.
--- @param remap table Real remap coordinator.
--- @param calls table Observations of the scenario.
--- @return string token Exact token the recovery is starting.
local function start_recovery(remap, calls)
	activate(remap, calls)
	calls.fail_generation()
	helpers.assert_true(calls.drain_until(function() return calls.phase == "starting" end),
		"a lost generation is replaced without the user")
	calls.logs = {}
	return calls.current_token
end





-- ================================
-- ================================
-- ======= 1/ Requests Kept =======
-- ================================
-- ================================

helpers.describe("requests that wait for the guardian", function()
	--- Runs a scenario whose guardian answers when the test says so.
	--- @param body function Receives (remap, calls, answer).
	local function with_silent_guardian(body)
		with_remap({ guardian_status = "ready" }, function(remap, calls, ports)
			local answer = nil
			ports.lease.probe_guardian_status = function(callback)
				answer = callback
				return { terminate = function() return true end }
			end
			body(remap, calls, function(status) answer(status) end)
		end)
	end

	helpers.it("are accepted, joined and built once it is ready", function()
		with_silent_guardian(function(remap, calls, answer)
			local first, first_answers = recorder()
			local second, second_answers = recorder()
			helpers.assert_eq(remap.regenerate(first), true)
			helpers.assert_eq(remap.regenerate(second), true)
			helpers.assert_eq(remap.regenerate(), true)
			helpers.assert_eq(#calls.builds, 0, "nothing is built without the guardian's proof")
			helpers.assert_eq(calls.log_count("debug", "Retaining public Karabiner regeneration"), 3)
			answer("ready")
			helpers.assert_eq(#calls.builds, 1, "three requests, one build")
			acknowledge(calls)
			assert_answered(first_answers, true, "resumed", "the first caller")
			assert_answered(second_answers, true, "resumed", "the second caller")
		end)
	end)

	helpers.it("move behind a layout change that came first, and are still answered", function()
		with_silent_guardian(function(remap, calls, answer)
			local first, first_answers = recorder()
			local second, second_answers = recorder()
			remap.regenerate(first)
			calls.change_layout("layout-b")
			remap.regenerate(second)
			answer("ready")
			helpers.assert_eq(#calls.builds, 0)
			helpers.assert_true(calls.fire_next_async_timer())
			answer("ready")
			helpers.assert_eq(#calls.builds, 1)
			acknowledge(calls)
			assert_answered(first_answers, true, "resumed", "the guardian's")
			assert_answered(second_answers, true, "resumed", "the layout's")
		end)
	end)

	helpers.it("name whose request is kept", function()
		with_remap({ guardian_status = "ready", enabled = false }, function(remap, calls)
			remap.set_enabled(true, function() end)
			helpers.assert_eq(calls.log_count("debug", "Retaining enable Karabiner regeneration"), 1)
			acknowledge(calls)
			calls.logs = {}
			remap.resume()
			helpers.assert_eq(calls.log_count("debug", "Retaining resume Karabiner regeneration"), 1)
		end)
	end)
end)

helpers.describe("requests that wait for the layout", function()
	helpers.it("join the one already waiting and hear its result", function()
		with_remap(nil, function(remap, calls)
			calls.change_layout("layout-b")
			local first, first_answers = recorder()
			local second, second_answers = recorder()
			helpers.assert_eq(remap.regenerate(first), true)
			helpers.assert_eq(calls.log_count("info", "retained until layout event 1 settles before build"), 1)
			helpers.assert_eq(remap.regenerate(second), true)
			helpers.assert_eq(remap.regenerate(), true)
			helpers.assert_eq(calls.log_count("info", "joined the public regeneration retained"), 2)
			helpers.assert_eq(#calls.builds, 0, "no rules are built for a layout that is still moving")
			helpers.assert_true(calls.fire_next_async_timer())
			helpers.assert_eq(#calls.builds, 1)
			helpers.assert_eq(calls.builds[1].layout, "layout-b")
			acknowledge(calls)
			assert_answered(first_answers, true, "resumed", "the first caller")
			assert_answered(second_answers, true, "resumed", "the second caller")
		end)
	end)

	helpers.it("are refused once that layout never settled", function()
		with_remap({ layout_timer_failures = 10 }, function(remap, calls)
			calls.change_layout("layout-b")
			local on_done, answers = recorder()
			helpers.assert_eq(remap.regenerate(on_done), false)
			assert_answered(answers, false, "layout-refresh-exhausted")
			helpers.assert_eq(calls.log_count("error", "layout event 1 exhausted its settle barrier"), 1)
			helpers.assert_eq(#calls.builds, 0)
			calls.remaining_layout_timer_failures = 0
			calls.change_layout("layout-c")
			local again, again_answers = recorder()
			helpers.assert_eq(remap.regenerate(again), true, "a new layout event reopens the way")
			helpers.assert_true(calls.fire_next_async_timer())
			acknowledge(calls)
			assert_answered(again_answers, true, "resumed")
			helpers.assert_eq(calls.builds[1].layout, "layout-c")
		end)
	end)

	helpers.it("are answered when the user stops the lease instead", function()
		with_remap(nil, function(remap, calls)
			calls.change_layout("layout-b")
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			remap.stop_lease()
			assert_answered(answers, false, "explicit-lease-stop-requested")
			for _ = 1, 5 do calls.fire_next_async_timer() end
			helpers.assert_eq(#calls.builds, 0, "a canceled request never deploys")
		end)
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 2/ Recovery Overtaken By Others =======
-- ===============================================
-- ===============================================

helpers.describe("an automatic recovery about to start its rules", function()
	helpers.it("starts them when nothing changed meanwhile, and ends", function()
		with_remap(nil, function(remap, calls)
			local token = start_recovery(remap, calls)
			acknowledge(calls)
			helpers.assert_eq(calls.status_token, token)
			helpers.assert_eq(calls.log_count("info", "auto-recovery completed with a fresh generation"), 1)
			helpers.assert_eq(calls.log_count("debug", "activated-manually"), 0)
		end)
	end)

	helpers.it("fences its generation when another one settled", function()
		with_remap(nil, function(remap, calls)
			local token = start_recovery(remap, calls)
			calls.phase_listener("active", "another generation")
			calls.deliver_ready(token)
			helpers.assert_eq(#calls.resume_tokens, 1, "only the first generation was ever resumed")
			helpers.assert_eq(calls.stop_exact_tokens, { token })
			helpers.assert_eq(calls.log_count("error", "lease-recovery-cancelled"), 2)
		end)
	end)

	helpers.it("keeps its generation paused when the user paused meanwhile", function()
		for label, pause in pairs({
			["the script"] = function(calls) calls.script_paused = true end,
			["the lease"] = function(calls, ports)
				ports.lease.status = function()
					return calls.phase, { token = calls.status_token, activation_blocked = true }
				end
			end,
			["the lease, script unreadable"] = function(calls, ports)
				ports.lease.status = function()
					return calls.phase, { token = calls.status_token, activation_blocked = true }
				end
				calls.pause_queries_until_failure = 2
			end,
		}) do
			with_remap(nil, function(remap, calls, ports)
				local token = start_recovery(remap, calls)
				remap.pause()
				calls.logs = {}
				pause(calls, ports)
				calls.deliver_ready(token)
				helpers.assert_eq(#calls.stop_exact_tokens, 0, label .. ": inert rules need no fence")
				helpers.assert_eq(calls.phase, "paused", label)
				helpers.assert_eq(calls.log_count("success", "remained PAUSED for the latest user intent"), 1, label)
				helpers.assert_eq(calls.log_count("error", "Cancelled Karabiner lease recovery pause-state query failed"),
					label == "the lease, script unreadable" and 1 or 0, label)
			end)
		end
	end)
end)

helpers.describe("an automatic recovery that must not start its rules", function()
	helpers.it("fences a canceled generation whose pause is not proven", function()
		for label, final in pairs({
			["another token"] = function() return "paused", { token = "another", activation_blocked = true } end,
			["not blocked"] = function(token) return "paused", { token = token, activation_blocked = false } end,
			["already live"] = function(token) return "active", { token = token, activation_blocked = true } end,
			["status lost"] = function() error("status lost") end,
			["no snapshot"] = function() return "paused", nil end,
		}) do
			with_remap(nil, function(remap, calls, ports)
				local token = start_recovery(remap, calls)
				remap.pause()
				local before_hook = true
				ports.shortcuts.is_paused = function()
					-- Read once to choose the paused activation, then once by the
					-- recovery's own proof, whose lease answers are `final`'s.
					if not before_hook then
						ports.lease.status = function() return final(token) end
					end
					before_hook = false
					return false
				end
				ports.lease.status = function()
					return "paused", { token = token, activation_blocked = true }
				end
				calls.deliver_ready(token)
				helpers.assert_eq(calls.log_count("success", "remained PAUSED"), 0, label)
				helpers.assert_eq(calls.log_count("error", "lease-recovery-cancelled") >= 1, true, label)
			end)
		end
	end)

	helpers.it("waits for a layout that changed, and gives up on one that never settles", function()
		for label, case in pairs({
			["settling"] = { failures = 0, reason = "layout-refresh-pending" },
			["exhausted"] = { failures = 10, reason = "layout-refresh-exhausted" },
		}) do
			with_remap(nil, function(remap, calls)
				local token = start_recovery(remap, calls)
				calls.remaining_layout_timer_failures = case.failures
				calls.change_layout("layout-b")
				calls.deliver_ready(token)
				helpers.assert_eq(#calls.resume_tokens, 1, label .. ": stale rules are never resumed")
				helpers.assert_eq(calls.log_count("warn", "attempt 1 failed: " .. case.reason), 1, label)
			end)
		end
	end)
end)

helpers.describe("a generation lost after a layout nobody could read", function()
	helpers.it("is still replaced: remapping must not stay off", function()
		with_remap(nil, function(remap, calls)
			activate(remap, calls)
			calls.remaining_layout_timer_failures = 4
			calls.change_layout("layout-b")
			helpers.assert_eq(calls.log_count("error", "layout refresh exhausted"), 1)
			calls.fail_generation()
			helpers.assert_true(calls.drain_until(function() return calls.phase == "starting" end))
			acknowledge(calls)
			helpers.assert_eq(calls.log_count("info", "auto-recovery completed"), 1)
		end)
	end)
end)

helpers.describe("a generation the user activates by hand", function()
	helpers.it("ends the recovery that was going to retry the same one", function()
		with_remap(nil, function(remap, calls)
			activate(remap, calls)
			calls.fail_generation()
			calls.next_build_failure = "false"
			helpers.assert_true(calls.drain_until(function() return calls.log_count("warn", "attempt 1 failed") == 1 end))
			local on_done, answers = recorder()
			helpers.assert_eq(remap.regenerate(on_done), true)
			acknowledge(calls)
			assert_answered(answers, true, "resumed")
			helpers.assert_eq(calls.log_count("debug", "owned-generation-activated-manually"), 1)
			local builds = #calls.builds
			for _ = 1, 10 do calls.fire_next_async_timer() end
			helpers.assert_eq(#calls.builds, builds, "no retry may replace the user's generation")
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ Requests Kept Together =======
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
				helpers.assert_eq(remap.resume(), true)
				helpers.assert_eq(calls.log_count("info", "joined the resume regeneration"), 1, "one request is kept, the resume's")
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
		with_remap(nil, function(remap, calls)
			calls.change_layout("layout-b")
			local on_kept, answers = recorder()
			remap.regenerate(on_kept)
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
end)

helpers.describe("two requests one layout change caught together", function()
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

	helpers.it("gain no right to run while paused from being kept together", function()
		with_remap(nil, function(remap, calls)
			local first, first_answers = recorder()
			local second, second_answers = recorder()
			remap.regenerate(first)
			remap.regenerate(second)
			calls.change_layout("layout-b")
			calls.script_paused = true
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(#calls.builds, 2, "nobody asked to build under the pause")
			assert_answered(first_answers, false, "script-paused")
			assert_answered(second_answers, false, "script-paused")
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

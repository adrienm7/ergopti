--- tests/unit/keyboard/engine/guardian_recovery/test_guardian_wait_callers.lua

--- ==============================================================================
--- MODULE: Callers of a Guardian Wait
--- DESCRIPTION:
--- A rebuild waits for the remap guardian without a deadline, so whoever asked
--- for it must still get one answer: at once when they need no Karabiner rule,
--- the reason when something cancels the wait, the build's own result otherwise.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local RecoveryProbe = require("tests.support.keyboard.recovery_probe")
local count_logs = fixture.count_logs

local CONFIG = "keyboard.engine.runtime.config"

--- Returns a callback and the list its answers land in.
local function recorder()
	local answers = {}
	return function(ok, reason) answers[#answers + 1] = tostring(ok) .. ":" .. tostring(reason) end, answers
end

--- Checks every answer a caller got, in order.
local function assert_answers(answers, ...)
	helpers.assert_eq(table.concat(answers, " "), table.concat({ ... }, " "))
end

--- Runs a body over an idle engine whose guardian answers when the test says so.
local function with_engine(options, body)
	options.initial_phase = options.initial_phase or "idle"
	options.guardian_status, options.guardian_probe_deferred = "ready", true
	fixture.with_remap(options, function(remap, calls)
		body(remap, calls, RecoveryProbe.attach())
	end)
end





-- ==================================
-- ==================================
-- ======= 1/ Asking Together =======
-- ==================================
-- ==================================

helpers.describe("callers that ask while the guardian is awaited", function()
	helpers.it("share one question, one build and one answer when they want the same", function()
		with_engine({}, function(remap, calls, probe)
			local on_first, first = recorder()
			local on_second, second = recorder()
			helpers.assert_eq(remap.regenerate(on_first), true)
			helpers.assert_eq(remap.regenerate(on_second), true)
			probe.expect("ask:probe", "arm:2.0")
			helpers.assert_eq(count_logs(calls, "info", "joined the one waiting for its guardian proof"), 1)

			calls.deliver_guardian_probe("ready")
			helpers.assert_eq(calls.builds, 1)
			calls.deliver_ready()
			calls.deliver_resumed()
			assert_answers(first, "true:resumed")
			assert_answers(second, "true:resumed")
			helpers.assert_eq(calls.builds, 1)
		end)
	end)

	helpers.it("still share it while the next question waits", function()
		with_engine({}, function(remap, calls, probe)
			local on_first, first = recorder()
			local on_second, second = recorder()
			remap.regenerate(on_first)
			calls.deliver_guardian_probe("unavailable")
			probe.take()
			helpers.assert_eq(remap.regenerate(on_second), true)
			probe.expect()
			probe.fire()
			calls.deliver_guardian_probe("ready")
			calls.deliver_ready()
			calls.deliver_resumed()
			assert_answers(first, "true:resumed")
			assert_answers(second, "true:resumed")
			helpers.assert_eq(calls.builds, 1)
		end)
	end)

	helpers.it("each keep their own rebuild when they want different things", function()
		with_engine({}, function(remap, calls, probe)
			local on_public, public = recorder()
			local on_resume, resume = recorder()
			remap.regenerate(on_public)
			remap.resume(on_resume)
			probe.expect("ask:probe", "arm:2.0")
			helpers.assert_eq(count_logs(calls, "info", "joined the one waiting"), 0)
			local attempts = probe.hold_attempts(remap)
			calls.deliver_guardian_probe("ready")
			probe.expect("cancel:2.0", "attempt", "attempt")
			helpers.assert_eq(attempts[1].arguments[3].intent, "public")
			helpers.assert_eq(attempts[2].arguments[3].intent, "resume")
			helpers.assert_true(attempts[2].arguments[2] == attempts[2].arguments[3].capability)
			helpers.assert_true(attempts[1].arguments[4] == attempts[2].arguments[4],
				"both carry the same proof")
			helpers.assert_nil(attempts[1].arguments[1], "their callers are kept, not passed again")
			assert_answers(public)
			assert_answers(resume)
		end)
	end)

	helpers.it("start a new question once the first wait went through", function()
		with_engine({}, function(remap, calls, probe)
			remap.regenerate()
			local attempts, regenerate = nil, remap.regenerate
			attempts = probe.hold_attempts(remap)
			calls.deliver_guardian_probe("ready")
			helpers.assert_eq(#attempts, 1)
			probe.take()
			helpers.assert_eq(regenerate(), true)
			probe.expect("ask:probe", "arm:2.0")
		end)
	end)
end)





-- =====================================================
-- =====================================================
-- ======= 2/ A Rebuild the Guardian Let Through =======
-- =====================================================
-- =====================================================

helpers.describe("a rebuild the guardian let through", function()
	for _, case in ipairs({
		{ "raises", function() error("synthetic-rebuild-failure") end, "guardian-ready-regeneration-raised: ",
			"synthetic-rebuild-failure" },
		{ "is refused", function() return false end, "guardian-ready-regeneration-rejected" },
		{ "answers nothing", function() return nil end, "guardian-ready-regeneration-rejected" },
		{ "refuses with its own reason", function(_, _, context)
			context:settle(false, "synthetic-reason")
			return false
		end, "synthetic-reason" },
	}) do
		helpers.it("answers once when it " .. case[1], function()
			with_engine({}, function(remap, calls)
				local on_done, answers = recorder()
				remap.regenerate(on_done)
				remap.regenerate = case[2]
				calls.deliver_guardian_probe("ready")
				helpers.assert_eq(#answers, 1)
				helpers.assert_true(answers[1]:find("false:" .. case[3], 1, true) == 1, answers[1])
				if case[4] then helpers.assert_true(answers[1]:find(case[4], 1, true) ~= nil, answers[1]) end
			end)
		end)
	end

	helpers.it("answers later when it is accepted", function()
		with_engine({}, function(remap, calls)
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			remap.regenerate = function() return true end
			calls.deliver_guardian_probe("ready")
			assert_answers(answers)
		end)
	end)

	helpers.it("is not run again for a caller already answered", function()
		with_engine({}, function(remap, calls)
			local on_public, public = recorder()
			remap.regenerate(on_public)
			remap.resume()
			local ran = {}
			remap.regenerate = function(_, _, context)
				ran[#ran + 1] = context.intent
				if context.intent == "public" then remap.pause() end
				return true
			end
			calls.deliver_guardian_probe("ready")
			-- The pause that arrived with the first rebuild finds no wait to cancel.
			helpers.assert_eq(table.concat(ran, " "), "public resume")
			assert_answers(public)
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ A Wait That Is Canceled =======
-- ==========================================
-- ==========================================

helpers.describe("a guardian wait that is canceled", function()
	for _, case in ipairs({
		{ "a pause", function(remap) remap.pause() end, "script-pause-requested", "false:script-pause-requested" },
		{ "a stop", function(remap) remap.stop_lease() end, "explicit-lease-stop-requested",
			"false:explicit-lease-stop-requested" },
		{ "a reload", function(remap) remap.revoke("synthetic-reload") end, "lease-revocation-requested" },
		{ "a teardown", function(remap) remap.teardown_local() end, "local-teardown" },
	}) do
		for _, asked in ipairs({ true, false }) do
			helpers.it("by " .. case[1] .. " answers everyone why" .. (asked and "" or ", between two questions"), function()
				with_engine({}, function(remap, calls, probe)
					local on_public, public = recorder()
					local on_resume, resume = recorder()
					remap.regenerate(on_public)
					if asked then remap.resume(on_resume) else calls.deliver_guardian_probe("unavailable") end
					probe.take()
					case[2](remap)
					if asked then probe.expect("cancel:2.0", "give-up") else probe.expect("cancel:3.0") end
					assert_answers(public, "false:" .. case[3])
					if asked and case[4] then assert_answers(resume, case[4]) end
					helpers.assert_eq(#resume, asked and 1 or 0)

					calls.deliver_guardian_probe("ready")
					probe.fire(asked and 2.0 or 3.0, true)
					probe.expect()
					helpers.assert_eq(calls.builds, 0)
					helpers.assert_eq(#public, 1)
				end)
			end)
		end
	end
end)





-- =================================================
-- =================================================
-- ======= 4/ Who Need Not Wait for Approval =======
-- =================================================
-- =================================================

helpers.describe("a guardian that is not ready", function()
	for _, case in ipairs({ { "requires_approval", "requires_approval" }, { nil, "probe-failed" } }) do
		local status, named = case[1], case[2]

		helpers.it("lets a script without a live lease resume (" .. named .. ")", function()
			with_engine({ paused = true }, function(remap, calls, probe)
				local on_resume, resume = recorder()
				local on_public, public = recorder()
				remap.resume(on_resume)
				assert_answers(resume)
				calls.deliver_guardian_probe(status, "synthetic-detail")
				assert_answers(resume, "true:no-live-lease")
				helpers.assert_eq(count_logs(calls, "warn", "on resume (guardian-" .. named .. ")"), 1)

				-- The lease itself is still wanted.
				calls.script_paused = false
				remap.regenerate(on_public)
				probe.fire(3.0)
				calls.deliver_guardian_probe("ready")
				calls.deliver_ready()
				-- Both rebuilds share the one lease that just became ready.
				table.remove(calls.start_callbacks, 1).callback(true, "ready-paused")
				calls.deliver_resumed()
				assert_answers(resume, "true:no-live-lease")
				assert_answers(public, "true:resumed")
			end)
		end)

		helpers.it("keeps a script with a paused lease waiting (" .. named .. ")", function()
			with_engine({ initial_phase = "paused", paused = true }, function(remap, calls)
				local on_resume, resume = recorder()
				remap.resume(on_resume)
				calls.deliver_guardian_probe(status, "synthetic-detail")
				assert_answers(resume)
			end)
		end)

		helpers.it("saves the switch being turned on, for when it is ready (" .. named .. ")", function()
			with_engine({ enabled = false }, function(remap, calls, probe)
				local on_enabled, enabled = recorder()
				remap.set_enabled(true, on_enabled)
				calls.input_source_callback("layout-b")
				calls.latest_layout_timer():fire()
				local waiting = #calls.hs_timers
				helpers.assert_eq(remap.get_enabled(), false)
				calls.deliver_guardian_probe(status, "synthetic-detail")
				assert_answers(enabled, "true:persisted-guardian-" .. named)
				helpers.assert_eq(remap.get_enabled(), true)
				helpers.assert_eq(count_logs(calls, "info", "once the remap guardian is ready (" .. named .. ")"), 1)
				helpers.assert_eq(#calls.hs_timers, waiting + 1, "the layout that changed meanwhile is taken up")

				probe.fire(3.0)
				local attempts = probe.hold_attempts(remap)
				calls.deliver_guardian_probe("ready")
				helpers.assert_eq(#attempts, 1)
				local context = attempts[1].arguments[3]
				helpers.assert_eq(context.intent, "public")
				helpers.assert_nil(attempts[1].arguments[2])
				context:settle(true, "resumed")
				assert_answers(enabled, "true:persisted-guardian-" .. named)
			end)
		end)
	end
end)

helpers.describe("a guardian that is not ready", function()
	helpers.it("stops asking for a switch that could not be saved", function()
		with_engine({ enabled = false }, function(remap, calls, probe)
			package.loaded[CONFIG].save_user_config = function() return false end
			local on_enabled, enabled = recorder()
			remap.set_enabled(true, on_enabled)
			probe.take()
			calls.deliver_guardian_probe("unavailable")
			assert_answers(enabled, "false:persistence-failed")
			helpers.assert_eq(remap.get_enabled(), false)
			local seen = probe.take()
			helpers.assert_eq(table.concat(seen, " "), "cancel:2.0 arm:3.0 cancel:3.0")
			probe.fire(3.0, true)
			probe.expect()
		end)
	end)

	helpers.it("saves a settings edit at once, and says when it deploys", function()
		for _, first in ipairs({ true, false }) do
			with_engine({}, function(remap, calls, probe)
				local on_public, public = recorder()
				local on_edit, edit = recorder()
				remap.regenerate(on_public)
				if not first then calls.deliver_guardian_probe("unavailable") end
				helpers.assert_eq(remap.reset_to_defaults(on_edit), true)
				if first then
					assert_answers(edit)
					calls.deliver_guardian_probe("unavailable")
				end
				assert_answers(edit, "true:persisted-guardian-unavailable")
				helpers.assert_eq(count_logs(calls, "info", "it deploys once the remap guardian is ready"), 1)
				helpers.assert_eq(remap.settings_pending(), false)

				probe.fire(3.0)
				calls.deliver_guardian_probe("ready")
				helpers.assert_eq(calls.builds, 1)
				calls.deliver_ready()
				calls.deliver_resumed()
				assert_answers(public, "true:resumed")
				assert_answers(edit, "true:persisted-guardian-unavailable")
				helpers.assert_eq(count_logs(calls, "warn", "duplicate"), 0, "the build has no second answer for it")
			end)
		end
	end)

	for _, case in ipairs({
		{ "a pause", function(remap) remap.pause() end, "persisted-script-paused", "when the script resumes" },
		{ "a stop", function(remap) remap.stop_lease() end, "persisted-lease-stopped", "when the lease starts again" },
		{ "a reload", function(remap) remap.revoke("synthetic-reload") end, "persisted-lifecycle-ending",
			"at the next launch" },
		{ "a teardown", function(remap) remap.teardown_local() end, "persisted-lifecycle-ending", "at the next launch" },
	}) do
		helpers.it("does not lose a settings edit to " .. case[1], function()
			with_engine({}, function(remap, calls)
				local on_edit, edit = recorder()
				helpers.assert_eq(remap.reset_to_defaults(on_edit), true)
				assert_answers(edit)
				case[2](remap)
				assert_answers(edit, "true:" .. case[3])
				helpers.assert_eq(count_logs(calls, "info", "it deploys " .. case[4]), 1)
				helpers.assert_eq(calls.saves, 1)
			end)
		end)
	end
end)





-- ===============================================
-- ===============================================
-- ======= 5/ Whether the Guardian Matters =======
-- ===============================================
-- ===============================================

helpers.describe("the guardian question of a launch", function()
	--- Rebuilds under one exported launcher status.
	local function rebuild_with(getenv, check)
		fixture.with_remap({ initial_phase = "idle", guardian_probe_deferred = true }, function(remap, calls)
			local previous = os.getenv
			os.getenv = function(name)
				if name == "ERGOPTI_REMAP_GUARDIAN_STATUS" then return getenv() end
				return previous(name)
			end
			remap.regenerate()
			os.getenv = previous
			check(calls)
		end)
	end

	for _, unset in ipairs({ false, "" }) do
		helpers.it("is skipped outside the application (" .. tostring(unset) .. ")", function()
			rebuild_with(function() return unset or nil end, function(calls)
				helpers.assert_eq(calls.guardian_probe_count, 0)
				helpers.assert_eq(calls.builds, 1)
			end)
		end)
	end

	for _, case in ipairs({
		{ "requires_approval", function() return "requires_approval" end, nil },
		{ "a status that is no text", function() return 7 end, "had a non-string value" },
		{ "an unreadable environment", function() error("synthetic-environment-failure") end,
			"synthetic-environment-failure" },
	}) do
		helpers.it("is asked with " .. case[1], function()
			rebuild_with(case[2], function(calls)
				helpers.assert_eq(calls.guardian_probe_count, 1)
				helpers.assert_eq(calls.builds, 0)
				helpers.assert_eq(count_logs(calls, "error", "exact native guardian probe"), case[3] and 1 or 0)
				if case[3] then helpers.assert_eq(count_logs(calls, "error", case[3]), 1) end
			end)
		end)
	end
end)

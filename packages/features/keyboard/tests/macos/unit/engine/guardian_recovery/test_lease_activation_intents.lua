--- tests/unit/keyboard/engine/guardian_recovery/test_lease_activation_intents.lua

--- ==============================================================================
--- MODULE: Lease Activation Intents
--- DESCRIPTION:
--- What the user does while a lease starts decides how it ends: a pause keeps it
--- paused, turning Karabiner on is saved before the rules go live, a new layout
--- drops it, and callers asking together share one start.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local Probe = require("tests.support.keyboard.lease_inputs_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

local LEASE = "keyboard.adapters.karabiner.lease_controller"
local CONFIG = "keyboard.engine.runtime.config"
local PATHS = "settings.engine.paths"
local MOUNT, RELEASE, ENDED = Probe.MOUNT, Probe.RELEASE, Probe.ENDED
local MOUNTED = Probe.join(ENDED, MOUNT, "classifier.refresh")
local FAILED = "lease-input-start-failed"
local PAUSED = "ready-paused-by-user-intent"

--- Checks the only answer the caller got.
local function assert_answer(answers, ok, reason)
	helpers.assert_eq(#answers, 1)
	helpers.assert_eq(answers[1].ok, ok)
	helpers.assert_eq(answers[1].reason, reason)
end

--- Makes every status answer say that a pause waits for its turn.
local function block_activation()
	local double = package.loaded[LEASE]
	local status = double.status
	double.status = function(...)
		local phase, snapshot = status(...)
		snapshot.activation_blocked = true
		return phase, snapshot
	end
end





-- ====================================
-- ====================================
-- ======= 1/ A Pause Meanwhile =======
-- ====================================
-- ====================================

local PAUSES = {
	{ "the script was paused", function(calls) calls.script_paused = true end },
	{ "a pause is waiting", block_activation },
}
-- Pause states no one can read as a pause.
local NOT_PAUSES = {
	{ "answers something else than true", function(calls) calls.shortcuts.is_paused = function() return "yes" end end },
	{ "cannot be asked", function(calls) calls.shortcuts.is_paused = nil end },
	{ "is not a module", function() package.loaded["shortcuts.engine"] = false end },
}

helpers.describe("a pause while a lease starts", function()
	for _, pause in ipairs(PAUSES) do
		helpers.it("keeps it paused without inputs when " .. pause[1], function()
			for _, opening in ipairs({ "public", "enable" }) do
				Probe.with_started_lease(opening, function(calls, probe, answers, remap)
					pause[2](calls)
					calls.deliver_ready()
					probe.expect(ENDED, ENDED)
					assert_answer(answers, true, PAUSED)
					helpers.assert_eq(#probe.fences, 0)
					helpers.assert_eq(remap.get_enabled(), true)
				end)
			end
		end)

		helpers.it("does not stop the resume that ends it when " .. pause[1], function()
			Probe.with_started_lease("resume", function(calls, probe)
				pause[2](calls)
				calls.deliver_ready()
				probe.expect(MOUNTED, "resume")
			end)
		end)
	end

	for _, state in ipairs(NOT_PAUSES) do
		helpers.it("is not assumed when the pause state " .. state[1], function()
			Probe.with_started_lease("public", function(calls, probe)
				state[2](calls)
				local required = require
				_G.require = function(name)
					if name == "shortcuts.engine" then return package.loaded[name] or nil end
					return required(name)
				end
				local ok, err = pcall(calls.deliver_ready)
				_G.require = required
				helpers.assert_true(ok, err)
				probe.expect(MOUNTED, "resume")
			end)
		end)
	end

	helpers.it("that cannot be read fences the lease before any input", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			calls.pause_query_failures_remaining = 1
			calls.deliver_ready()
			probe.expect(ENDED, "fence", ENDED, ENDED)
			assert_answer(answers, false, FAILED)
			helpers.assert_eq(count_logs(calls, "error", "input startup failed: script pause-state query failed: "), 1)
			helpers.assert_eq(count_logs(calls, "error", "synthetic-pause-query-failure"), 1)
		end)
	end)

	helpers.it("releases the inputs a live rebuild finds paused", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local probe = Probe.attach(calls)
			probe.go_live(remap)
			calls.phase = "paused"
			package.loaded[LEASE].start_paused = function(on_done) on_done(true, "already-paused") return true end
			block_activation()
			local status = package.loaded[LEASE].status
			local asked = 0
			package.loaded[LEASE].status = function(...)
				asked = asked + 1
				local phase, snapshot = status(...)
				-- The rebuild is admitted before the pause arrives.
				if asked <= 2 then snapshot.activation_blocked = false end
				return phase, snapshot
			end
			assert_answer(probe.regenerate(remap), true, PAUSED)
			probe.expect("classifier.clear", RELEASE)
		end)
	end)
end)





-- ==============================================
-- ==============================================
-- ======= 2/ Turning Karabiner On, Saved =======
-- ==============================================
-- ==============================================

local SAVE_FAULTS = {
	{ "refused", function() package.loaded[CONFIG].save_user_config = function() return false end end,
		"persistence-failed", "persistence-failed" },
	{ "impossible", function() package.loaded[PATHS].get = function() error("synthetic-path-failure") end end,
		"synthetic-path-failure", FAILED },
}

helpers.describe("the switch being turned on", function()
	helpers.it("is saved before the rules go live, and only then", function()
		Probe.with_started_lease("enable", function(calls, _, answers, remap)
			helpers.assert_eq(remap.get_enabled(), false)
			calls.deliver_ready()
			helpers.assert_eq(remap.get_enabled(), true)
			helpers.assert_eq(#answers, 0, "it is on once the lease answers")
			calls.deliver_resumed()
			assert_answer(answers, true, "resumed")
		end)
	end)

	for _, fault in ipairs(SAVE_FAULTS) do
		local label, apply, cause, reason = table.unpack(fault)
		helpers.it("sends no rule live when saving it is " .. label, function()
			Probe.with_started_lease("enable", function(calls, probe, answers, remap)
				apply()
				calls.deliver_ready()
				local seen = table.concat(probe.take(), " ")
				local expected = table.concat(Probe.join(MOUNTED, "fence", "classifier.clear", RELEASE), " ")
				helpers.assert_eq(seen:sub(1, #expected), expected)
				helpers.assert_true(not seen:find("resume", 1, true), "no rule may go live")
				assert_answer(answers, false, reason)
				helpers.assert_eq(remap.get_enabled(), false)
				helpers.assert_eq(count_logs(calls, "error", "input startup failed: pre-resume commit failed: "
					.. (cause == "persistence-failed" and cause or "")), 1)
				helpers.assert_true(count_logs(calls, "error", cause) >= 1)
			end)
		end)

		helpers.it("is refused under a pause when saving it is " .. label, function()
			Probe.with_started_lease("enable while paused", function(calls, probe, answers, remap)
				apply()
				calls.deliver_ready()
				helpers.assert_true(table.concat(probe.take(), " "):find(
					table.concat(Probe.join(ENDED, "fence", ENDED), " "), 1, true) == 1)
				assert_answer(answers, false, FAILED)
				helpers.assert_eq(probe.fences[1].reason, "lease_input_bind_failed")
				helpers.assert_eq(remap.get_enabled(), false)
				helpers.assert_eq(count_logs(calls, "error", "input startup failed: paused activation commit failed: "
					.. (cause == "persistence-failed" and cause or "")), 1)
				helpers.assert_true(count_logs(calls, "error", cause) >= 1)
			end)
		end)
	end

	helpers.it("is saved under a pause too", function()
		Probe.with_started_lease("enable while paused", function(calls, probe, answers, remap)
			calls.deliver_ready()
			probe.expect(ENDED, ENDED)
			assert_answer(answers, true, PAUSED)
			helpers.assert_eq(remap.get_enabled(), true)
			helpers.assert_eq(#probe.fences, 0)
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ A New Layout Meanwhile =======
-- =========================================
-- =========================================

helpers.describe("a layout change while a lease starts", function()
	for _, opening in ipairs({ "public", "resume", "enable" }) do
		helpers.it("drops it before its inputs (" .. opening .. ")", function()
			Probe.with_started_lease(opening, function(calls, probe, answers)
				calls.defer_stop_exact = true
				calls.input_source_callback("layout-b")
				probe.expect("fence")
				calls.deliver_ready()
				probe.expect(ENDED, "fence", ENDED)
				helpers.assert_eq(probe.fences[2].reason, "lease_input_bind_failed")
				helpers.assert_eq(#answers, 0, "the caller waits for the new layout's build")
				helpers.assert_eq(count_logs(calls, "error",
					"layout changed before lease-input preparation: layout-refresh-pending"), 1)
				helpers.assert_eq(count_logs(calls, "error", "activation failed: layout-refresh-pending"), 1)
			end)
		end)

		helpers.it("drops it once mounted, before its rules go live (" .. opening .. ")", function()
			Probe.with_started_lease(opening, function(calls, probe, answers)
				probe.faults["classifier.refresh"] = function(refresh, ...)
					calls.input_source_callback("layout-b")
					return refresh(...)
				end
				calls.deliver_ready()
				probe.expect(MOUNTED, "fence", "classifier.clear", RELEASE, ENDED)
				helpers.assert_eq(#answers, 0)
				helpers.assert_eq(count_logs(calls, "error", "layout changed before resume: layout-refresh-pending"), 1)
			end)
		end)

		helpers.it("does not call it live once its rules did go live (" .. opening .. ")", function()
			Probe.with_started_lease(opening, function(calls, probe, answers)
				calls.deliver_ready()
				probe.faults.fence = "false"
				calls.input_source_callback("layout-b")
				probe.take()
				calls.deliver_resumed()
				probe.expect("fence")
				helpers.assert_eq(#answers, 0)
				helpers.assert_eq(count_logs(calls, "error",
					"layout changed before resumed publication: layout-refresh-pending"), 1)
				helpers.assert_eq(count_logs(calls, "error", "exact lease fencing request after input startup"), 1,
					"rules that may still emit are reported")
			end)
		end)
	end
end)





-- ==============================================
-- ==============================================
-- ======= 4/ The Fence of a Failed Mount =======
-- ==============================================
-- ==============================================

--- Rebuilds a lease that is live although no input was ever mounted.
local function with_unheard_rules(arrange, check)
	fixture.with_remap({ initial_phase = "active" }, function(remap, calls)
		local probe = Probe.attach(calls)
		arrange(calls, probe)
		local answers = probe.regenerate(remap)
		assert_answer(answers, false, FAILED)
		helpers.assert_eq(count_logs(calls, "error",
			"input startup failed: an active lease was observed before all f17 consumers existed"), 1)
		check(calls, probe)
	end)
end

helpers.describe("a shutdown while a lease starts", function()
	helpers.it("is the reason its caller gets, not a layout change", function()
		Probe.with_started_lease("public", function(calls, probe, answers, remap)
			package.loaded[LEASE].stop = function() return true end
			remap.revoke("synthetic-reload")
			probe.take()
			calls.deliver_ready()
			for _, event in ipairs(probe.take()) do
				helpers.assert_true(not event:find("^bind:") and event ~= "resume", event)
			end
			assert_answer(answers, false, "layout-regeneration-cancelled")
		end)
	end)
end)

helpers.describe("rules found live before their inputs", function()
	helpers.it("are fenced, and recovered from once the fence is proven", function()
		with_unheard_rules(function() end, function(_, probe)
			probe.expect("fence", ENDED)
			helpers.assert_eq(probe.fences[1].token, TOKENS[1])
			helpers.assert_eq(type(probe.fences[1].on_fenced), "function")
		end)
	end)

	helpers.it("are fenced although a pause just caught up with them", function()
		with_unheard_rules(function(_, probe)
			-- The look that decides whether the lease may stay paused.
			probe.on_status(6, function(status)
				local _, snapshot = status()
				return "paused", snapshot
			end)
		end, function(_, probe)
			helpers.assert_eq(probe.take()[1], "fence")
		end)
	end)

	helpers.it("are stopped whole when no exact fence exists", function()
		local asked = {}
		with_unheard_rules(function()
			package.loaded[LEASE].stop_exact = nil
			package.loaded[LEASE].stop = function(reason, on_done)
				asked[#asked + 1] = { reason = reason, on_done = on_done }
				return true
			end
		end, function(calls)
			helpers.assert_eq(#asked, 1)
			helpers.assert_eq(asked[1].reason, "lease_input_bind_failed")
			helpers.assert_eq(type(asked[1].on_done), "function")
			helpers.assert_eq(count_logs(calls, "error", "exact lease fencing request"), 0)
		end)
	end)

	for _, fault in ipairs({ "false", "raise", "nil" }) do
		helpers.it("keep their inputs' place and are reported when the fence answers " .. fault, function()
			with_unheard_rules(function(_, probe) probe.faults.fence = fault end, function(calls, probe)
				probe.expect("fence")
				helpers.assert_eq(count_logs(calls, "error", "exact lease fencing request after input startup failure"), 1)
			end)
		end)
	end
end)

helpers.describe("rules found live before their inputs", function()
	for _, field in ipairs({ "hotkey_cycle_windows", "hotkey_alt_tab_windows", "hotkey_alt_tab_apps",
		"hotkey_alt_tab_monitor" }) do
		helpers.it("are never mounted over a lone " .. field, function()
			for _, opening in ipairs({ "public", "resume" }) do
				Probe.with_started_lease(opening, function(calls, probe, answers)
					probe.faults["gesture.stop:none"] = function(stop, ...)
						probe.state[field] = { kind = "lone" }
						return stop(...)
					end
					probe.faults["tracker.stop"] = function(stop, ...)
						probe.state[field] = { kind = "lone" }
						return stop(...)
					end
					calls.deliver_ready()
					local seen = table.concat(probe.take(), " ")
					helpers.assert_true(not seen:find("bind:cycle ", 1, true) and not seen:find("gesture.start", 1, true))
					assert_answer(answers, false, FAILED)
					helpers.assert_eq(count_logs(calls, "error", "partial f17 hotkey state existed before startup"), 1)
					helpers.assert_eq(#probe.fences, opening == "public" and 1 or 0)
				end)
			end
		end)

		helpers.it("are fenced when their " .. field .. " is gone", function()
			fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
				local probe = Probe.attach(calls)
				probe.go_live(remap)
				probe.state[field] = nil
				assert_answer(probe.regenerate(remap), false, FAILED)
				helpers.assert_eq(count_logs(calls, "error", "observed before all f17 consumers existed"), 1)
				helpers.assert_eq(probe.take()[1], "fence")
			end)
		end)
	end

	helpers.it("are fenced when a held input can only be repaired under a pause", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local probe = Probe.attach(calls)
			probe.go_live(remap)
			-- A repair whose lease was replaced meanwhile leaves its watcher held.
			probe.state.watcher = nil
			probe.faults["gesture.start"] = function(start)
				calls.current_token = TOKENS[5]
				return start()
			end
			probe.faults["gesture.stop:gesture"] = "false"
			assert_answer(probe.regenerate(remap), false, "stale-lease-input-start")
			probe.take()

			assert_answer(probe.regenerate(remap), false, FAILED)
			helpers.assert_eq(count_logs(calls, "error", "cannot be repaired while rules are active"), 1)
			helpers.assert_eq(probe.take()[1], "fence")
			helpers.assert_eq(type(probe.fences[1].on_fenced), "function")
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 5/ Callers Asking Together =======
-- ==========================================
-- ==========================================

helpers.describe("two rebuilds of one starting lease", function()
	--- Asks twice, and delivers both ready answers.
	local function ask_twice(body)
		Probe.with_started_lease("public", function(calls, probe, first, remap)
			local second = probe.regenerate(remap)
			helpers.assert_eq(#calls.start_callbacks, 2)
			body(calls, probe, first, second)
		end)
	end

	helpers.it("share one mount and one answer", function()
		ask_twice(function(calls, probe, first, second)
			calls.deliver_ready()
			probe.take()
			table.remove(calls.start_callbacks, 1).callback(true, "ready-paused")
			probe.expect({})
			calls.deliver_resumed()
			assert_answer(first, true, "resumed")
			assert_answer(second, true, "resumed")
		end)
	end)

	helpers.it("share one refusal", function()
		ask_twice(function(calls, probe, first, second)
			calls.deliver_ready()
			table.remove(calls.start_callbacks, 1).callback(true, "ready-paused")
			probe.take()
			table.remove(calls.resume_callbacks, 1).callback(false, "worker-lost")
			assert_answer(first, false, "worker-lost")
			assert_answer(second, false, "worker-lost")
			helpers.assert_eq(#probe.fences, 1)
		end)
	end)

	helpers.it("are not joined across two leases", function()
		ask_twice(function(calls, probe, first, second)
			calls.deliver_ready()
			probe.take()
			local token = calls.current_token
			calls.current_token = TOKENS[5]
			table.remove(calls.start_callbacks, 1).callback(true, "ready-paused")
			probe.expect({})
			assert_answer(second, false, "activation-generation-changed")
			helpers.assert_eq(#first, 0)
			calls.current_token = token
			calls.deliver_resumed()
			assert_answer(first, true, "resumed")
		end)
	end)

	helpers.it("start afresh once the first start has settled", function()
		ask_twice(function(calls, probe, first, second)
			calls.deliver_ready()
			calls.deliver_resumed()
			assert_answer(first, true, "resumed")
			probe.take()
			table.remove(calls.start_callbacks, 1).callback(true, "ready-paused")
			probe.expect("classifier.refresh")
			assert_answer(second, true, "already-active")
		end)
	end)
end)

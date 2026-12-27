--- tests/unit/keyboard/engine/regeneration/test_failure_fences.lua

--- ==============================================================================
--- MODULE: Regeneration Failure Fence Tests
--- DESCRIPTION:
--- Pins the fence that follows a failed deploy or a failed layout refresh. Only
--- the exact generation that may carry the wrong rules is stopped, a new one is
--- built only once that stop is proven, and whatever the user or a newer
--- generation decided meanwhile wins over the automatic recovery. The cleanup
--- of the managed rules and of the managed output set is pinned here as well:
--- both must say so when they could not finish.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

-- The activation fixture's onboarding delay.
local WIZARD_DELAY_SEC = 2

--- Fires every timer the scenario still owns, bounded.
--- @param calls table Observations of the scenario.
local function drain(calls)
	for _ = 1, 20 do
		if not calls.fire_next_async_timer() then return end
	end
end

--- Counts the recoveries waiting to run. The scenario's other scheduled work is
--- the first-run wizard, armed for its own delay.
--- @param calls table Observations of the scenario.
--- @return integer count
local function pending_recoveries(calls)
	local count = 0
	for _, timer in ipairs(calls.adapter_timers) do
		if timer.running and timer.delay ~= WIZARD_DELAY_SEC then count = count + 1 end
	end
	return count
end

--- Fails a deploy over an active generation and keeps its fence open.
--- @param body function Receives (remap, calls, ports, complete, token), where
---   `complete(fenced, detail)` is what the controller reports of the fence.
local function with_open_fence(body)
	with_remap(nil, function(remap, calls, ports)
		local token = activate(remap, calls)
		local complete = nil
		ports.lease.stop_exact = function(stopped, reason, on_fenced)
			calls.stop_exact_tokens[#calls.stop_exact_tokens + 1] = stopped
			calls.stop_reasons[#calls.stop_reasons + 1] = reason
			complete = on_fenced
			calls.phase = "stopping"
			return true
		end
		calls.next_deploy_failure = "false"
		helpers.assert_eq(remap.regenerate(), false)
		helpers.assert_eq(calls.stop_exact_tokens, { token })
		helpers.assert_type(complete, "function", "the fence must report its end")
		calls.logs = {}
		body(remap, calls, ports, function(fenced, detail)
			if fenced == true then
				calls.phase, calls.status_token, calls.current_token = "idle", nil, nil
			end
			complete(fenced, detail)
		end, token)
	end)
end





-- ==================================
-- ==================================
-- ======= 1/ After The Fence =======
-- ==================================
-- ==================================

helpers.describe("the end of a failure fence", function()
	helpers.it("builds a fresh generation once the stop is proven, and once only", function()
		with_open_fence(function(_, calls, _, complete, token)
			drain(calls)
			helpers.assert_eq(calls.token_index, 1, "an open fence allows no new generation")
			complete(true, "stopped")
			helpers.assert_eq(calls.log_count("warn", "Duplicate"), 0)
			complete(true, "stopped")
			helpers.assert_eq(calls.log_count("warn", "Duplicate failure-driven Karabiner fence"), 1)
			helpers.assert_true(calls.drain_until(function() return calls.phase == "starting" end))
			helpers.assert_true(calls.current_token ~= token, "the fenced generation is never reused")
			Fixture.acknowledge(calls)
			drain(calls)
			helpers.assert_eq(calls.token_index, 2)
		end)
	end)

	helpers.it("builds nothing over a stop that was not proven", function()
		for _, fenced in ipairs({ false, "stopped" }) do
			with_open_fence(function(_, calls, _, complete)
				complete(fenced, "transport lost")
				drain(calls)
				helpers.assert_eq(calls.token_index, 1)
				helpers.assert_eq(pending_recoveries(calls), 0, "no recovery is even scheduled")
				helpers.assert_eq(calls.log_count("error", "did not prove STOPPED: transport lost"), 1)
			end)
		end
	end)

	helpers.it("leaves the last word to a stop or a teardown asked for meanwhile", function()
		for label, decide in pairs({
			["the menu's stop"] = function(remap) remap.stop_lease() end,
			["a revocation"] = function(remap) remap.revoke("reload") end,
		}) do
			with_open_fence(function(remap, calls, ports, complete)
				ports.lease.stop = function() return true end
				decide(remap)
				complete(true, "stopped")
				drain(calls)
				helpers.assert_eq(calls.token_index, 1, label)
				helpers.assert_eq(#calls.builds, 2, label)
			end)
		end
	end)
end)

helpers.describe("the end of a fence that something newer overtook", function()
	helpers.it("steps aside for a newer generation already in force", function()
		with_open_fence(function(_, calls, ports, complete, token)
			ports.lease.status = function()
				return "active", { token = "newer", activation_blocked = false }
			end
			complete(true, "stopped")
			helpers.assert_eq(pending_recoveries(calls), 0)
			helpers.assert_eq(calls.log_count("debug", "newer exact generation is ACTIVE"), 1)
			helpers.assert_true(token ~= "newer")
		end)
	end)

	helpers.it("recovers when nothing proves a newer generation in force", function()
		for label, status in pairs({
			["status lost"] = function() error("status lost") end,
			["no snapshot"] = function() return "active", nil end,
			["the fenced one"] = "same",
			["another phase"] = function() return "idle", { token = "newer", activation_blocked = false } end,
		}) do
			with_open_fence(function(_, calls, ports, complete, token)
				ports.lease.status = status ~= "same" and status or function()
					return "active", { token = token, activation_blocked = false }
				end
				complete(true, "stopped")
				helpers.assert_eq(pending_recoveries(calls), 1, label .. ": a recovery is scheduled")
				helpers.assert_eq(calls.log_count("debug", "newer exact generation"), 0, label)
			end)
		end
	end)

	helpers.it("lets a layout change that kept the request own its restart", function()
		with_remap(nil, function(remap, calls, ports)
			activate(remap, calls)
			local complete = nil
			ports.lease.stop_exact = function(_, _, on_fenced)
				complete = complete or on_fenced
				if on_fenced then calls.change_layout("layout-b") end
				return true
			end
			calls.next_classifier_failure = "false"
			remap.regenerate()
			helpers.assert_type(complete, "function")
			calls.phase, calls.status_token, calls.current_token = "idle", nil, nil
			complete(true, "stopped")
			helpers.assert_eq(pending_recoveries(calls), 0, "two producers must not restart one request")
			calls.phase_listener("idle", nil)
			helpers.assert_true(calls.drain_until(function() return calls.phase == "starting" end))
			Fixture.acknowledge(calls)
			helpers.assert_eq(calls.log_count("debug", "Cancelled Karabiner lease auto-recovery"), 0,
				"no recovery was ever opened beside the kept request")
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 2/ Which Generation Stops =======
-- =========================================
-- =========================================

helpers.describe("a deploy that may be half published", function()
	helpers.it("stops only a generation whose rules can act", function()
		for phase, stops in pairs({ prepared = 0, paused = 0, active = 1 }) do
			with_remap({ initial_phase = phase }, function(remap, calls)
				calls.next_deploy_failure = "false"
				helpers.assert_eq(remap.regenerate(), false)
				helpers.assert_eq(#calls.stop_exact_tokens, stops, phase)
				helpers.assert_eq(calls.log_count("warn", "is being fenced after ambiguous deployment"), stops, phase)
			end)
		end
	end)

	helpers.it("leaves the restart to the resume that owns it", function()
		with_remap({ initial_phase = "active" }, function(remap, calls, ports)
			local fences = {}
			ports.lease.stop_exact = function(token, _, on_fenced)
				fences[#fences + 1] = { token = token, recovers = on_fenced ~= nil }
				return true
			end
			calls.next_deploy_failure = "false"
			local on_resumed, resumed = recorder()
			helpers.assert_eq(remap.resume(on_resumed), false)
			assert_answered(resumed, false, "deploy-failed", "resume")
			helpers.assert_eq(fences, { { token = calls.current_token, recovers = false } },
				"the user was told; nothing restarts behind that answer")
		end)
	end)

	helpers.it("fences nothing for a generation that lost its token", function()
		with_remap(nil, function(remap, calls, ports)
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			local healthy, reads = ports.lease.status, 0
			ports.lease.status = function()
				reads = reads + 1
				if reads == 1 then return healthy() end
				return "active", { activation_blocked = false }
			end
			calls.deliver_ready(calls.current_token)
			assert_answered(answers, false, "stale-lease-input-start")
			helpers.assert_eq(#calls.stop_exact_tokens, 0)
		end)
	end)
end)

helpers.describe("the fence of a deploy that may be half published", function()
	helpers.it("stops the attempted generation when its phase is unknown", function()
		for label, status in pairs({
			["status lost"] = function() error("status lost") end,
			["no snapshot"] = function() return "paused", nil end,
			["another token"] = function() return "paused", { token = "another" } end,
			["starting"] = "starting",
		}) do
			with_remap(nil, function(remap, calls, ports)
				local token, fences = calls.current_token, {}
				ports.lease.stop_exact = function(stopped, reason, on_fenced)
					fences[#fences + 1] = { token = stopped, reason = reason, recovers = on_fenced ~= nil }
					return true
				end
				ports.generator.merge_and_deploy_config = function()
					ports.lease.status = type(status) == "function" and status or function()
						return status, { token = token }
					end
					return false, "file changed"
				end
				helpers.assert_eq(remap.regenerate(), false, label)
				helpers.assert_eq(fences, {
					{ token = token, reason = "deploy_publication_ambiguous", recovers = false },
				}, label)
			end)
		end
	end)

	helpers.it("says so when the fence itself fails", function()
		for label, case in pairs({
			["refused"] = { stop = function() return false end, logged = "Exact fence after ambiguous Karabiner deployment failed: false" },
			["raised"] = { stop = function() error("no worker") end, logged = "no worker" },
			["missing"] = { stop = nil, logged = "exact stop API is unavailable" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				activate(remap, calls)
				ports.lease.stop_exact = case.stop
				calls.next_deploy_failure = "false"
				local on_done, answers = recorder()
				remap.regenerate(on_done)
				assert_answered(answers, false, "deploy-failed", label)
				helpers.assert_eq(calls.log_count("error", case.logged), 1, label)
				helpers.assert_eq(calls.log_count("error"), 2, label .. ": the deploy and its fence, nothing else")
				helpers.assert_eq(calls.log_count("warn", "is being fenced"), 0, label)
			end)
		end
	end)
end)

helpers.describe("a layout refresh that failed over live rules", function()
	helpers.it("stops the generation built for the previous layout, then replaces it", function()
		with_remap(nil, function(remap, calls)
			local token = activate(remap, calls)
			calls.next_build_failure = "false"
			calls.change_layout("layout-b")
			helpers.assert_true(calls.fire_next_async_timer())
			helpers.assert_eq(calls.stop_exact_tokens, { token })
			helpers.assert_eq(calls.stop_reasons, { "layout_refresh_failed" })
			helpers.assert_eq(calls.log_count("warn", "fenced after layout maintenance failed: generation-failed"), 1)
			helpers.assert_true(calls.drain_until(function() return calls.phase == "starting" end))
			helpers.assert_eq(calls.builds[#calls.builds].layout, "layout-b")
			helpers.assert_true(calls.current_token ~= token)
		end)
	end)

	helpers.it("stops nothing that is no longer active", function()
		with_remap(nil, function(remap, calls, ports)
			activate(remap, calls)
			ports.generator.build_karabiner_json = function()
				calls.phase = "paused"
				return nil, "no such key"
			end
			calls.change_layout("layout-b")
			helpers.assert_true(calls.fire_next_async_timer())
			helpers.assert_eq(#calls.stop_exact_tokens, 0)
			helpers.assert_eq(calls.log_count("warn", "is being fenced"), 0)
		end)
	end)

	helpers.it("says so when the fence itself fails", function()
		for label, case in pairs({
			["refused"] = { stop = function() return false end, logged = "stale-layout fence after maintenance failure failed: false" },
			["raised"] = { stop = function() error("no worker") end, logged = "no worker" },
			["missing"] = { stop = nil, logged = "Cannot fence stale-layout Karabiner generation" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				activate(remap, calls)
				ports.lease.stop_exact = case.stop
				calls.next_build_failure = "false"
				calls.change_layout("layout-b")
				helpers.assert_true(calls.fire_next_async_timer())
				helpers.assert_eq(calls.log_count("error", case.logged), 1, label)
				helpers.assert_eq(calls.log_count("warn", "is being fenced"), 0, label)
				helpers.assert_eq(#calls.builds, 2, label)
				helpers.assert_true(calls.fire_next_async_timer())
				helpers.assert_eq(#calls.builds, 3, label .. ": rules that failed are not taken for deployed")
			end)
		end
	end)
end)





-- ======================================================
-- ======================================================
-- ======= 3/ Output Set And Managed Rule Cleanup =======
-- ======================================================
-- ======================================================

helpers.describe("releasing what only live rules may own", function()
	helpers.it("reports a managed output set that could not be cleared", function()
		for label, case in pairs({
			["cleared"] = { clear = function() return true end, stopped = true },
			["refused"] = { clear = function() return false end, logged = "clear failed: false", stopped = false },
			["raised"] = { clear = function() error("no classifier") end, logged = "no classifier", stopped = false },
			["missing"] = { clear = nil, logged = "clear API is unavailable", stopped = false },
		}) do
			with_remap({ initial_phase = "idle" }, function(remap, calls, ports)
				ports.classifier.clear_managed_set = case.clear
				helpers.assert_eq(remap.teardown_local(), case.stopped, label)
				if case.logged then
					helpers.assert_eq(calls.log_count("error", case.logged), 1, label)
				else
					helpers.assert_eq(calls.log_count("error"), 0, label)
				end
			end)
		end
	end)

	helpers.it("keeps a shortcut or a watcher it could not release, and tries again", function()
		for label, case in pairs({
			["shortcut refused"] = { owner = "registrar", port = "unbind", answer = function() return false end,
				logged = "Lease-bound hotkey teardown failed for hotkey_cycle_windows: false" },
			["shortcut raised"] = { owner = "registrar", port = "unbind", answer = function() error(true, 0) end,
				logged = "Lease-bound hotkey teardown failed for hotkey_cycle_windows: true" },
			["watcher refused"] = { owner = "watchers", port = "stop_gesture_watcher", answer = function() return false end,
				logged = "Lease-bound gesture watcher teardown failed for committed: false" },
			["watcher raised"] = { owner = "watchers", port = "stop_gesture_watcher", answer = function() error(true, 0) end,
				logged = "Lease-bound gesture watcher teardown failed for committed: true" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				activate(remap, calls)
				calls.phase = "idle"
				local registrar = package.loaded["platform.input.hotkey_registrar"]
				local owner = case.owner == "registrar" and registrar or ports.watchers
				local release = owner[case.port]
				owner[case.port] = case.answer
				helpers.assert_eq(remap.teardown_local(), false, label)
				helpers.assert_eq(calls.log_count("error", case.logged), 1, label)
				local released = 0
				owner[case.port] = function(handle)
					if handle then released = released + 1 end
					return release(handle)
				end
				helpers.assert_eq(remap.teardown_local(), true, label)
				helpers.assert_eq(released, case.owner == "registrar" and 4 or 1, label .. ": nothing was forgotten")
			end)
		end
	end)

	helpers.it("stops a watcher itself when its owner has no stop", function()
		for label, stops in pairs({ ["stopped"] = true, ["raised"] = false }) do
			with_remap(nil, function(remap, calls, ports)
				local asked = 0
				ports.watchers.start_gesture_watcher = function()
					return { stop = function()
						asked = asked + 1
						if not stops then error("native stop") end
					end }
				end
				ports.watchers.stop_gesture_watcher = nil
				activate(remap, calls)
				calls.phase = "idle"
				helpers.assert_eq(remap.teardown_local(), stops, label)
				helpers.assert_eq(asked, 1, label)
			end)
		end
	end)
end)

helpers.describe("what the switch and a missing classifier leave behind", function()
	helpers.it("survives a classifier that never loaded", function()
		Fixture.with_loader("metrics.adapters.kc_bridge", function() error("no metrics") end, function()
			with_remap({ initial_phase = "idle" }, function(_, calls)
				package.loaded["metrics.adapters.kc_bridge"] = nil
				package.loaded["keyboard.engine"] = nil
				local remap = require("keyboard.engine")
				helpers.assert_true(remap.init({ expand_path = function(path) return path end, read = function() end }))
				helpers.assert_eq(calls.log_count("error", "clear API is unavailable"), 1)
			end)
		end)
	end)

	helpers.it("tells the switch which managed rules stayed behind", function()
		for label, case in pairs({
			["removed"] = { remove = function() return true, "removed", 3 end, ok = true, reason = "stopped", count = 3 },
			["uncounted"] = { remove = function() return true, "absent" end, ok = true, reason = "stopped", count = 0 },
			["refused"] = { remove = function() return false, "file changed", 0 end, ok = false,
				reason = "rules-not-removed: file changed", logged = "rules remain in karabiner.json: file changed" },
			["unproven"] = { remove = function() return nil, "no answer", 0 end, ok = false,
				reason = "rules-not-removed: no answer", logged = "rules remain in karabiner.json: no answer" },
			["raised"] = { remove = function() error("disk lost") end, ok = false,
				reason = "rules-not-removed: rule-removal-raised", logged = "disk lost" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				local answers, paths = {}, {}
				ports.lease.unregister_guardian = function(on_done) on_done(true, "unregistered"); return true end
				ports.rule_removal.remove_managed_rules = function(path)
					paths[#paths + 1] = path
					return case.remove(path)
				end
				remap.set_enabled(false, function(...) answers[#answers + 1] = table.pack(...) end)
				helpers.assert_eq(#answers, 1, label)
				helpers.assert_eq(answers[1][1], case.ok, label)
				helpers.assert_eq(answers[1][2], case.reason, label)
				helpers.assert_eq(answers[1][3], case.count, label)
				helpers.assert_eq(#paths, 1, label)
				helpers.assert_contains(paths[1], "karabiner.json")
				if case.logged then helpers.assert_eq(calls.log_count("error", case.logged), 1, label) end
				helpers.assert_eq(calls.log_count("error", "Karabiner integration disable: "), case.logged and 1 or 0, label)
			end)
		end
	end)
end)

--- tests/unit/keyboard/engine/guardian_recovery/test_lease_input_mount.lua

--- ==============================================================================
--- MODULE: Lease Input Mount
--- DESCRIPTION:
--- The window hotkeys and the gesture watcher start only for one exact, still
--- current lease. Whatever fails or changes on the way undoes the whole mount,
--- names its cause, and fences that lease alone, unless a resume may keep it
--- paused for the next try.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local Probe = require("tests.support.keyboard.lease_inputs_probe")
local TOKENS, count_logs = fixture.TOKENS, fixture.count_logs

local MOUNT = Probe.MOUNT
local UNDO = {
	"unbind:apps", "unbind:monitor", "unbind:windows", "unbind:cycle", "gesture.stop:gesture", "tracker.stop",
}
local ENDED = Probe.ENDED
local FAILED = "lease-input-start-failed"
local STALE = "stale-lease-input-start"

--- The first events of a mount, up to the one a fault stopped.
local function mount_up_to(last)
	local events = {}
	for _, event in ipairs(MOUNT) do
		events[#events + 1] = event
		if event == last then return events end
	end
	return events
end

--- The undo of a mount that stopped at one bind.
local function undo_before(last)
	local bound, events = {}, {}
	for _, event in ipairs(mount_up_to(last)) do
		if event ~= last then bound[event:gsub("^bind:", "unbind:")] = true end
	end
	for _, event in ipairs(UNDO) do
		if bound[event] or event:find("^tracker") or event:find("^gesture") then events[#events + 1] = event end
	end
	return events
end

--- Checks that one answer arrived, a refusal with this reason.
local function assert_refused(answers, reason)
	helpers.assert_eq(#answers, 1)
	helpers.assert_eq(answers[1].ok, false)
	helpers.assert_eq(answers[1].reason, reason)
end

--- Checks the one cause the log names for a mount that failed.
local function assert_cause(calls, cause)
	helpers.assert_eq(count_logs(calls, "error", "lease-bound input startup failed"), 1)
	helpers.assert_true(count_logs(calls, "error", cause) >= 1, "the log must name: " .. cause)
end





-- ===================================
-- ===================================
-- ======= 1/ A Complete Mount =======
-- ===================================
-- ===================================

helpers.describe("the inputs of a lease that becomes ready", function()
	helpers.it("are all bound, then classified, before the lease resumes", function()
		Probe.with_started_lease("public", function(calls, probe, _, remap)
			calls.deliver_ready()
			probe.expect(ENDED, MOUNT, "classifier.refresh", "resume")
			helpers.assert_eq(probe.watched.token, TOKENS[2])
			helpers.assert_true(probe.watched.engine == package.loaded["gestures.engine.engine"])
			helpers.assert_true(probe.classified.actions == remap.AVAILABLE_ACTIONS)
			helpers.assert_true(helpers.deep_equal(probe.classified.bindings,
				require("tap_hold.engine.keyboards_apart").all_bindings(probe.state)))
		end)
	end)

	helpers.it("start without the gestures engine when it cannot load", function()
		Probe.with_started_lease("public", function(calls, probe)
			local name = "gestures.engine.engine"
			local previous = package.preload[name]
			package.loaded[name] = nil
			package.preload[name] = function() error("synthetic-gestures-failure") end
			local ok, err = pcall(calls.deliver_ready)
			package.preload[name] = previous
			helpers.assert_true(ok, err)
			helpers.assert_nil(probe.watched.engine)
			probe.expect(ENDED, MOUNT, "classifier.refresh", "resume")
		end)
	end)

	helpers.it("are not bound twice by a rebuild of the live lease", function()
		Probe.with_started_lease("public", function(calls, probe, _, remap)
			calls.deliver_ready()
			calls.deliver_resumed()
			probe.take()
			local again = probe.regenerate(remap)
			helpers.assert_eq(again.accepted, true)
			helpers.assert_eq(again[1].ok, true)
			helpers.assert_eq(again[1].reason, "already-active")
			probe.expect("classifier.refresh")
			calls.publish_phase("idle", nil)
			probe.expect("classifier.clear", Probe.RELEASE)
		end)
	end)

	helpers.it("are bound while the switch is being turned on", function()
		Probe.with_started_lease("enable", function(calls, probe, answers, remap)
			calls.deliver_ready()
			probe.expect(ENDED, MOUNT, "classifier.refresh", "resume")
			calls.deliver_resumed()
			helpers.assert_eq(answers[1].ok, true, tostring(answers[1].reason))
			helpers.assert_eq(remap.get_enabled(), true)
		end)
	end)

	helpers.it("stay unbound once the switch is off", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			probe.state.enabled = false
			calls.deliver_ready()
			probe.expect(ENDED)
			assert_refused(answers, STALE)
			assert_cause(calls, "integration is not enabled")
		end)
	end)
end)





-- =================================================
-- =================================================
-- ======= 2/ An Input That Refuses to Start =======
-- =================================================
-- =================================================

local START_FAULTS = {
	{ "gesture.start", "nil", "gesture watcher returned nil" },
	{ "gesture.start", "raise", "synthetic-gesture.start" },
	{ "bind:cycle", "nil", "cycle-windows hotkey returned nil" },
	{ "bind:cycle", "raise", "synthetic-bind:cycle" },
	{ "bind:windows", "nil", "Alt+Tab windows hotkey returned nil" },
	{ "bind:windows", "raise", "synthetic-bind:windows" },
	{ "bind:monitor", "nil", "per-screen window hotkey returned nil" },
	{ "bind:monitor", "raise", "synthetic-bind:monitor" },
	{ "bind:apps", "nil", "Alt+Tab apps hotkey returned nil" },
	{ "bind:apps", "raise", "synthetic-bind:apps" },
}

helpers.describe("an input that refuses to start", function()
	for _, case in ipairs(START_FAULTS) do
		local event, fault, cause = table.unpack(case)
		local undo = event == "gesture.start" and {} or undo_before(event)

		helpers.it("fences its lease after the undo (" .. event .. ", " .. fault .. ")", function()
			Probe.with_started_lease("public", function(calls, probe, answers)
				probe.faults[event] = fault
				calls.deliver_ready()
				probe.expect(ENDED, mount_up_to(event), undo, "fence", ENDED, ENDED)
				helpers.assert_eq(#probe.fences, 1)
				helpers.assert_eq(probe.fences[1].token, TOKENS[2])
				helpers.assert_eq(probe.fences[1].reason, "lease_input_bind_failed")
				helpers.assert_nil(probe.fences[1].on_fenced,
					"a lease that never emitted needs no recovery after its fence")
				assert_refused(answers, FAILED)
				assert_cause(calls, cause)
				helpers.assert_eq(count_logs(calls, "error", "rollback failed"), 0)
			end)
		end)

		helpers.it("keeps the paused lease of a resume (" .. event .. ", " .. fault .. ")", function()
			Probe.with_started_lease("resume", function(calls, probe, answers)
				probe.faults[event] = fault
				calls.deliver_ready()
				probe.expect(ENDED, mount_up_to(event), undo, ENDED)
				helpers.assert_eq(#probe.fences, 0)
				helpers.assert_eq(calls.phase, "paused")
				assert_refused(answers, FAILED)
				assert_cause(calls, cause)
				helpers.assert_eq(count_logs(calls, "error", "rollback failed"), 0)
			end)
		end)
	end
end)





-- =================================================
-- =================================================
-- ======= 3/ A Lease That Changes Meanwhile =======
-- =================================================
-- =================================================

-- What changes while the inputs start, the answer, and whether the lease is fenced.
local CHANGES = {
	{ "its status cannot be read", function(calls) calls.status_failures_remaining = 1 end, FAILED, true },
	{ "its status is malformed", function(_, probe)
		probe.on_status(1, function() return "paused", nil end)
	end, FAILED, true },
	{ "it is no longer paused", function(calls) calls.phase = "starting" end, FAILED, true },
	{ "another lease took over", function(calls) calls.current_token = TOKENS[5] end, STALE, false },
	{ "the switch went off", function(_, probe) probe.state.enabled = false end, FAILED, true },
	{ "the engine is shutting down", function(calls, _, remap)
		local token, phase = calls.current_token, calls.phase
		remap.revoke("synthetic-reload")
		calls.current_token, calls.phase = token, phase
	end, FAILED, true },
}

helpers.describe("a lease that changes while its inputs start", function()
	for _, change in ipairs(CHANGES) do
		local label, apply, reason, fenced = table.unpack(change)
		helpers.it("gets none of them when " .. label, function()
			Probe.with_started_lease("public", function(calls, probe, answers, remap)
				probe.faults["bind:apps"] = function(bind)
					local handle = bind()
					apply(calls, probe, remap)
					probe.take()
					return handle
				end
				calls.deliver_ready()
				local seen = probe.take()
				for index, event in ipairs(UNDO) do helpers.assert_eq(seen[index], event) end
				for _, event in ipairs(seen) do helpers.assert_true(event ~= "resume") end
				helpers.assert_eq(#probe.fences, fenced and 1 or 0)
				assert_cause(calls, "lease ownership changed during f17 binding")
				helpers.assert_eq(answers[1].ok, false)
				if label ~= "the engine is shutting down" then assert_refused(answers, reason) end
				helpers.assert_eq(count_logs(calls, "warn", "superseded token " .. TOKENS[2]), fenced and 0 or 1)
			end)
		end)

		helpers.it("loses a gesture watcher started for a repair when " .. label, function()
			Probe.with_started_lease("public", function(calls, probe, _, remap)
				calls.deliver_ready()
				calls.deliver_resumed()
				probe.state.watcher = nil
				probe.take()
				probe.faults["gesture.start"] = function(start)
					local watcher = start()
					apply(calls, probe, remap)
					probe.take()
					return watcher
				end
				local logged = count_logs(calls, "error", "")
				local answers = probe.regenerate(remap)
				helpers.assert_eq(answers[1].ok, false)
				local seen = probe.take()
				helpers.assert_eq(seen[1], "gesture.stop:gesture")
				helpers.assert_true(seen[2] ~= "tracker.stop", "the mounted app tracker is not this repair's to stop")
				helpers.assert_true(count_logs(calls, "error", "") > logged)
				assert_cause(calls, "lease ownership changed during gesture watcher startup")
			end)
		end)
	end

	helpers.it("is repaired in place when only its gesture watcher is missing", function()
		Probe.with_started_lease("public", function(calls, probe, _, remap)
			calls.deliver_ready()
			calls.deliver_resumed()
			probe.state.watcher = nil
			probe.take()
			helpers.assert_eq(probe.regenerate(remap)[1].reason, "already-active")
			probe.expect("gesture.start", "classifier.refresh")
			helpers.assert_eq(probe.state.watcher.kind, "gesture")
		end)
	end)

	helpers.it("undoes its mount although no app tracker can be stopped", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			package.loaded["keyboard.engine.runtime.watchers"].stop_alt_tab_apps_tracker = nil
			probe.faults["bind:cycle"] = "nil"
			calls.deliver_ready()
			assert_refused(answers, FAILED)
			helpers.assert_eq(count_logs(calls, "error", "tracker"), 0)
		end)
	end)
end)

helpers.describe("a lease that changes while its inputs start", function()
	helpers.it("only undoes the hotkeys when its gesture watcher already ran", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			calls.publish_phase("paused", calls.current_token)
			probe.take()
			probe.state.watcher = { kind = "kept" }
			probe.faults["bind:monitor"] = "nil"
			table.remove(calls.start_callbacks, 1).callback(true, "ready-paused")
			probe.expect("bind:cycle", "bind:windows", "bind:monitor", "unbind:windows", "unbind:cycle",
				"tracker.stop", "fence", "classifier.clear", "gesture.stop:kept", "tracker.stop", ENDED)
			assert_refused(answers, FAILED)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 4/ What a Mount Leaves =======
-- ======================================
-- ======================================

helpers.describe("a mount that finds something already there", function()
	helpers.it("keeps the gesture watcher that already runs", function()
		Probe.with_started_lease("public", function(calls, probe, answers)
			calls.publish_phase("paused", calls.current_token)
			probe.take()
			probe.state.watcher = { kind = "kept" }
			table.remove(calls.start_callbacks, 1).callback(true, "ready-paused")
			probe.expect("bind:cycle", "bind:windows", "bind:monitor", "bind:apps", "classifier.refresh", "resume")
			calls.deliver_resumed()
			helpers.assert_eq(answers[1].ok, true, tostring(answers[1].reason))
			calls.publish_phase("idle", nil)
			helpers.assert_eq(probe.take()[2], "gesture.stop:kept", "it is released with its lease")
		end)
	end)

	helpers.it("fences live rules over a held input although a pause just caught up", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local probe = Probe.attach(calls)
			probe.go_live(remap)
			probe.state.watcher = nil
			probe.faults["gesture.start"] = function(start)
				calls.current_token = TOKENS[5]
				return start()
			end
			probe.faults["gesture.stop:gesture"] = "false"
			probe.regenerate(remap)
			probe.take()
			-- The look that decides whether the lease may stay paused.
			probe.on_status(6, function(status)
				local _, snapshot = status()
				return "paused", snapshot
			end)
			assert_refused(probe.regenerate(remap), FAILED)
			helpers.assert_eq(probe.take()[1], "fence")
		end)
	end)
end)

helpers.describe("the pause state while a lease goes live", function()
	helpers.it("does not matter to the resume that ends the pause", function()
		Probe.with_started_lease("resume", function(calls, probe)
			calls.pause_query_failures_remaining = 1
			calls.deliver_ready()
			probe.expect(ENDED, MOUNT, "classifier.refresh", "resume")
		end)
	end)

	helpers.it("is asked once by a rebuild of live rules", function()
		Probe.with_started_lease("public", function(calls, probe, _, remap)
			calls.deliver_ready()
			calls.deliver_resumed()
			local asked = 0
			calls.shortcuts.is_paused = function()
				asked = asked + 1
				if asked > 1 then error("synthetic-pause-query-failure") end
				return false
			end
			helpers.assert_eq(probe.regenerate(remap)[1].reason, "already-active")
		end)
	end)
end)

--- tests/unit/keyboard/engine/guardian_recovery/test_lease_input_release.lua

--- ==============================================================================
--- MODULE: Lease Input Release
--- DESCRIPTION:
--- A lease that ends takes its gesture watcher, its four window hotkeys and its
--- app tracker with it. One that refuses to stop is kept and retried, nothing is
--- bound over it, and a bind that failed half-way leaves nothing behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")
local Probe = require("tests.support.keyboard.lease_inputs_probe")
local count_logs = fixture.count_logs

local WATCHERS = "keyboard.engine.runtime.watchers"
local LEASE = "keyboard.adapters.karabiner.lease_controller"
local MOUNT, RELEASE, EMPTY = Probe.MOUNT, Probe.RELEASE, Probe.EMPTY_RELEASE
-- How the log names each held input.
local NAMES = {
	["gesture.stop:gesture"] = "for committed", ["unbind:cycle"] = "for hotkey_cycle_windows",
	["unbind:windows"] = "for hotkey_alt_tab_windows", ["unbind:apps"] = "for hotkey_alt_tab_apps",
	["unbind:monitor"] = "for hotkey_alt_tab_monitor", ["tracker.stop"] = "app tracker stop failed",
	["gesture.stop:none"] = "for internal-backlog",
}

--- Runs a body over a fixture whose inputs are live.
local function with_live_inputs(body)
	fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
		local probe = Probe.attach(calls)
		probe.go_live(remap)
		body(remap, calls, probe)
	end)
end





-- ===========================================
-- ===========================================
-- ======= 1/ Inputs a Lost Lease Held =======
-- ===========================================
-- ===========================================

helpers.describe("the inputs of a lease that ends", function()
	helpers.it("are released once, then nothing is left to release", function()
		with_live_inputs(function(remap, calls, probe)
			calls.publish_phase("idle", nil)
			probe.expect("classifier.clear", RELEASE)
			calls.publish_phase("idle", nil)
			probe.expect("classifier.clear", EMPTY)
			helpers.assert_eq(remap.teardown_local(), true)
		end)
	end)

	for _, phase in ipairs({ "recovering", "fencing", "stopping", "active", "resuming", "pausing" }) do
		helpers.it("stay mounted while the rules may still emit (" .. phase .. ")", function()
			with_live_inputs(function(_, calls, probe)
				calls.publish_phase(phase, calls.current_token)
				probe.expect({})
			end)
		end)
	end

	for _, event in ipairs(RELEASE) do
		for _, fault in ipairs({ "false", "raise" }) do
			helpers.it("keep only " .. event .. " when its stop answers " .. fault, function()
				with_live_inputs(function(remap, calls, probe)
					probe.faults[event] = fault
					calls.publish_phase("idle", nil)
					probe.expect("classifier.clear", RELEASE)
					helpers.assert_eq(count_logs(calls, "error", "lease-bound"), 1,
						"a resource that stays mounted is reported")
					helpers.assert_eq(count_logs(calls, "error", NAMES[event]), 1)
					helpers.assert_eq(remap.teardown_local(), false,
						"a teardown cannot succeed while the resource is held")
					probe.take()

					probe.faults[event] = nil
					calls.publish_phase("idle", nil)
					local retried = event == "gesture.stop:gesture" and { event, "tracker.stop" }
						or event == "tracker.stop" and EMPTY
						or { "gesture.stop:none", event, "tracker.stop" }
					-- The refused teardown above ended the lifecycle: its phase listener is inert.
					probe.expect({})
					helpers.assert_eq(remap.teardown_local(), true, "the retry released it")
					probe.expect("classifier.clear", retried)
				end)
			end)
		end
	end
end)





-- ==================================================
-- ==================================================
-- ======= 2/ A Held Input Before a New Lease =======
-- ==================================================
-- ==================================================

helpers.describe("an input the previous lease could not release", function()
	helpers.it("may be one only the watcher module still knows", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local probe = Probe.attach(calls)
			probe.faults["gesture.stop:none"] = "false"
			local answers = probe.regenerate(remap)
			calls.deliver_ready()
			helpers.assert_eq(answers[1].reason, "lease-input-start-failed")
			helpers.assert_true(count_logs(calls, "error", NAMES["gesture.stop:none"]) >= 1)
			calls.publish_phase("idle", nil)
			helpers.assert_eq(remap.teardown_local(), false)
		end)
	end)

	for _, event in ipairs(RELEASE) do
		helpers.it("is released before the next lease binds (" .. event .. ")", function()
			with_live_inputs(function(remap, calls, probe)
				probe.faults[event] = "false"
				calls.publish_phase("idle", nil)
				probe.faults[event] = nil
				local answers = probe.regenerate(remap)
				calls.deliver_ready()
				calls.deliver_resumed()
				helpers.assert_eq(answers[1].ok, true, tostring(answers[1].reason))

				-- It was held through one phase at most, and the new inputs are all fresh.
				local released, bound = 0, 0
				for _, seen in ipairs(probe.take()) do
					if seen == event then released = released + 1 end
					if seen:find("^bind:") or seen == "gesture.start" then bound = bound + 1 end
				end
				if event ~= "tracker.stop" then helpers.assert_eq(released, 2) end
				helpers.assert_eq(bound, #MOUNT)
			end)
		end)

		helpers.it("stops the next lease when it still refuses (" .. event .. ")", function()
			with_live_inputs(function(remap, calls, probe)
				probe.faults[event] = "false"
				calls.publish_phase("idle", nil)
				local answers = probe.regenerate(remap)
				calls.deliver_ready()
				helpers.assert_eq(#answers, 1)
				helpers.assert_eq(answers[1].ok, false)
				helpers.assert_eq(answers[1].reason, "lease-input-start-failed")
				helpers.assert_eq(count_logs(calls, "error", "could not be released before resume"), 1)
				for _, seen in ipairs(probe.take()) do
					helpers.assert_true(not seen:find("^bind:") and seen ~= "gesture.start" and seen ~= "resume",
						"nothing may start over a held input: " .. seen)
				end
				helpers.assert_eq(#probe.fences, 0,
					"the rules are paused: they emit nothing, so the lease is kept for the next try")
			end)
		end)
	end
end)





-- ====================================
-- ====================================
-- ======= 3/ A Bind That Fails =======
-- ====================================
-- ====================================

--- Prepares a lease whose last hotkey cannot be bound, and delivers it.
--- @param refused table|nil Undo event -> fault, from that failure on.
local function fail_last_bind(remap, calls, probe, refused)
	probe.faults["bind:apps"] = function()
		for event, fault in pairs(refused or {}) do probe.faults[event] = fault end
		return nil
	end
	local answers = probe.regenerate(remap)
	probe.take()
	calls.publish_phase("paused", calls.current_token)
	probe.take()
	calls.deliver_ready()
	return answers
end

-- What the mount bound, last first.
local UNDO = { "unbind:monitor", "unbind:windows", "unbind:cycle", "gesture.stop:gesture", "tracker.stop" }

helpers.describe("a mount that fails half-way", function()
	helpers.it("undoes what it had bound, last first, then fences the lease", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local probe = Probe.attach(calls)
			local answers = fail_last_bind(remap, calls, probe)
			probe.expect("classifier.clear", EMPTY, MOUNT, UNDO,
				"fence", "classifier.clear", EMPTY, "classifier.clear", EMPTY)
			helpers.assert_eq(answers[1].reason, "lease-input-start-failed")
			helpers.assert_eq(probe.fences[1].reason, "lease_input_bind_failed")
			helpers.assert_eq(remap.teardown_local(), true)
		end)
	end)

	for _, event in ipairs(UNDO) do
		for _, fault in ipairs({ "false", "raise" }) do
			helpers.it("keeps " .. event .. " for a retry when its undo answers " .. fault, function()
				fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
					local probe = Probe.attach(calls)
					fail_last_bind(remap, calls, probe, { [event] = fault })
					local tried = 0
					for _, seen in ipairs(probe.take()) do
						if seen == event then tried = tried + 1 end
					end
					helpers.assert_true(tried >= 2, "the end of the lease tries it again")
					helpers.assert_eq(remap.teardown_local(), false)
					probe.take()

					probe.faults[event] = nil
					helpers.assert_eq(remap.teardown_local(), true)
					if event == "tracker.stop" then
						probe.expect("classifier.clear", EMPTY)
					else
						probe.expect("classifier.clear", "gesture.stop:none", event, "tracker.stop")
					end
					helpers.assert_eq(remap.teardown_local(), true)
					probe.expect("classifier.clear", EMPTY)
				end)
			end)
		end
	end

	for _, event in ipairs(UNDO) do
		for _, fault in ipairs({ "false", "raise" }) do
			helpers.it("keeps the next lease from starting over " .. event .. " (" .. fault .. ")", function()
				fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
					local probe = Probe.attach(calls)
					-- The lease is replaced during the mount: the undo is all that runs.
					probe.faults["bind:apps"] = function()
						probe.faults[event] = fault
						calls.current_token = fixture.TOKENS[5]
						return nil
					end
					probe.regenerate(remap)
					calls.deliver_ready()
					helpers.assert_eq(count_logs(calls, "error",
						event == "tracker.stop" and "app tracker rollback failed" or "for uncommitted:"), 1)

					probe.faults["bind:apps"] = nil
					package.loaded[LEASE].start_paused = function(on_done) on_done(true, "already-paused") return true end
					probe.take()
					local answers = probe.regenerate(remap)
					helpers.assert_eq(answers[1].ok, false)
					helpers.assert_eq(count_logs(calls, "error", "could not be released before resume"), 1)
					helpers.assert_eq(count_logs(calls, "error",
						event == "tracker.stop" and "app tracker stop failed" or "for uncommitted-backlog"), 2)
					for _, seen in ipairs(probe.take()) do helpers.assert_true(not seen:find("^bind:"), seen) end

					probe.faults[event] = nil
					probe.regenerate(remap)
					probe.expect("gesture.stop:none", event ~= "tracker.stop" and event or {}, "tracker.stop",
						MOUNT, "classifier.refresh", "resume")
				end)
			end)
		end
	end
end)

helpers.describe("a mount that fails half-way", function()
	helpers.it("retries every held input, last first", function()
		fixture.with_remap({ initial_phase = "idle" }, function(remap, calls)
			local probe = Probe.attach(calls)
			local refused = {}
			for _, event in ipairs(UNDO) do refused[event] = "false" end
			fail_last_bind(remap, calls, probe, refused)
			probe.take()
			probe.faults = {}
			helpers.assert_eq(remap.teardown_local(), true)
			probe.expect("classifier.clear", "gesture.stop:none", "gesture.stop:gesture",
				"unbind:cycle", "unbind:windows", "unbind:monitor", "tracker.stop")
		end)
	end)
end)





-- ==============================================
-- ==============================================
-- ======= 4/ Watchers Without a Stop API =======
-- ==============================================
-- ==============================================

helpers.describe("a watcher module without its stop functions", function()
	helpers.it("still releases the watcher through the watcher itself", function()
		with_live_inputs(function(remap, calls, probe)
			local stops = 0
			calls.publish_phase("idle", nil)
			package.loaded[WATCHERS].start_gesture_watcher = function()
				return { stop = function() stops = stops + 1 end }
			end
			probe.go_live(remap)
			package.loaded[WATCHERS].stop_gesture_watcher = nil
			package.loaded[WATCHERS].stop_alt_tab_apps_tracker = nil
			calls.publish_phase("idle", nil)
			helpers.assert_eq(stops, 1)
			helpers.assert_eq(count_logs(calls, "error", "lease-bound"), 0)
			helpers.assert_eq(remap.teardown_local(), true)
			helpers.assert_eq(stops, 1)
		end)
	end)
end)

helpers.describe("a lease phase in which no rule can emit", function()
	for _, phase in ipairs({ "idle", "prepared", "starting", "paused", "failed" }) do
		helpers.it("releases the inputs and what follows Karabiner (" .. phase .. ")", function()
			with_live_inputs(function(_, calls, probe)
				local stops = 0
				package.loaded["keyboard.adapters.karabiner.ke_lifecycle"].stop = function()
					stops = stops + 1
					return true
				end
				calls.publish_phase(phase, calls.current_token)
				probe.expect("classifier.clear", RELEASE)
				helpers.assert_eq(stops, 1)
				calls.publish_phase("active", calls.current_token)
				calls.publish_phase("stopping", calls.current_token)
				helpers.assert_eq(stops, 1, "live rules keep it")
			end)
		end)
	end

	helpers.it("changes nothing once the engine is torn down", function()
		with_live_inputs(function(remap, calls, probe)
			calls.publish_phase("idle", nil)
			helpers.assert_eq(remap.teardown_local(), true)
			probe.take()
			calls.publish_phase("idle", nil)
			probe.expect({})
		end)
	end)
end)

helpers.describe("a layout change held back by a lease in transition", function()
	for phase, taken_up in pairs({
		active = true, paused = true, prepared = true, idle = true, failed = true,
		starting = false, resuming = false, recovering = false, fencing = false, stopping = false,
	}) do
		helpers.it((taken_up and "is taken up by " or "still waits in ") .. phase, function()
			with_live_inputs(function(_, calls)
				calls.phase = "pausing"
				calls.input_source_callback("layout-b")
				helpers.assert_true(calls.latest_layout_timer():fire())
				local armed = #calls.hs_timers
				calls.publish_phase(phase, calls.current_token)
				helpers.assert_eq(#calls.hs_timers, armed + (taken_up and 1 or 0))
			end)
		end)
	end
end)

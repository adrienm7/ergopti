--- tests/unit/keyboard/engine/regeneration/test_layout_refresh.lua

--- ==============================================================================
--- MODULE: Settled Layout Refresh Tests
--- DESCRIPTION:
--- Pins what a layout change does once macOS has published the new key map. The
--- lease decides: live rules are built again, paused rules only have their
--- actions resolved for the next resume, no rules at all still rebind the
--- shortcuts, and a lease that is moving keeps the event until it settles.
--- Nothing is lost: an event is either consumed or still owns its replay.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local change_and_settle = Fixture.change_and_settle
local layout_timers = Fixture.layout_timers
local recorder = Fixture.recorder
local replays_when_settled = Fixture.replays_when_settled
local watch_rebinds = Fixture.watch_rebinds
local with_remap = Fixture.with_remap





-- ========================================
-- ========================================
-- ======= 1/ What The Lease Allows =======
-- ========================================
-- ========================================

helpers.describe("a settled layout change", function()
	helpers.it("follows the lease it finds", function()
		for label, case in pairs({
			["prepared"] = { phase = "prepared", resolves = 1, rebinds = 1, logged = "exact lease inactive, no redeploy" },
			["idle"] = { phase = "idle", resolves = 1, rebinds = 1, logged = "exact lease inactive, no redeploy" },
			["failed"] = { phase = "failed", resolves = 1, rebinds = 1, logged = "exact lease inactive, no redeploy" },
			["paused without rules"] = { phase = "idle", paused = true, resolves = 1, rebinds = 0, logged = "script is paused" },
			["paused"] = { phase = "paused", paused = true, resolves = 1, rebinds = 0, logged = "script is paused" },
			["switched off"] = { phase = "idle", enabled = false, resolves = 1, rebinds = 1, logged = "bridge disabled, no redeploy" },
			["switched off, paused"] = { phase = "paused", paused = true, enabled = false, resolves = 1, rebinds = 1,
				logged = "bridge disabled, no redeploy" },
		}) do
			with_remap({ initial_phase = case.phase, paused = case.paused, enabled = case.enabled }, function(_, calls, ports)
				local seen = watch_rebinds(ports)
				change_and_settle(calls)
				helpers.assert_eq(calls.resolve_count, case.resolves, label .. ": the new layout is resolved once")
				helpers.assert_eq(seen.rebinds, case.rebinds, label .. ": rebinds")
				helpers.assert_eq(#calls.builds, 0, label .. ": no rules are written")
				helpers.assert_eq(calls.log_count("info", case.logged), 1, label)
				helpers.assert_eq(calls.log_count("info", "re-resolved 1 action(s)"), 1, label)
				helpers.assert_eq(calls.log_count("error") + calls.log_count("warn"), 0, label)
				helpers.assert_eq(replays_when_settled(calls), 0, label .. ": the event is consumed")
			end)
		end
	end)

	helpers.it("has nothing to resolve before the action list is loaded", function()
		with_remap(nil, function(remap, calls, ports)
			local seen = watch_rebinds(ports)
			remap.AVAILABLE_ACTIONS = nil
			change_and_settle(calls)
			helpers.assert_eq(calls.resolve_count, 0)
			helpers.assert_eq(seen.rebinds, 1)
			helpers.assert_eq(calls.log_count("info", "re-resolved 0 action(s)"), 1)
		end)
	end)

	helpers.it("builds the live rules again, then rebinds the shortcuts", function()
		with_remap(nil, function(remap, calls, ports)
			local seen = watch_rebinds(ports)
			local token = activate(remap, calls)
			calls.resolve_count = 0
			change_and_settle(calls)
			helpers.assert_eq(calls.resolve_count, 1, "the regeneration resolves the layout, and nobody else")
			helpers.assert_eq(#calls.builds, 2)
			helpers.assert_eq(calls.builds[2].layout, "layout-b")
			helpers.assert_eq(calls.status_token, token)
			helpers.assert_eq(seen.rebinds, 1)
			helpers.assert_eq(calls.log_count("error") + calls.log_count("warn"), 0)
			helpers.assert_eq(replays_when_settled(calls), 0, "the event is consumed")
		end)
	end)
end)

helpers.describe("a settled layout change over a moving lease", function()
	helpers.it("waits for a lease that is still moving, then runs", function()
		for label, case in pairs({
			["resuming"] = { phase = "resuming" },
			["stopping"] = { phase = "stopping" },
			["active, script paused"] = { phase = "active", paused = true },
			["paused, script running"] = { phase = "paused" },
			["active, intent pending"] = { phase = "active", blocked = true },
		}) do
			with_remap({ initial_phase = case.phase, paused = case.paused }, function(_, calls, ports)
				local seen = watch_rebinds(ports)
				if case.blocked then
					ports.lease.status = function()
						return calls.phase, { token = calls.status_token, activation_blocked = true }
					end
				end
				change_and_settle(calls)
				helpers.assert_eq(calls.resolve_count, 0, label .. ": nothing is touched meanwhile")
				helpers.assert_eq(seen.rebinds, 0, label)
				helpers.assert_eq(calls.log_count("info",
					"Deferred Layout-change layout refresh until the exact lease settles (lease-transition-in-progress)"), 1, label)
				helpers.assert_eq(calls.log_count("warn"), 0, label .. ": waiting is no failure")
				calls.phase = "prepared"
				helpers.assert_eq(replays_when_settled(calls), 1, label)
				local replay = layout_timers(calls)[1]
				helpers.assert_eq(replay.delay, 0, "the settle delay was already paid")
				helpers.assert_true(replay:fire())
				helpers.assert_eq(calls.resolve_count, 1, label)
				helpers.assert_eq(replays_when_settled(calls), 0, label .. ": the event is consumed")
			end)
		end
	end)
end)

helpers.describe("a settled layout change nobody can judge yet", function()
	helpers.it("waits while the switch is being turned off", function()
		with_remap({ defer_disable_stop = true }, function(remap, calls, ports)
			local seen = watch_rebinds(ports)
			activate(remap, calls)
			ports.lease.unregister_guardian = function(on_done) on_done(true, "unregistered"); return true end
			ports.rule_removal.remove_managed_rules = function() return true, "removed", 1 end
			local on_disabled, disabled = recorder()
			remap.set_enabled(false, on_disabled)
			calls.resolve_count = 0
			change_and_settle(calls)
			helpers.assert_eq(calls.resolve_count + seen.rebinds, 0)
			helpers.assert_eq(calls.log_count("info", "until the exact lease settles (enabled-transition-in-progress)"), 1)
			calls.phase, calls.status_token = "idle", nil
			table.remove(calls.stop_callbacks, 1).callback(true, "stopped")
			assert_answered(disabled, true, "stopped")
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(seen.rebinds, 1, "the shortcuts follow the layout without Karabiner")
			helpers.assert_eq(calls.log_count("info", "bridge disabled, no redeploy"), 1)
		end)
	end)

	helpers.it("retries when the lease cannot say where it is", function()
		for label, case in pairs({
			["raised"] = { status = function() error("status lost") end, logged = "lease-status query failed" },
			["no snapshot"] = { status = function() return "active", nil end, logged = "invalid snapshot" },
			["a word"] = { status = function() return "active", "active" end, logged = "invalid snapshot" },
			["no intent"] = { status = function() return "active", { token = "t" } end, logged = "invalid snapshot" },
			["no token"] = { status = function() return "active", { activation_blocked = false } end },
		}) do
			with_remap({ initial_phase = "active" }, function(_, calls, ports)
				local seen = watch_rebinds(ports)
				ports.lease.status = case.status
				change_and_settle(calls)
				helpers.assert_eq(calls.resolve_count + seen.rebinds, 0, label)
				helpers.assert_eq(calls.log_count("warn",
					"Layout-change layout refresh retry 1/3 in 1.0 s (lease-status-unavailable)"), 1, label)
				helpers.assert_eq(calls.log_count("error"), case.logged and 1 or 0, label)
				if case.logged then helpers.assert_eq(calls.log_count("error", case.logged), 1, label) end
				helpers.assert_eq(#layout_timers(calls), 1, label)
			end)
		end
	end)

	helpers.it("retries when the switch itself is unreadable", function()
		with_remap({ initial_phase = "active" }, function(remap, calls, ports)
			local state = nil
			ports.generator.build_karabiner_json = function(live) state = live; return {}, nil, {}, {} end
			helpers.assert_true(remap.regenerate())
			state.enabled = "unknown"
			change_and_settle(calls)
			helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (enabled-state-unavailable)"), 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Shortcut Rebind =======
-- ==================================
-- ==================================

helpers.describe("the shortcuts after a layout change", function()
	helpers.it("report whether they were bound again, by layout name", function()
		for _, case in ipairs({
			{ rebound = true, layout = "layout-b", level = "info", logged = "Shortcuts rebound for layout 'layout-b'" },
			{ rebound = true, layout = nil, level = "info", logged = "Shortcuts rebound for layout 'current'" },
			{ rebound = false, layout = "layout-b", level = "debug", logged = "not rebound for layout 'layout-b'" },
			{ rebound = false, layout = nil, level = "debug", logged = "not rebound for layout 'current'" },
		}) do
			with_remap(nil, function(_, calls, ports)
				ports.shortcuts.rebind_for_layout = function() return case.rebound end
				calls.input_source_callback(case.layout)
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(calls.log_count(case.level, case.logged), 1, case.logged)
				helpers.assert_eq(calls.log_count("info", "ebound for layout") + calls.log_count("debug", "ebound for layout"), 1)
				helpers.assert_eq(replays_when_settled(calls), 0, "a stopped layer has nothing to retry")
			end)
		end
	end)

	helpers.it("are asked again when they could not be bound", function()
		for label, case in pairs({
			["no such call"] = { rebind = nil, reason = "shortcut-rebind-unavailable", logged = "Settled Layout-change shortcut rebind API is unavailable" },
			["raised"] = { rebind = function() error("no key code") end, reason = "shortcut-rebind-failed",
				logged = "Settled Layout-change shortcut rebind failed" },
		}) do
			with_remap(nil, function(_, calls, ports)
				ports.shortcuts.rebind_for_layout = case.rebind
				change_and_settle(calls)
				helpers.assert_eq(calls.log_count("error", case.logged), 1, label)
				helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (" .. case.reason .. ")"), 1, label)
				local seen = watch_rebinds(ports)
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(seen.rebinds, 1, label)
				helpers.assert_eq(replays_when_settled(calls), 0, label)
			end)
		end
	end)
end)





-- =============================================
-- =============================================
-- ======= 3/ Inputs That Fail Or Change =======
-- =============================================
-- =============================================

helpers.describe("a layout refresh whose inputs fail or change", function()
	helpers.it("retries an unreadable pause state or key map", function()
		for label, case in pairs({
			["pause state"] = { reason = "pause-state-unavailable", logged = "Settled Layout-change pause-state query failed",
				arrange = function(ports, calls) calls.pause_queries_until_failure = 1 end },
			["key map"] = { reason = "layout-action-resolution-failed", logged = "Settled Layout-change layout-action resolution failed",
				arrange = function(ports)
					local resolve = ports.config.resolve_layout_actions
					ports.config.resolve_layout_actions = function()
						ports.config.resolve_layout_actions = resolve
						error("no key map")
					end
				end },
		}) do
			with_remap(nil, function(_, calls, ports)
				local seen = watch_rebinds(ports)
				case.arrange(ports, calls)
				change_and_settle(calls)
				helpers.assert_eq(seen.rebinds, 0, label)
				helpers.assert_eq(calls.log_count("error", case.logged), 1, label)
				helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (" .. case.reason .. ")"), 1, label)
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(seen.rebinds, 1, label)
			end)
		end
	end)

	helpers.it("leaves the work to a newer change that arrives meanwhile", function()
		for label, arrange in pairs({
			["during the pause query"] = function(calls, ports)
				local is_paused = ports.shortcuts.is_paused
				ports.shortcuts.is_paused = function()
					ports.shortcuts.is_paused = is_paused
					calls.change_layout("layout-c")
					return false
				end
			end,
			["during the resolution"] = function(calls, ports)
				local resolve = ports.config.resolve_layout_actions
				ports.config.resolve_layout_actions = function(...)
					ports.config.resolve_layout_actions = resolve
					calls.change_layout("layout-c")
					return resolve(...)
				end
			end,
		}) do
			with_remap(nil, function(_, calls, ports)
				local seen = watch_rebinds(ports)
				arrange(calls, ports)
				change_and_settle(calls)
				helpers.assert_eq(seen.rebinds, 0, label .. ": the older change stops there")
				helpers.assert_eq(calls.resolve_count, label == "during the resolution" and 1 or 0, label)
				helpers.assert_eq(calls.log_count("info", "re-resolved"), 0, label)
				local timers = layout_timers(calls)
				helpers.assert_eq(#timers, 1, label)
				helpers.assert_eq(timers[1].delay, 0.5, label .. ": the newer change waits for its own key map")
				timers[1]:fire()
				helpers.assert_eq(seen.rebinds, 1, label)
				helpers.assert_eq(calls.log_count("info", "for layout 'layout-c'"), 1, label)
			end)
		end
	end)
end)

helpers.describe("a layout refresh cut short", function()
	helpers.it("stops when the bridge is torn down meanwhile", function()
		for label, port in pairs({ ["pause query"] = "is_paused", ["resolution"] = "resolve_layout_actions" }) do
			with_remap({ initial_phase = "idle" }, function(remap, calls, ports)
				local seen = watch_rebinds(ports)
				local owner = port == "is_paused" and ports.shortcuts or ports.config
				local answer = owner[port]
				owner[port] = function(...)
					remap.revoke("reload")
					return answer(...)
				end
				change_and_settle(calls)
				helpers.assert_eq(seen.rebinds, 0, label)
				helpers.assert_eq(calls.resolve_count, port == "is_paused" and 0 or 1, label)
				helpers.assert_eq(#layout_timers(calls), 0, label)
			end)
		end
	end)

	helpers.it("does not drop a change that arrives while the shortcuts are bound", function()
		with_remap(nil, function(_, calls, ports)
			local rebinds = 0
			ports.shortcuts.rebind_for_layout = function()
				rebinds = rebinds + 1
				if rebinds == 1 then calls.change_layout("layout-c") end
				return true
			end
			change_and_settle(calls)
			helpers.assert_eq(rebinds, 1)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(rebinds, 2)
			helpers.assert_eq(calls.resolved_revision, "layout-c")
		end)
	end)

	helpers.it("keeps the newest event when the refresh raises", function()
		for label, case in pairs({
			["a newer change"] = { arrive = function(calls) calls.change_layout("layout-c") end,
				delay = 0.5, retries = 0, layout = "layout-c" },
			["the same change, replayed"] = { arrive = function(calls) calls.phase_listener("active", calls.status_token) end,
				delay = 1.0, retries = 1, layout = "layout-b" },
		}) do
			with_remap(nil, function(_, calls, ports)
				local healthy, arrived = ports.lease.status, false
				ports.lease.status = function()
					local phase, snapshot = healthy()
					if arrived then return phase, snapshot end
					arrived = true
					case.arrive(calls)
					return "active", setmetatable({}, { __index = function() error("snapshot lost") end })
				end
				change_and_settle(calls)
				helpers.assert_eq(#layout_timers(calls), 1, label)
				helpers.assert_eq(layout_timers(calls)[1].delay, case.delay, label)
				helpers.assert_eq(calls.log_count("warn"), case.retries, label .. ": retries charged")
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(calls.log_count("info", "rebound for layout '" .. case.layout .. "'"), 1, label)
			end)
		end
	end)

	helpers.it("retries a refresh that raised where nothing expected it", function()
		with_remap({ initial_phase = "active" }, function(_, calls, ports)
			ports.lease.status = function()
				return "active", setmetatable({}, { __index = function() error("snapshot lost") end })
			end
			change_and_settle(calls)
			helpers.assert_eq(calls.log_count("error", "Delayed Layout-change layout refresh failed"), 1)
			helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (layout-callback-raised)"), 1)
		end)
	end)
end)

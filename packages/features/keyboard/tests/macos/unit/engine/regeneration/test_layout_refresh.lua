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
local acknowledge = Fixture.acknowledge
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local layout_timers = Fixture.layout_timers
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

--- Counts the rebinds a scenario asks of the shortcuts.
--- @param ports table Doubles of the scenario.
--- @return table seen { rebinds }, updated as the scenario runs.
local function watch_rebinds(ports)
	local seen = { rebinds = 0 }
	ports.shortcuts.rebind_for_layout = function()
		seen.rebinds = seen.rebinds + 1
		return true
	end
	return seen
end

--- Changes the layout and lets macOS settle it.
--- @param calls table Observations of the scenario.
--- @param layout string|nil New layout, "layout-b" by default.
local function change_and_settle(calls, layout)
	calls.change_layout(layout or "layout-b")
	local timers = layout_timers(calls)
	helpers.assert_eq(#timers, 1, "one layout change owns one timer")
	helpers.assert_true(timers[1]:fire())
end

--- Whether the event still waits for the lease: the next settled phase replays it.
--- @param calls table Observations of the scenario.
--- @return integer replays Timers the settled phase armed.
local function replays_when_settled(calls)
	helpers.assert_eq(#layout_timers(calls), 0, "a kept event owns no timer of its own")
	calls.phase_listener("prepared", calls.status_token)
	return #layout_timers(calls)
end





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
	helpers.it("waits while the switch is being turned on", function()
		with_remap({ enabled = false }, function(remap, calls, ports)
			local seen = watch_rebinds(ports)
			local start = nil
			ports.lease.start_paused = function(on_ready) start = on_ready; calls.phase = "paused"; return true end
			calls.change_layout("layout-b")
			layout_timers(calls)[1]:fire()
			calls.logs, calls.resolve_count = {}, 0
			remap.set_enabled(true, function() end)
			helpers.assert_type(start, "function")
			seen.rebinds = 0
			ports.lease.stop_exact = function() return true end
			calls.change_layout("layout-c")
			calls.logs = {}
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(seen.rebinds, 0)
			helpers.assert_eq(calls.log_count("warn"), 0, "a transition is waited for, not retried")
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





-- =============================
-- =============================
-- ======= 4/ Live Rules =======
-- =============================
-- =============================

--- Replaces the coordinator's own regeneration for one scenario.
--- @param body function Receives (calls, ports, seen, remap).
local function with_active(body)
	with_remap(nil, function(remap, calls, ports)
		local seen = watch_rebinds(ports)
		activate(remap, calls)
		body(calls, ports, seen, remap)
	end)
end

helpers.describe("a layout change over live rules", function()
	helpers.it("rebinds only when an activation already carried that layout", function()
		with_remap(nil, function(remap, calls, ports)
			local seen = watch_rebinds(ports)
			calls.change_layout("layout-b")
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(seen.rebinds, 0)
			acknowledge(calls)
			assert_answered(answers, true, "resumed")
			for _ = 1, 3 do calls.fire_next_async_timer() end
			helpers.assert_eq(#calls.builds, 1, "one layout change, one build")
			helpers.assert_eq(seen.rebinds, 1)
			helpers.assert_eq(calls.log_count("debug", "already deployed by the layout-fenced activation"), 1)
			change_and_settle(calls, "layout-c")
			helpers.assert_eq(#calls.builds, 2, "the next change is built")
		end)
	end)

	helpers.it("retries when the generation is gone before the build", function()
		for label, later in pairs({
			["status lost"] = function() error("status lost") end,
			["no snapshot"] = function() return "active", nil end,
			["no token"] = function() return "active", { activation_blocked = false } end,
			["stopping"] = function(token) return "stopping", { token = token, activation_blocked = false } end,
		}) do
			with_active(function(calls, ports)
				local status, reads = ports.lease.status, 0
				ports.lease.status = function()
					reads = reads + 1
					if reads > calls.reads_allowed then return later(calls.status_token) end
					return status()
				end
				calls.reads_allowed = math.huge
				calls.change_layout("layout-b")
				reads, calls.reads_allowed = 0, 1
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(#calls.builds, 1, label)
				helpers.assert_eq(calls.log_count("error", "lost its exact ACTIVE generation before build"), 1, label)
				helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (active-generation-unavailable)"), 1, label)
			end)
		end
	end)
end)

helpers.describe("the regeneration a layout change asks for", function()
	helpers.it("acts on each answer of the regeneration", function()
		for label, case in pairs({
			["done"] = { answer = { true, "resumed" }, rebinds = 1 },
			["done, paused"] = { answer = { true, "ready-paused-by-user-intent" }, rebinds = 0 },
			["later"] = { answer = { false, "pause-intent-pending" }, rebinds = 0, replays = 1 },
			["disable running"] = { answer = { false, "disable-in-progress" }, rebinds = 0, replays = 1 },
			["switch moving"] = { answer = { false, "enabled-transition-in-progress" }, rebinds = 0, replays = 1 },
			["lease moving"] = { answer = { false, "lease-transition-in-progress" }, rebinds = 0, replays = 1 },
			["failed"] = { answer = { false, "deploy-failed" }, rebinds = 0, fences = 1, retry = "regeneration-failed:deploy-failed",
				logged = "Settled Layout-change Karabiner regeneration failed: deploy-failed" },
			["refused"] = { returns = false, rebinds = 0, fences = 1, retry = "regeneration-failed:regeneration-request-rejected",
				logged = "regeneration failed: regeneration-request-rejected" },
			["raised"] = { raises = true, rebinds = 0, fences = 1, retry = "regeneration-raised", logged = "Karabiner regeneration raised" },
		}) do
			with_active(function(calls, ports, seen, remap)
				local fences = {}
				ports.lease.stop_exact = function(token, reason) fences[#fences + 1] = { token, reason }; return true end
				remap.regenerate = function(on_done)
					if case.raises then error("no generator") end
					if case.answer then on_done(case.answer[1], case.answer[2]) end
					return case.returns ~= false
				end
				change_and_settle(calls)
				helpers.assert_eq(seen.rebinds, case.rebinds, label .. ": rebinds")
				helpers.assert_eq(#fences, case.fences or 0, label .. ": fences")
				if case.fences then helpers.assert_eq(fences[1], { calls.status_token, "layout_refresh_failed" }, label) end
				helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (" .. tostring(case.retry) .. ")"), case.retry and 1 or 0, label)
				if case.logged then helpers.assert_eq(calls.log_count("error", case.logged), 1, label) end
				if case.raises then helpers.assert_eq(calls.log_count("warn", "regeneration-raised:"), 1, label) end
				if not case.retry then helpers.assert_eq(replays_when_settled(calls), case.replays or 0, label) end
			end)
		end
	end)

	helpers.it("ignores a second answer, and one that comes too late", function()
		with_active(function(calls, _, seen, remap)
			local answer = nil
			remap.regenerate = function(on_done) answer = on_done; return true end
			change_and_settle(calls)
			helpers.assert_eq(seen.rebinds, 0, "nothing is rebound before the rules are live")
			answer(true, "resumed")
			helpers.assert_eq(calls.log_count("warn"), 0)
			answer(false, "worker-lost")
			helpers.assert_eq(seen.rebinds, 1)
			helpers.assert_eq(calls.log_count("warn", "Duplicate settled Layout-change regeneration callback"), 1)
			helpers.assert_eq(#calls.stop_exact_tokens, 0)

			change_and_settle(calls, "layout-c")
			calls.change_layout("layout-d")
			answer(false, "worker-lost")
			helpers.assert_eq(#calls.stop_exact_tokens, 0, "the newer change owns what follows")
			helpers.assert_eq(#layout_timers(calls), 1)
			layout_timers(calls)[1]:fire()
			remap.revoke("reload")
			calls.stop_exact_tokens = {}
			answer(false, "worker-lost")
			helpers.assert_eq(#calls.stop_exact_tokens, 0, "a torn down bridge fences nothing more")
			helpers.assert_eq(seen.rebinds, 1)
		end)
	end)
end)

--- tests/unit/diagnostics/engine/field_check/probes/test_system_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Probes, System Behaviour
--- DESCRIPTION:
--- Drives the permissions and event tap probes
--- over scripted ports: whole ordered step lists, exact port calls and both
--- sides of every decision.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")
local Driver = require("tests.support.diagnostics.probe_driver")
local probe_signed = Driver.probe_signed
local probe = Driver.probe
local step = Driver.step
local CODESIGN = "/usr/bin/codesign"





-- ==============================
-- ==============================
-- ======= 1/ Permissions =======
-- ==============================
-- ==============================

--- @param world table facts, bundle, access, verify, describe.
--- @return table ports
local function permission_ports(world)
	return {
		permission_facts = function() return world.facts end,
		input_monitoring_access = function(callback)
			world.reads = (world.reads or 0) + 1
			callback(world.access)
		end,
		running_bundle_path = function() return world.bundle end,
		exec = function(executable, args, timeout_s, callback)
			world.commands = world.commands or {}
			world.commands[#world.commands + 1] = executable .. " " .. table.concat(args, " ") .. " @" .. timeout_s
			local answer = args[1] == "--verify" and world.verify or world.describe
			callback(answer[1], answer[2], answer[3])
		end,
	}
end

--- @return table world
local function permission_world()
	return {
		facts = { accessibility = true, screen_recording = true, input_monitoring = true, secure_input = true,
			bundle_id = Identifiers.bundle_ids.launcher },
		bundle = "/b/App.app",
		verify = { 0, "", "" },
		describe = { 0, "", "TeamIdentifier=AB12\n" },
	}
end

--- Runs the permissions probe over a world.
--- @return table lines, table seen, table texts
local function permissions(world, cause)
	return probe_signed("permissions", permission_ports(world), cause)
end

helpers.describe("field probes: permissions steps", function()
	helpers.it("reports every step in order and runs the two codesign reads", function()
		local world = permission_world()
		local lines, seen = permissions(world)
		helpers.assert_eq(lines, {
			"accessibility|pass|granted", "input_monitoring|info|granted", "screen_recording|info|granted",
			"automation|skip|not_queryable", "secure_input|info|on", "bundle_id|pass|launcher",
			"app_signature|pass|valid", "signing_identity|info|team:AB12",
		})
		helpers.assert_eq(world.commands, {
			CODESIGN .. " --verify --strict --verbose=2 /b/App.app @10",
			CODESIGN .. " -dv --verbose=2 /b/App.app @10",
		})
		helpers.assert_eq(seen.finished, 1)
		helpers.assert_nil(world.reads, "a Hammerspoon answer needs no launcher read")
	end)

	helpers.it("names a refused grant, secure input off or unreadable, and each bundle role", function()
		local world = permission_world()
		world.facts = { accessibility = false, input_monitoring = false, secure_input = false,
			bundle_id = Identifiers.bundle_ids.hammerspoon }
		local _, seen = permissions(world)
		helpers.assert_eq(seen.values.accessibility, "fail|missing")
		helpers.assert_eq(seen.values.input_monitoring, "info|missing")
		helpers.assert_eq(seen.values.screen_recording, "info|unreadable")
		helpers.assert_eq(seen.values.secure_input, "info|off")
		helpers.assert_eq(seen.values.bundle_id, "pass|hammerspoon")
		world.facts = { input_monitoring = true }
		_, seen = permissions(world)
		helpers.assert_eq(seen.values.accessibility, "fail|unreadable")
		helpers.assert_eq(seen.values.secure_input, "info|unreadable")
		helpers.assert_eq(seen.values.bundle_id, "fail|none")
		world.facts.bundle_id = "com.example.other"
		_, seen = permissions(world)
		helpers.assert_eq(seen.values.bundle_id, "fail|other")
	end)

	helpers.it("maps the launcher's Input Monitoring answer", function()
		for _, case in ipairs({
			{ "granted", "granted" }, { "denied", "missing" }, { "unknown", "unknown" },
			{ "other", "not_queryable" }, { false, "not_queryable" },
		}) do
			local world = permission_world()
			world.facts.input_monitoring = nil
			world.access = case[1] or nil
			local lines, seen = permissions(world)
			helpers.assert_eq(seen.values.input_monitoring, "info|" .. case[2], tostring(case[1]))
			helpers.assert_eq(world.reads, 1)
			helpers.assert_eq(#lines, 8)
			helpers.assert_eq(seen.finished, 1)
		end
	end)

	helpers.it("skips both signature steps without a bundle path", function()
		for _, bundle in ipairs({ "", 7 }) do
			local world = permission_world()
			world.bundle = bundle
			local lines, seen = permissions(world)
			helpers.assert_eq(lines[7], "app_signature|skip|no_bundle")
			helpers.assert_eq(lines[8], "signing_identity|skip|no_bundle")
			helpers.assert_eq(#lines, 8)
			helpers.assert_eq(seen.finished, 1)
			helpers.assert_nil(world.commands)
		end
	end)
end)

helpers.describe("field probes: permissions steps, part 2", function()
	helpers.it("gives the cause reader both streams and names the cause or its absence", function()
		local world = permission_world()
		world.verify = { 3, "out", "err" }
		local _, seen, texts = permissions(world, "not_signed")
		helpers.assert_eq(seen.values.app_signature, "fail|exit_3:not_signed")
		helpers.assert_eq(texts, { "out\nerr" })
		_, seen = permissions(world)
		helpers.assert_eq(seen.values.app_signature, "fail|exit_3:unclassified")
		world.verify = {}
		_, seen, texts = permissions(world, "not_signed")
		helpers.assert_eq(seen.values.app_signature, "fail|timeout")
		helpers.assert_eq(#texts, 0)
	end)

	helpers.it("reads the identity from both streams, and a failed read unless unsigned", function()
		local world = permission_world()
		local function identity(describe)
			world.describe = describe
			local _, seen = permissions(world)
			return seen.values.signing_identity
		end
		helpers.assert_eq(identity({ 0, "TeamIdentifier=AB", "CD" }), "info|team:AB")
		helpers.assert_eq(identity({ 0, "Signature=adhoc" }), "info|adhoc")
		helpers.assert_eq(identity({ 1, "", "TeamIdentifier=AB12\n" }), "info|exit_1")
		helpers.assert_eq(identity({ 1, "", "x: code object is not signed at all\n" }), "info|unsigned")
		helpers.assert_eq(identity({}), "info|timeout")
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Event taps =======
-- =============================
-- =============================

--- @param world table states, counts, holds, heap, lateness, phases.
--- @return table ports
local function tap_ports(world)
	world.waits = {}
	return {
		tap_states = function() return world.states end,
		health_counts = function() return world.counts end,
		hold_counts = function() return world.holds end,
		lua_heap_kb = function() return world.heap end,
		timer_probe = function(seconds, callback)
			world.waits[#world.waits + 1] = seconds
			local index = #world.waits
			assert(index <= 5, "one probe too many")
			callback(world.lateness[index], (world.phases or {})[index])
		end,
	}
end

--- @return table world
local function tap_world()
	return {
		states = { started = true, watchdog = true,
			taps = { { name = "a", state = "enabled" }, { name = "b", state = "off" } } },
		counts = { late_downs = 2, late_ups = 5, stale_passed = 9 },
		holds = { over_250ms = 4, over_1000ms = 1, worst = { ms = 1200.9, site = "/x/y.lua:12" } },
		heap = 3 * 1024 + 1023,
		lateness = { 1, 2, 3, 4, 5 },
	}
end

helpers.describe("field probes: event taps steps", function()
	helpers.it("reports every step in order", function()
		local world = tap_world()
		local lines, seen = probe("event_taps", tap_ports(world))
		helpers.assert_eq(lines, {
			"keymap_started|pass|yes", "tap_a|pass|enabled", "tap_b|fail|off", "tap_watchdog|pass|running",
			"key_late|info|7", "key_late_passed|info|9", "holds_over_250ms|info|4", "holds_over_1000ms|info|1",
			"worst_hold_ms|info|1200", "worst_hold_site|info|y:12", "lua_heap_mb|info|3",
			"runloop_late_ms|pass|5", "runloop_late_phase|info|none",
		})
		helpers.assert_eq(world.waits, { 0.1, 0.1, 0.1, 0.1, 0.1 })
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("reads missing counts as zero and a stopped keymap with no taps", function()
		local world = tap_world()
		world.states = { started = false, watchdog = false }
		world.counts, world.holds, world.heap, world.lateness = {}, {}, nil, {}
		local lines = probe("event_taps", tap_ports(world))
		helpers.assert_eq(lines, {
			"keymap_started|fail|no", "tap_watchdog|fail|stopped", "key_late|info|0", "key_late_passed|info|0",
			"holds_over_250ms|info|0", "holds_over_1000ms|info|0", "worst_hold_ms|info|none",
			"worst_hold_site|info|none", "lua_heap_mb|info|0", "runloop_late_ms|pass|0",
			"runloop_late_phase|info|none",
		})
	end)

	helpers.it("counts a single late direction", function()
		local world = tap_world()
		world.counts = { late_downs = 3 }
		helpers.assert_eq(step("event_taps", tap_ports(world), "key_late"), "info|3")
		world.counts = { late_ups = 4 }
		helpers.assert_eq(step("event_taps", tap_ports(world), "key_late"), "info|4")
	end)

	helpers.it("converts the Lua heap with 1024 kilobytes to the megabyte", function()
		local world = tap_world()
		world.heap = 1024 * 1024
		helpers.assert_eq(step("event_taps", tap_ports(world), "lua_heap_mb"), "info|1024")
	end)

	helpers.it("passes a run loop late by exactly the limit and fails just above", function()
		local world = tap_world()
		world.lateness = { 250, 1, 1, 1, 1 }
		helpers.assert_eq(step("event_taps", tap_ports(world), "runloop_late_ms"), "pass|250")
		world.lateness = { 1, 1, 1, 1, 250.5 }
		helpers.assert_eq(step("event_taps", tap_ports(world), "runloop_late_ms"), "fail|250")
	end)

	helpers.it("keeps the phases of the latest probe, the first of equals", function()
		local world = tap_world()
		world.phases = { "a=1 ms", "b=2 ms", "c=3 ms", "d=4 ms" }
		world.lateness = { 9, 40, 40, 2, 1 }
		helpers.assert_eq(step("event_taps", tap_ports(world), "runloop_late_phase"), "info|b:2")
		world.lateness = { -3, -1, -2, -5, -4 }
		local lines = probe("event_taps", tap_ports(world))
		helpers.assert_eq(lines[#lines - 1], "runloop_late_ms|pass|0")
		helpers.assert_eq(lines[#lines], "runloop_late_phase|info|b:2")
		world.lateness = { -3, -4, -5, -6, -7 }
		helpers.assert_eq(step("event_taps", tap_ports(world), "runloop_late_phase"), "info|a:1")
	end)
end)

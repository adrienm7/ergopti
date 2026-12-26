--- tests/unit/keyboard/engine/lifecycle_resources/test_boundary_waiters.lua

--- ==============================================================================
--- MODULE: What Waits At A Lifecycle Boundary
--- DESCRIPTION:
--- A stop, a pause, a revocation and a teardown each end what was waiting to
--- deploy: every caller is told at once and with the reason, and no timer or
--- retained regeneration may bring the rules back afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

-- Each boundary, the reason it gives, and whether it ends the bridge.
local BOUNDARIES = {
	{ name = "stop_lease", reason = "explicit-lease-stop-requested", cross = function(engine) engine.stop_lease() end },
	{ name = "pause", reason = "script-pause-requested", cross = function(engine) engine.pause() end },
	{ name = "revoke", reason = "lease-revocation-requested", ends = true,
		cross = function(engine) engine.revoke("quit") end },
	{ name = "teardown_local", reason = "local-teardown", ends = true,
		cross = function(engine) engine.teardown_local() end },
}





-- ===============================
-- ===============================
-- ======= 1/ Told At Once =======
-- ===============================
-- ===============================

helpers.describe("what waits to deploy at a lifecycle boundary", function()
	helpers.it("is told why, whether it waited for the guardian or for the layout", function()
		for _, boundary in ipairs(BOUNDARIES) do
			for _, wait in ipairs({ "wait_for_guardian", "wait_for_layout" }) do
				fixture.with_running(nil, function(engine, world)
					local record = fixture[wait](engine, world)
					world.phase = "idle"
					boundary.cross(engine)
					helpers.assert_eq(record, { { false, boundary.reason } }, boundary.name .. " / " .. wait)
					for _, timer in ipairs(world.layout_timers) do timer.callback() end
					helpers.assert_eq(world.count("generator.build_karabiner_json"), 0, boundary.name)
				end)
			end
		end
	end)

	helpers.it("loses its automatic recovery, whose end names the boundary", function()
		for _, boundary in ipairs(BOUNDARIES) do
			fixture.with_running(nil, function(engine, world)
				local recovery = fixture.lose_lease(world)
				world.phase = "idle"
				boundary.cross(engine)
				helpers.assert_eq(recovery.running, false, boundary.name)
				helpers.assert_eq(world.logged("debug", "auto-recovery (" .. boundary.reason .. ")"), 1, boundary.name)
				recovery.callback()
				helpers.assert_eq(world.count("generator.build_karabiner_json"), 0, boundary.name)
			end)
		end
	end)

	helpers.it("is told that the bridge ends when it was turning the integration off", function()
		for _, boundary in ipairs(BOUNDARIES) do
			if boundary.ends then
				fixture.with_running(nil, function(engine, world)
					local record = fixture.wait_for_installer(engine, world)
					world.phase = "idle"
					boundary.cross(engine)
					helpers.assert_eq(record, { { false, "shutdown-in-progress" } }, boundary.name)
				end)
			end
		end
	end)

	helpers.it("keeps a settings edit that waited for the guardian, for the next launch", function()
		for _, boundary in ipairs(BOUNDARIES) do
			if boundary.ends then
				fixture.with_running(function(world)
					world.settings.tap_hold_config = { left_shift = { tap = "escape", hold = "layer" } }
				end, function(engine, world)
					fixture.wait_for_guardian(engine, world)
					local record, callback = fixture.recorder()
					helpers.assert_eq(engine.clear_all_bindings(callback), true)
					helpers.assert_eq(#record, 0, "the edit waits for the guardian")
					world.phase = "idle"
					boundary.cross(engine)
					helpers.assert_eq(record, { { true, "persisted-lifecycle-ending" } }, boundary.name)
					helpers.assert_eq(engine.settings_pending(), false)
					helpers.assert_eq(world.logged("error", "refused while"), 0, boundary.name)
				end)
			end
		end
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Nothing Starts Afterwards =======
-- ============================================
-- ============================================

helpers.describe("a bridge that ended", function()
	helpers.it("refuses to deploy, to change its switch and to recover, and says it is stopping", function()
		for _, boundary in ipairs(BOUNDARIES) do
			if boundary.ends then
				fixture.with_running(nil, function(engine, world)
					boundary.cross(engine)
					helpers.assert_eq(engine.is_running(), false, boundary.name)
					local record, callback = fixture.recorder()
					helpers.assert_eq(engine.regenerate(callback), false)
					helpers.assert_eq(engine.set_enabled(false, callback), false)
					helpers.assert_eq(record, { { false, "shutdown-in-progress" }, { false, "shutdown-in-progress" } })
					local armed = #world.timers
					world.publish_phase("failed", fixture.TOKEN)
					world.poison(fixture.TOKEN, "late")
					world.wake(fixture.WAKE.did_wake)
					world.change_layout("Ergopti")
					helpers.assert_eq(#world.timers, armed, boundary.name)
					helpers.assert_eq(world.count("lease.refresh_liveness"), 0, boundary.name)
				end)
			end
		end
	end)

	helpers.it("before its boot can still boot", function()
		for _, boundary in ipairs(BOUNDARIES) do
			fixture.with_bridge(nil, function(engine, world)
				boundary.cross(engine)
				helpers.assert_eq(engine.is_running(), false, boundary.name)
				helpers.assert_eq(world.boot(), true, boundary.name)
				helpers.assert_eq(engine.is_running(), true, boundary.name)
			end)
		end
	end)

	helpers.it("still runs after a stop or a pause", function()
		for _, boundary in ipairs(BOUNDARIES) do
			if not boundary.ends then
				fixture.with_running(nil, function(engine)
					boundary.cross(engine)
					helpers.assert_eq(engine.is_running(), true, boundary.name)
				end)
			end
		end
	end)
end)

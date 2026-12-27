--- tests/unit/keyboard/engine/lifecycle_resources/test_init_observers.lua

--- ==============================================================================
--- MODULE: Remap Bridge Boot Observers
--- DESCRIPTION:
--- A running bridge owns three observers: the variable writer's failures, the
--- active keyboard layout and the wake from sleep. Each is acquired once, a
--- refused one is explained, and none acts outside the running lifecycle.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local TOKEN = fixture.TOKEN





-- =============================================
-- =============================================
-- ======= 1/ The Variable Writer's Loss =======
-- =============================================
-- =============================================

helpers.describe("a variable writer that fails", function()
	helpers.it("has the lease recovered once its fence settles", function()
		fixture.with_running(nil, function(_, world)
			world.phase = "stopping"
			local armed = #world.timers
			world.poison(TOKEN, "write-failed")
			helpers.assert_eq(#world.timers, armed, "the old generation is still being fenced")
			helpers.assert_eq(world.logged("warn", TOKEN, "write-failed"), 1)
			world.phase = "idle"
			world.publish_phase("idle")
			helpers.assert_eq(#world.timers, armed + 1, "the settled fence arms the recovery")
		end)
	end)

	helpers.it("is ignored when the lease is another one, unreadable, or not ours any more", function()
		local cases = {
			{ "retired generation", function(world) world.token = fixture.OTHER_TOKEN end, 0 },
			{ "no snapshot", function(world) world.answer("lease.status", "active", nil) end, 0 },
			{ "unreadable status", function(world) world.raise("lease.status", "status-lost") end, 1 },
		}
		for _, case in ipairs(cases) do
			fixture.with_running(nil, function(_, world)
				local armed = #world.timers
				case[2](world)
				world.poison(TOKEN, "write-failed")
				helpers.assert_eq(world.logged("warn", "write-failed"), 0, case[1])
				helpers.assert_eq(world.logged("error", "status-lost"), case[3], case[1])
				world.on["lease.status"] = nil
				world.publish_phase("idle")
				helpers.assert_eq(#world.timers, armed, case[1])
			end)
		end
	end)

	helpers.it("is ignored before the bridge runs and after it was revoked", function()
		fixture.with_running(function(world)
			world.on["ke_variables.set_recovery_observer"] = function(observer)
				observer(TOKEN, "too-early")
				world.poison = observer
				return true
			end
		end, function(engine, world)
			helpers.assert_eq(world.count("lease.status"), 0, "nothing runs yet")
			engine.revoke("quit")
			world.poison(TOKEN, "too-late")
			helpers.assert_eq(world.count("lease.status"), 0, "nothing runs any more")
		end)
	end)

	helpers.it("must be observable, or the bridge fences its lease and refuses to start", function()
		local refusals = { function() error("observer-refused", 0) end, function() return false end,
			function() return 1 end }
		local rollbacks = { { function() return true end, 0 }, { function() return false end, 1 },
			{ function() error("stop-raised", 0) end, 1 } }
		for _, refusal in ipairs(refusals) do
			for _, rollback in ipairs(rollbacks) do
				fixture.with_bridge(function(world)
					world.on["ke_variables.set_recovery_observer"] = refusal
					world.on["lease.stop"] = rollback[1]
				end, function(engine, world)
					helpers.assert_eq(world.boot(), false)
					helpers.assert_eq(world.logged("error", "variable-writer recovery is unavailable"), 1)
					helpers.assert_eq(world.logged("error", "lease rollback after"), rollback[2])
					helpers.assert_eq(world.last("lease.stop")[1], "variable-writer-recovery-unavailable")
					helpers.assert_eq(world.count("watchers.start_input_source_watcher"), 0)
					helpers.assert_eq(engine.get_enabled(), false)
					local record, callback = fixture.recorder()
					helpers.assert_eq(engine.set_enabled(true, callback), false)
					helpers.assert_eq(record, { { false, "shutdown-in-progress" } })
				end)
			end
		end
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ The Layout Observer =======
-- ======================================
-- ======================================

helpers.describe("the keyboard layout observer", function()
	helpers.it("holds a regeneration back until the new layout settles", function()
		fixture.with_running(nil, function(engine, world)
			fixture.activate(engine, world)
			world.forget()
			local record = fixture.wait_for_layout(engine, world)
			helpers.assert_eq(world.count("generator.build_karabiner_json"), 0)
			helpers.assert_eq(#world.layout_timers, 1)
			world.layout_timers[1].callback()
			helpers.assert_eq(world.count("generator.build_karabiner_json"), 1)
			helpers.assert_eq(record, { { true, "already-active" } })
		end)
	end)

	helpers.it("redeploys for the first layout change of an active lease", function()
		fixture.with_running(nil, function(_, world)
			world.phase = "active"
			world.change_layout("Ergopti")
			world.layout_timers[1].callback()
			helpers.assert_eq(world.count("generator.build_karabiner_json"), 1)
		end)
	end)

	helpers.it("names itself when a change cannot be handled, and lets nothing escape", function()
		fixture.with_running(nil, function(_, world)
			world.raise("layout_timer.after", "no-timer")
			world.change_layout("Ergopti")
			helpers.assert_true(world.logged("error", "Could not schedule Layout-change layout refresh") > 0)
			world.change_layout(setmetatable({}, { __tostring = function() error("unreadable name", 0) end }))
			helpers.assert_eq(world.logged("error", "Input-source callback failed", "unreadable name"), 1)
		end)
	end)

	helpers.it("does nothing after the bridge was revoked", function()
		fixture.with_running(nil, function(engine, world)
			engine.teardown_local()
			world.change_layout("Ergopti")
			helpers.assert_eq(#world.layout_timers, 0)
			helpers.assert_eq(world.logged("start", "Layout change detected"), 0)
		end)
	end)

	helpers.it("is required: without it the bridge refuses to start and gives everything back", function()
		for _, answer in ipairs({ false, 1 }) do
			fixture.with_bridge(function(world) world.answer("watchers.start_input_source_watcher", answer) end,
				function(engine, world)
					helpers.assert_eq(world.boot(), false)
					helpers.assert_eq(world.logged("error", "layout observation is unavailable"), 1)
					helpers.assert_eq(world.last("ke_variables.clear_recovery_observer")[1], world.poison)
					helpers.assert_eq(world.count("wake.new"), 0)
					helpers.assert_eq(engine.get_enabled(), false)
					world.publish_phase("idle")
					helpers.assert_eq(world.count("ke_lifecycle.stop"), 0, "nothing runs, so nothing is released")
					local record, callback = fixture.recorder()
					helpers.assert_eq(engine.set_enabled(true, callback), false)
					helpers.assert_eq(record, { { false, "shutdown-in-progress" } })
				end)
		end
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ The Lease Phases =======
-- ===================================
-- ===================================

helpers.describe("the lease phases around a boot", function()
	helpers.it("release nothing before the bridge runs, and the live inputs afterwards", function()
		fixture.with_running(function(world)
			world.on["lease.init"] = function(listener)
				listener("idle")
				world.publish_phase = listener
				return true
			end
		end, function(_, world)
			helpers.assert_eq(world.count("ke_lifecycle.stop"), 0, "the lease settled before the bridge ran")
			helpers.assert_eq(world.count("classifier.clear_managed_set"), 1,
				"a boot forgets the keycodes an earlier generation owned")
			world.publish_phase("idle")
			helpers.assert_eq(world.count("ke_lifecycle.stop"), 1)
		end)
	end)

	helpers.it("shows the guardian's notice with the two ways to Login Items", function()
		for _, case in ipairs({ { "requires_approval", "lease.open_guardian_settings" },
			{ "unavailable", "shell.open" } }) do
			fixture.with_running(nil, function(engine, world)
				world.guardian = case[1]
				world.on["lease.probe_guardian_status"] = function(on_done) on_done(case[1]); return {} end
				fixture.wait_for_guardian(engine, world)
				helpers.assert_eq(world.count("notifications.notify"), 1, case[1])
				helpers.assert_eq(world.last("notifications.notify")[4](), true, "the click opens the settings")
				helpers.assert_eq(world.count(case[2]), 1, case[2])
			end)
		end
	end)

	helpers.it("lets the approval steps replace the notice", function()
		fixture.with_running(nil, function(engine, world)
			engine.set_approval_presenter(world.port("steps.present"))
			world.on["lease.probe_guardian_status"] = function(on_done) on_done("requires_approval"); return {} end
			fixture.wait_for_guardian(engine, world)
			helpers.assert_eq(world.count("steps.present"), 1)
			helpers.assert_eq(world.count("notifications.notify"), 0)
		end)
	end)

	helpers.it("removes Ergopti's rules at a boot with the integration off, and says when it could not", function()
		for _, removed in ipairs({ true, false }) do
			fixture.with_running(function(world)
				world.settings.enabled = false
				world.answer("rules.remove_managed_rules", removed, "unprovable-file", 0)
			end, function(engine, world)
				helpers.assert_eq(world.count("rules.remove_managed_rules"), 1)
				helpers.assert_eq(world.last("rules.remove_managed_rules")[1], "/home/.config/karabiner/karabiner.json")
				helpers.assert_eq(world.logged("error", "Karabiner integration off at startup", "unprovable-file"),
					removed and 0 or 1)
				helpers.assert_eq(#world.timers, 0, "no first-run wizard is due")
				helpers.assert_eq(engine.get_enabled(), false)
			end)
		end
		fixture.with_running(nil, function(_, world)
			helpers.assert_eq(world.count("rules.remove_managed_rules"), 0, "an enabled boot keeps them")
		end)
	end)
end)

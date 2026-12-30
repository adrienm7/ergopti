--- tests/unit/keyboard/engine/lifecycle_resources/test_owned_runtime.lua

--- ==============================================================================
--- MODULE: Owned Runtime In The Bridge's Lifecycle
--- DESCRIPTION:
--- With the app's own Karabiner runtime, the bridge binds its owner once, tells
--- the activation rule when it runs, pauses, resumes and ends, cleans the user's
--- own Karabiner file, and gives a Karabiner it closed back on a quit only.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local SHARED_FILE = "/home/.config/karabiner/karabiner.json"

--- Selects the owned runtime.
--- @param world table
local function owned(world) world.settings.runtime = "owned" end

--- The lifecycle the activation rule was last given.
--- @param world table
--- @return table lifecycle
local function wanted(world) return world.last("activation.reconcile")[1] end





-- ======================================
-- ======================================
-- ======= 1/ A Boot On The Owned =======
-- ======================================
-- ======================================

helpers.describe("a boot on the app's own runtime", function()
	helpers.it("binds the owner once and asks it to run", function()
		fixture.with_running(owned, function(engine, world)
			helpers.assert_eq(world.last("owner.init")[1], { ports = true })
			helpers.assert_eq(wanted(world), { running = true, paused = false })
			helpers.assert_eq(world.count("install_progress.attach"), 1)
			helpers.assert_eq(engine._owned.reconcile(), true)
			helpers.assert_eq({ world.count("owner.init"), world.count("activation_rule.new") }, { 1, 1 })
			helpers.assert_eq(#world.timers, 0, "the official application's wizard is not for this runtime")
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("never touches the owner on the shared runtime", function()
		fixture.with_running(nil, function(engine, world)
			engine.pause()
			engine.resume()
			engine.teardown_local()
			helpers.assert_eq(world.count("owner.init") + world.count("owner.stop") + world.count("owner_ports.new"), 0)
			helpers.assert_eq(world.count("rules.remove_managed_rules"), 0)
			helpers.assert_eq(#world.timers, 1, "the first-run wizard is due")
		end)
	end)

	helpers.it("starts without its runtime when the owner cannot be bound, and says why", function()
		local cases = {
			{ function(world) world.raise("owner_ports.new", "no-ports") end, "no-ports" },
			{ function(world) world.answer("owner.init", false) end, "already bound" },
		}
		for _, case in ipairs(cases) do
			fixture.with_running(function(world) owned(world); case[1](world) end, function(engine, world)
				helpers.assert_eq(world.logged("error", case[2]), 1)
				helpers.assert_eq(world.logged("error", "remapping stays off"), 1)
				helpers.assert_eq(world.count("activation_rule.new"), 0)
				engine.pause()
				helpers.assert_eq(world.logged("error", "could not follow the pause"), 1)
				engine.resume()
				helpers.assert_eq(world.logged("error", "could not follow the resume"), 1)
				engine.teardown_local()
				helpers.assert_eq(world.count("owner.stop"), 0, "an unbound owner is not stopped")
			end)
		end
	end)

	helpers.it("goes on without the install progress window, and says so", function()
		fixture.with_running(function(world) owned(world); world.raise("install_progress.attach", "no-window") end,
			function(_, world)
				helpers.assert_eq(world.logged("error", "progress could not be attached", "no-window"), 1)
				helpers.assert_eq(wanted(world), { running = true, paused = false })
			end)
	end)

	helpers.it("hands the activation rule the user's consent and the reload", function()
		for _, case in ipairs({ { true, true }, { false, false }, { nil, false } }) do
			fixture.with_running(function(world) owned(world); world.settings.close_other_instances = case[1] end,
				function(_, world)
					local ports = world.last("activation_rule.new")[1]
					helpers.assert_eq(ports.owner, package.loaded["keyboard.adapters.runtime.owner"])
					helpers.assert_eq(ports.consent(), case[2])
					ports.reload()
					helpers.assert_eq(world.count("hs.reload"), 1)
				end)
		end
	end)

	helpers.it("wants nothing to run and has no consent before the bridge runs", function()
		fixture.with_bridge(owned, function(engine, world)
			helpers.assert_eq(engine._owned.reconcile(), true)
			helpers.assert_eq(wanted(world), { running = false, paused = false })
			helpers.assert_eq(world.last("activation_rule.new")[1].consent(), false)
			world.last("activation.reconcile")[2]()
			helpers.assert_eq(world.count("generator.build_karabiner_json"), 0)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ The Admission =======
-- ================================
-- ================================

helpers.describe("the admission of the app's own runtime", function()
	helpers.it("deploys the owned file, while the integration is on", function()
		for _, enabled in ipairs({ true, false }) do
			fixture.with_running(function(world) owned(world); world.settings.enabled = enabled end,
				function(_, world)
					world.answer("owner.admitted", true)
					world.last("activation.reconcile")[2]()
					helpers.assert_eq(world.count("generator.deploy_owned_config"), enabled and 1 or 0)
					if enabled then
						helpers.assert_eq(world.last("generator.deploy_owned_config")[2],
							"/home" .. package.loaded["keyboard.adapters.karabiner.ke_paths"].OWNED.CONFIG_FILE:sub(2))
					end
					helpers.assert_eq(world.logged("error", ""), 0)
				end)
		end
	end)

	helpers.it("says when it could not deploy, and does nothing once the bridge was revoked", function()
		for _, revoked in ipairs({ false, true }) do
			fixture.with_running(owned, function(engine, world)
				if revoked then engine.revoke("quit") end
				world.last("activation.reconcile")[2]()
				helpers.assert_eq(world.logged("error", "admitted but its configuration could not be requested"),
					revoked and 0 or 1)
			end)
		end
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 3/ The User's Own Karabiner =======
-- ===========================================
-- ===========================================

helpers.describe("the user's own Karabiner file on an owned boot", function()
	helpers.it("loses the rules an earlier build left there", function()
		for _, answer in ipairs({ { true, "removed", 2 }, { true, "removed", 1 }, { true, "unchanged", 0 },
			{ false, "unprovable-file", 0 } }) do
			fixture.with_running(function(world)
				owned(world)
				world.answer("rules.remove_managed_rules", answer[1], answer[2], answer[3])
			end, function(engine, world)
				helpers.assert_eq(world.last("rules.remove_managed_rules")[1], SHARED_FILE)
				helpers.assert_eq(world.count("rules.remove_managed_rules"), 1)
				helpers.assert_eq(world.logged("info", "Removed " .. answer[3] .. " rule(s)", SHARED_FILE),
					answer[3] > 0 and 1 or 0)
				helpers.assert_eq(world.logged("error", "Owned runtime migration", "unprovable-file"),
					answer[1] and 0 or 1)
				helpers.assert_eq(engine._owned.retire_shared_rules(), answer[1])
			end)
		end
	end)

	helpers.it("is not read when this boot writes elsewhere", function()
		fixture.with_running(function(world)
			owned(world)
			world.env[fixture.OUTPUT_ENV] = "/ci/karabiner.json"
		end, function(engine, world)
			helpers.assert_eq(engine._owned.retire_shared_rules(), true)
			helpers.assert_eq(world.count("rules.remove_managed_rules"), 0)
			world.answer("owner.admitted", true)
			engine.regenerate()
			helpers.assert_eq(world.last("generator.deploy_owned_config")[2], "/ci/karabiner.json")
		end)
	end)

	helpers.it("is not read either when the override arrives at a second attempt, or is empty", function()
		fixture.with_bridge(function(world) owned(world); world.answer("lease.init", false) end,
			function(_, world)
				helpers.assert_eq(world.boot(), false)
				world.on["lease.init"] = nil
				world.env[fixture.OUTPUT_ENV] = "/ci/karabiner.json"
				helpers.assert_eq(world.boot(), true)
				helpers.assert_eq(world.count("rules.remove_managed_rules"), 0)
			end)
		fixture.with_running(function(world) owned(world); world.env[fixture.OUTPUT_ENV] = "" end,
			function(engine, world)
				helpers.assert_eq(world.last("rules.remove_managed_rules")[1], SHARED_FILE, "an empty override is none")
				world.forget()
				engine._owned.shared_config = ""
				helpers.assert_eq(engine._owned.retire_shared_rules(), true)
				helpers.assert_eq(world.count("rules.remove_managed_rules"), 0)
			end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 4/ Pause, Resume And Quit =======
-- =========================================
-- =========================================

helpers.describe("The app's own runtime follows the bridge", function()
	helpers.it("stops on a pause and runs again on a resume, once each", function()
		fixture.with_running(owned, function(engine, world)
			world.forget()
			for _ = 1, 2 do engine.pause() end
			helpers.assert_eq(world.count("activation.reconcile"), 1)
			helpers.assert_eq(wanted(world), { running = true, paused = true })
			for _ = 1, 2 do engine.resume() end
			helpers.assert_eq(world.count("activation.reconcile"), 2)
			helpers.assert_eq(wanted(world), { running = true, paused = false })
			engine.pause()
			helpers.assert_eq(wanted(world), { running = true, paused = true })
			engine.revoke("quit")
			engine._owned.reconcile()
			helpers.assert_eq(wanted(world), { running = false, paused = true })
			helpers.assert_eq(world.logged("error", "could not follow"), 0)
		end)
	end)

	helpers.it("stops on a pause even with the integration off or an installer that will not stop", function()
		for _, prepare in ipairs({ function(world) world.settings.enabled = false end,
			function(world) fixture.load_onboarding(world, false) end }) do
			fixture.with_running(function(world) owned(world); prepare(world) end, function(engine, world)
				helpers.assert_eq(engine.pause(), false)
				helpers.assert_eq(wanted(world), { running = true, paused = true })
				engine.resume()
				helpers.assert_eq(wanted(world), { running = true, paused = false })
			end)
		end
	end)

	helpers.it("is released once at the end, and the user's Karabiner comes back on a quit only", function()
		for reason, restored in pairs({ hammerspoon_quit = 1, hammerspoon_reload = 0 }) do
			fixture.with_running(owned, function(engine, world)
				world.on["lease.stop"] = function(_, done) done(true, "fenced"); return true end
				helpers.assert_eq(engine.shutdown(reason), true)
				helpers.assert_eq({ world.count("owner.stop"), world.count("owner.release") }, { 1, 1 })
				helpers.assert_eq(world.count("activation.restore_if_closed"), restored, reason)
				helpers.assert_eq(engine.teardown_local(), true)
				helpers.assert_eq(world.count("owner.stop"), 1, "a released owner is not stopped again")
			end)
		end
	end)

	helpers.it("keeps the owner, and the user's Karabiner closed, while the runtime is retained", function()
		for _, port in ipairs({ "owner.stop", "owner.release" }) do
			for _, answer in ipairs({ false, 1 }) do
				fixture.with_running(owned, function(engine, world)
					world.answer(port, answer)
					helpers.assert_eq(engine.teardown_local(), false, port)
					helpers.assert_eq(world.logged("error", "still retained after teardown"), 1, port)
					helpers.assert_eq(world.count("activation.restore_if_closed"), 0, port)
					world.on[port] = nil
					helpers.assert_eq(engine.teardown_local(), true, port)
					helpers.assert_eq({ world.count("owner.stop"), world.count("activation.restore_if_closed") }, { 2, 1 })
				end)
			end
		end
	end)

	helpers.it("reports a stop that raises, and one whose activation was never built", function()
		fixture.with_running(owned, function(engine, world)
			world.raise("owner.stop", "capture-lost")
			helpers.assert_eq(engine.teardown_local(), false)
			helpers.assert_eq(world.logged("error", "local Karabiner teardown failed", "capture-lost"), 1)
		end)
		fixture.with_bridge(function(world) owned(world); world.raise("activation_rule.new", "no-rule") end,
			function(engine, world)
				helpers.assert_eq(pcall(world.boot), false)
				helpers.assert_eq(engine.teardown_local(), true, "the bound owner is released all the same")
				helpers.assert_eq(world.count("owner.release"), 1)
			end)
	end)
end)

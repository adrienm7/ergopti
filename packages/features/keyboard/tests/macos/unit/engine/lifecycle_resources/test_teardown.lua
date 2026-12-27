--- tests/unit/keyboard/engine/lifecycle_resources/test_teardown.lua

--- ==============================================================================
--- MODULE: Remap Bridge Local Teardown
--- DESCRIPTION:
--- Everything a boot or an activation acquired is released once, and only after
--- the lease is fenced. A resource that refuses keeps the teardown unfinished,
--- is named, never stops the others from being released, and is retried alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

--- Brings every local resource of a shared-runtime bridge to life.
--- @param engine table
--- @param world table
local function acquire_everything(engine, world)
	fixture.activate(engine, world)
	fixture.load_onboarding(world)
	package.loaded["keyboard.engine.runtime.relayed_actions"] = { stop = world.port("relayed.stop") }
	world.change_layout("Ergopti")
	world.phase = "idle"
	world.forget()
end

-- Each release port, how often one teardown calls it, and what its refusal says.
local RELEASES = {
	{ "ke_variables.clear_recovery_observer", 1, "recovery observer cleanup failed" },
	{ "onboarding.stop", 1, "Karabiner local teardown: onboarding" },
	{ "wake.stop", 1, "Wake watcher stop failed" },
	{ "classifier.clear_managed_set", 1, "classifier clear failed" },
	{ "registrar.unbind", 4, "hotkey teardown failed" },
	{ "relayed.stop", 1 },
	{ "layout_timer.stop", 1, "Layout rebuild timer stop failed" },
	{ "watchers.stop_input_source_watcher", 1, "Input-source watcher stop failed" },
	{ "ke_lifecycle.stop", 1, "lifecycle teardown failed" },
}





-- =================================
-- =================================
-- ======= 1/ Every Resource =======
-- =================================
-- =================================

helpers.describe("the local teardown of the remap bridge", function()
	helpers.it("releases each resource once, and nothing twice", function()
		fixture.with_running(nil, function(engine, world)
			acquire_everything(engine, world)
			helpers.assert_eq(engine.teardown_local(), true)
			for _, release in ipairs(RELEASES) do
				helpers.assert_eq(world.count(release[1]), release[2], release[1])
			end
			helpers.assert_eq(world.timers[1].running, false, "the first-run wizard is not due any more")
			helpers.assert_eq(world.last("ke_variables.clear_recovery_observer")[1], world.poison)
			helpers.assert_eq(world.logged("error", ""), 0)
			world.forget()
			helpers.assert_eq(engine.teardown_local(), true)
			for _, name in ipairs({ "ke_variables.clear_recovery_observer", "wake.stop", "registrar.unbind",
				"layout_timer.stop", "timer.cancel" }) do
				helpers.assert_eq(world.count(name), 0, name .. " was already released")
			end
		end)
	end)

	helpers.it("keeps a resource that refuses, releases the others and retries that one", function()
		local refusals = { ["answers false"] = function() return false end,
			["raises"] = function() error("synthetic refusal", 0) end }
		for _, release in ipairs(RELEASES) do
			for how, refusal in pairs(refusals) do
				if release[1] ~= "relayed.stop" or how ~= "raises" then
					fixture.with_running(nil, function(engine, world)
						local case = release[1] .. " " .. how
						acquire_everything(engine, world)
						world.on[release[1]] = refusal
						helpers.assert_eq(engine.teardown_local(), false, case)
						if release[3] then helpers.assert_true(world.logged("error", release[3]) > 0, case) end
						helpers.assert_eq(world.logged("error", "local teardown is incomplete"), 1, case)
						helpers.assert_eq(world.logged("error", "local Karabiner teardown failed"), 1, case)
						for _, other in ipairs(RELEASES) do
							helpers.assert_eq(world.count(other[1]), other[2], case .. " / " .. other[1])
						end
						world.on[release[1]] = nil
						world.forget()
						helpers.assert_eq(engine.teardown_local(), true, case .. ", then agrees")
						helpers.assert_eq(world.count(release[1]), release[2], case .. ", then agrees")
					end)
				end
			end
		end
	end)

	helpers.it("is unfinished while a recovery or wizard timer will not cancel", function()
		for _, index in ipairs({ 1, 2 }) do
			fixture.with_running(nil, function(engine, world)
				local recovery = fixture.lose_lease(world)
				helpers.assert_eq(recovery, world.timers[2])
				world.phase = "idle"
				world.on["timer.cancel"] = function(timer) return timer ~= world.timers[index] end
				helpers.assert_eq(engine.teardown_local(), false, "timer " .. index)
				world.on["timer.cancel"] = nil
				helpers.assert_eq(engine.teardown_local(), true, "timer " .. index)
			end)
		end
	end)

	helpers.it("accepts a layout timer that stops without an answer", function()
		fixture.with_running(nil, function(engine, world)
			acquire_everything(engine, world)
			world.on["layout_timer.stop"] = function() return nil end
			helpers.assert_eq(engine.teardown_local(), true)
		end)
	end)

	helpers.it("takes only true for an answer from the strict owners", function()
		for _, name in ipairs({ "ke_variables.clear_recovery_observer", "wake.stop", "classifier.clear_managed_set",
			"relayed.stop", "watchers.stop_input_source_watcher", "ke_lifecycle.stop" }) do
			fixture.with_running(nil, function(engine, world)
				acquire_everything(engine, world)
				world.on[name] = function() return 1 end
				helpers.assert_eq(engine.teardown_local(), false, name)
			end)
		end
	end)
end)





-- ============================
-- ============================
-- ======= 2/ The Fence =======
-- ============================
-- ============================

helpers.describe("the local teardown behind the lease", function()
	helpers.it("runs only once the lease is provably idle or never started", function()
		for phase, allowed in pairs({ idle = true, uninitialized = true, active = false, paused = false,
			stopping = false, fencing = false, failed = false }) do
			fixture.with_running(nil, function(engine, world)
				world.phase = phase
				helpers.assert_eq(engine.teardown_local(), allowed, phase)
				helpers.assert_eq(world.count("wake.stop"), allowed and 1 or 0, phase)
				helpers.assert_eq(world.logged("error", "exact lease phase is '" .. phase .. "'"), allowed and 0 or 1)
				helpers.assert_eq(world.last("lease.status")[1], { before_init = "uninitialized" })
			end)
		end
	end)

	helpers.it("refuses while the lease cannot be read", function()
		fixture.with_running(nil, function(engine, world)
			world.raise("lease.status", "status-lost")
			helpers.assert_eq(engine.teardown_local(), false)
			helpers.assert_eq(world.logged("error", "Cannot verify the exact lease", "status-lost"), 1)
			helpers.assert_eq(world.logged("error", ""), 1)
			helpers.assert_eq(world.count("wake.stop"), 0)
		end)
	end)

	helpers.it("has nothing to release before a boot", function()
		fixture.with_bridge(function(world) world.phase = "uninitialized" end, function(engine, world)
			helpers.assert_eq(engine.teardown_local(), true)
			for _, release in ipairs(RELEASES) do helpers.assert_eq(world.count(release[1]), 0, release[1]) end
			helpers.assert_eq(world.logged("start", "Stopping Karabiner bridge"), 0)
		end)
	end)

	helpers.it("stays unfinished before a boot when the installer will not stop", function()
		fixture.with_bridge(nil, function(engine, world)
			fixture.load_onboarding(world, function() return false end)
			helpers.assert_eq(engine.teardown_local(), false)
		end)
	end)

	helpers.it("waits for a settings file that is not released", function()
		fixture.with_bridge(function(world)
			world.settings_status = "absent"
			world.answer("config.save_user_config", false, "unverified", {})
			world.answer("receipt.settle_publication", false)
		end, function(engine, world)
			helpers.assert_eq(world.boot(), false)
			helpers.assert_eq(engine.teardown_local(), false)
			helpers.assert_eq(world.logged("error", "Karabiner local teardown refused while"), 1)
			helpers.assert_eq(world.count("lease.status"), 0)
			world.on["receipt.settle_publication"] = nil
			helpers.assert_eq(engine.teardown_local(), true)
		end)
	end)
end)

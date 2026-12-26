--- tests/unit/keyboard/engine/lifecycle_resources/test_first_run_wizard.lua

--- ==============================================================================
--- MODULE: Deferred First-Run Wizard
--- DESCRIPTION:
--- A boot defers one health check of the Karabiner installation. Its timer is
--- owned: a refused one is rolled back and retried a bounded number of times, a
--- queued callback of a timer that was given up does nothing, and a wizard that
--- fails never reaches the timer.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

local ATTEMPTS = 3





-- =============================
-- =============================
-- ======= 1/ The Wizard =======
-- =============================
-- =============================

helpers.describe("the first-run wizard", function()
	helpers.it("runs once, after the delay of the shared registry", function()
		fixture.with_running(nil, function(_, world)
			fixture.load_onboarding(world)
			helpers.assert_eq(#world.timers, 1)
			local timer = world.timers[1]
			helpers.assert_eq(timer.delay, require("core.timing.engine.timings").sec("ui", "onboarding_startup_delay_ms"))
			helpers.assert_eq(world.count("onboarding.wizard"), 0, "it never blocks the boot")
			timer.callback()
			timer.callback()
			helpers.assert_eq(world.count("onboarding.wizard"), 1)
			helpers.assert_eq(world.count("timer.cancel"), 1, "the delivered timer is released")
			helpers.assert_eq(world.last("timer.cancel")[1], timer)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("runs even when its delivered timer will not go, and says so", function()
		fixture.with_running(nil, function(_, world)
			fixture.load_onboarding(world)
			world.answer("timer.cancel", false)
			world.timers[1].callback()
			world.timers[1].callback()
			helpers.assert_eq(world.count("onboarding.wizard"), 1)
			helpers.assert_eq(world.logged("error", "First-run wizard delivery", "3/3"), 1)
		end)
	end)

	helpers.it("contains its own failure", function()
		fixture.with_running(nil, function(_, world)
			fixture.load_onboarding(world)
			world.raise("onboarding.wizard", "no-window")
			world.timers[1].callback()
			helpers.assert_eq(world.logged("error", "First-run wizard callback failed", "no-window"), 1)
		end)
	end)

	helpers.it("does not run for a bridge that is already ending", function()
		fixture.with_running(nil, function(engine, world)
			fixture.load_onboarding(world)
			world.env[fixture.GUARDIAN_ENV] = "unavailable"
			-- The revocation tells the waiting caller before it reaches the timer.
			engine.regenerate(function() world.timers[1].callback() end)
			engine.revoke("quit")
			helpers.assert_eq(world.count("onboarding.wizard"), 0)
		end)
	end)

	helpers.it("does not run once a pause gave its timer up, even one that will not cancel", function()
		fixture.with_running(nil, function(engine, world)
			world.answer("timer.cancel", false)
			local record, callback = fixture.recorder()
			helpers.assert_eq(engine.pause(callback), false)
			helpers.assert_eq(record, { { false, "onboarding-stop-incomplete" } })
			fixture.load_onboarding(world)
			world.timers[1].callback()
			helpers.assert_eq(world.count("onboarding.wizard"), 0)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Its Timer =======
-- ============================
-- ============================

helpers.describe("the first-run wizard's timer", function()
	helpers.it("is asked for three times at most, and its absence does not stop the boot", function()
		local refusals = {
			{ "raises", function() error("no-timer", 0) end },
			{ "answers nothing", function() return nil end },
			{ "commits without a handle", function() return nil, true end },
			{ "answers a wrong handle", function() return "timer", true end },
		}
		for _, refusal in ipairs(refusals) do
			fixture.with_running(function(world) world.on["timer.after"] = refusal[2] end, function(engine, world)
				helpers.assert_eq(world.count("timer.after"), ATTEMPTS, refusal[1])
				helpers.assert_eq(world.logged("error", "timer acquisition attempt"), ATTEMPTS, refusal[1])
				helpers.assert_eq(world.logged("error", "could not be scheduled or settled"), 1, refusal[1])
				helpers.assert_eq(world.count("timer.cancel"), 0, refusal[1])
				helpers.assert_eq(engine.is_running(), true, refusal[1])
			end)
		end
	end)

	helpers.it("is rolled back when it was not committed, then asked for again", function()
		for _, committed in ipairs({ false, 1 }) do
			local handles = {}
			fixture.with_running(function(world)
				world.on["timer.after"] = function(_, callback)
					local handle = { timer = {}, callback = callback }
					handles[#handles + 1] = handle
					if #handles == 1 then return handle, committed end
					return handle, true
				end
			end, function(_, world)
				fixture.load_onboarding(world)
				helpers.assert_eq(#handles, 2)
				helpers.assert_eq(world.count("timer.cancel"), 1)
				helpers.assert_eq(world.last("timer.cancel")[1], handles[1])
				helpers.assert_eq(world.logged("error", "could not be scheduled"), 0)
				handles[1].callback()
				helpers.assert_eq(world.count("onboarding.wizard"), 0, "the refused timer is inert")
				handles[2].callback()
				helpers.assert_eq(world.count("onboarding.wizard"), 1)
			end)
		end
	end)

	helpers.it("is not asked for again while a refused one will not go", function()
		fixture.with_running(function(world)
			world.on["timer.after"] = function() return { timer = {} }, false end
			world.answer("timer.cancel", false)
		end, function(_, world)
			helpers.assert_eq({ world.count("timer.after"), world.count("timer.cancel") }, { 1, ATTEMPTS })
			helpers.assert_eq(world.logged("error", "First-run wizard acquisition rollback"), ATTEMPTS)
			helpers.assert_eq(world.logged("error", "could not be scheduled or settled"), 1)
		end)
	end)
end)

helpers.describe("the first-run wizard's timer, fired early or canceled", function()
	helpers.it("runs nothing when it fires before it is committed", function()
		local attempts = 0
		fixture.with_running(function(world)
			fixture.load_onboarding(world)
			world.on["timer.after"] = function(_, callback)
				attempts = attempts + 1
				if attempts == 1 then error("no-timer", 0) end
				callback()
				return { timer = {} }, true
			end
		end, function(_, world)
			helpers.assert_eq(attempts, 2)
			helpers.assert_eq(world.count("onboarding.wizard"), 0)
		end)
	end)

	helpers.it("is canceled with three tries at most, and only true proves it", function()
		for _, case in ipairs({ { "agrees at the last try", 3, true }, { "never agrees", 4, false } }) do
			for _, refusal in ipairs({ function() return false end, function() return 1 end,
				function() error("stuck", 0) end }) do
				fixture.with_running(nil, function(engine, world)
					world.on["timer.cancel"] = function()
						if world.count("timer.cancel") >= case[2] then return true end
						return refusal()
					end
					helpers.assert_eq(engine.teardown_local(), case[3], case[1])
					helpers.assert_eq(world.count("timer.cancel"), ATTEMPTS, case[1])
					helpers.assert_eq(world.logged("error", "cancellation attempt"), case[3] and 2 or 3, case[1])
					helpers.assert_eq(world.logged("error", "wizard timer settlement failed"), case[3] and 0 or 1)
				end)
			end
		end
	end)
end)

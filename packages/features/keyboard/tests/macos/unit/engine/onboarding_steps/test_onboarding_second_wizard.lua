--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_second_wizard.lua

--- ==============================================================================
--- MODULE: Karabiner Wizard Restarted Around a Stop
--- DESCRIPTION:
--- The wizard can start again while a stop still waits for an install to exit, or
--- from inside the end of its own wait: the stop is answered when that second wait
--- ends too, and the timer of the newest run is always the one a stop cancels.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local STOPPED = { true, "onboarding-stopped" }

--- Runs a scenario whose wizard waits for the extension's approval.
--- @param run function fn(world, scheduler): world.wizard() starts a run, and
---   world.stopped_install() leaves a stop waiting for a download to exit.
local function waiting(run)
	World.run({}, function(world)
		world.onboarding.health_check = function()
			return { all_ok = false, ke_installed = true, grabber_present = true, grabber_running = true,
				sysext_activated = false }
		end
		world.onboarding.is_sysext_activated = function() return world.ready == true end
		world.onboarding.open_system_extensions_pane = function() end
		world.wizard = function()
			world.choices[#world.choices + 1] = "karabiner.onboarding.btn_open_settings"
			return world.onboarding.run_first_run_wizard()
		end
		world.answered = {}
		world.stopped_install = function(on_answer)
			local task = World.advance(world, "download")
			world.onboarding.stop(function(ok, detail)
				world.answered[#world.answered + 1] = { ok, detail }
				if on_answer then on_answer() end
			end)
			return task
		end
		run(world, require("core.events.timer_scheduler"))
	end)
end

helpers.describe("a wizard started before a stop is answered", function()
	helpers.it("has its wait end before the stop is", function()
		waiting(function(world)
			local task = world.stopped_install()
			world.wizard()
			local wait = world.calls.timers[#world.calls.timers]
			task:complete(15, "", "")
			helpers.assert_eq(world.answered, {}, "the second wait still runs")
			world.ready = true
			wait.callback()
			helpers.assert_eq(world.answered, { STOPPED })
		end)
	end)

	helpers.it("lets the stop be answered when its own wait could not be armed", function()
		waiting(function(world, scheduler)
			local task = world.stopped_install()
			local every, attempts = scheduler.every, 0
			scheduler.every = function(...)
				attempts = attempts + 1
				if attempts > 1 then return every(...) end
				task:complete(15, "", "")
				return nil, false
			end
			world.wizard()
			helpers.assert_eq(attempts, 2, "a second timer is tried")
			helpers.assert_eq(world.answered, { STOPPED })
		end)
	end)

	helpers.it("answers false when the answer to that stop stops it", function()
		waiting(function(world)
			local task = world.stopped_install(function() world.onboarding.stop() end)
			world.wizard()
			task:complete(15, "", "")
			local dialogs = #world.dialogs
			helpers.assert_eq(world.wizard(), false)
			helpers.assert_eq(world.answered, { STOPPED })
			helpers.assert_eq(#world.dialogs, dialogs, "the stopped run asks nothing")
		end)
	end)
end)

helpers.describe("a wizard started again from the end of its own wait", function()
	helpers.it("keeps the new wait, which a stop then cancels", function()
		waiting(function(world, scheduler)
			world.wizard()
			world.ready = true
			local cancel = scheduler.cancel
			scheduler.cancel = function(handle)
				scheduler.cancel = cancel
				world.wizard()
				return cancel(handle)
			end
			world.calls.timers[1].callback()
			helpers.assert_eq(#world.calls.timers, 2)
			helpers.assert_eq(world.calls.timers[2].cancelled, false)
			helpers.assert_eq(world.onboarding.stop(), true)
			helpers.assert_eq(world.calls.timers[2].cancelled, true, "no wait outlives the stop")
		end)
	end)

	helpers.it("keeps the next step when a look ended that wait twice", function()
		waiting(function(world)
			local looks = 0
			world.onboarding.is_sysext_activated = function()
				looks = looks + 1
				if looks == 1 then world.calls.timers[1].callback() end
				return true
			end
			world.wizard()
			world.calls.timers[1].callback()
			helpers.assert_eq(#world.calls.timers, 2)
			helpers.assert_eq(world.onboarding.stop(), true)
			helpers.assert_eq(world.calls.timers[2].cancelled, true, "the stop knows the next step's timer")
		end)
	end)
end)

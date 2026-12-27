--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_overlapping_calls.lua

--- ==============================================================================
--- MODULE: Karabiner Onboarding, Calls Inside Calls
--- DESCRIPTION:
--- A stop, a wizard or a task's exit can arrive inside another call: while a
--- task is created or signaled, while a timer is armed or canceled, while a stop
--- waits. Each caller is answered once, with what happened to its own stop, and
--- no timer, download or question outlives it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local KEY = "karabiner.onboarding."
local CANCELED = ("Installer %s."):format("cancelled")
local STOPPED = { true, "onboarding-stopped" }

--- Stops the onboarding; its answers land in world.answers.
local function stop(world)
	world.answers = world.answers or {}
	return world.onboarding.stop(function(...) world.answers[#world.answers + 1] = { ... } end)
end

--- Runs the wizard up to its wait for the system extension.
local function wizard(world)
	world.onboarding.health_check = function()
		return { all_ok = false, ke_installed = true, grabber_present = true, grabber_running = true,
			sysext_activated = false }
	end
	world.onboarding.is_sysext_activated = function() return world.ready == true end
	world.onboarding.open_system_extensions_pane = function() end
	world.choices[#world.choices + 1] = KEY .. "btn_open_settings"
	return world.onboarding.run_first_run_wizard()
end

helpers.describe("karabiner onboarding: a call inside a task's call", function()
	helpers.it("a stop while the cached DMG's check is created downloads nothing in its place", function()
		World.run({ files = { [World.CACHE_PATH] = true } }, function(world)
			local new = hs.task.new
			hs.task.new = function(...)
				new(...)
				world.onboarding.stop()
				return nil
			end
			World.install(world)
			helpers.assert_eq(world.outcomes, { { false, CANCELED } })
			helpers.assert_eq({ world.notices, world.commands, world.uuids }, { {}, {}, 0 })
			helpers.assert_eq(#world.calls.tasks, 1)
		end)
	end)

	helpers.it("a task that exits in each of two nested signals ends once", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			local signals = 0
			function task:terminate()
				signals = signals + 1
				self:complete(15, "", "")
				if signals == 1 then world.onboarding.stop() end
				return self
			end
			helpers.assert_eq(world.onboarding.stop(), true)
			helpers.assert_eq(signals, 2)
			World.assert_logged(world, "warn", "Duplicate download completion ignored for installer epoch 1.")
			helpers.assert_eq({ #world.calls.removes, world.outcomes }, { 1, { { false, CANCELED } } })
		end)
	end)

	helpers.it("refused signals of the past do not spoil a stop that works", function()
		World.run({ terminate_results = { download = { false, false } } }, function(world)
			local task = World.advance(world, "download")
			world.onboarding.stop()
			helpers.assert_eq(world.calls.fire_next_timer(), true)
			helpers.assert_eq(task.terminate_calls, 2, "the retry is refused too")
			function task:terminate() self:complete(15, "", "") return self end
			stop(world)
			helpers.assert_eq(world.answers, { STOPPED })
		end)
	end)
end)

helpers.describe("karabiner onboarding: a call inside a timer's call", function()
	helpers.it("a wizard started inside a cancellation keeps its own timer until it is stopped", function()
		World.run({}, function(world)
			local scheduler = require("core.events.timer_scheduler")
			wizard(world)
			local cancel = scheduler.cancel
			scheduler.cancel = function(handle)
				scheduler.cancel = cancel
				wizard(world)
				return cancel(handle)
			end
			helpers.assert_eq(wizard(world), false, "the outer wizard gives way to the inner one")
			helpers.assert_eq({ #world.calls.timers, world.calls.timers[2].cancelled }, { 2, false })
			helpers.assert_eq(world.onboarding.stop(), true)
			helpers.assert_eq(world.calls.timers[2].cancelled, true)
		end)
	end)

	helpers.it("a late tick of a replaced wizard leaves the timer of the new one alone", function()
		World.run({}, function(world)
			wizard(world)
			wizard(world)
			world.calls.timers[1].callback()
			helpers.assert_eq(world.calls.timers[2].cancelled, false)
			helpers.assert_eq(world.onboarding.stop(), true)
			helpers.assert_eq(world.calls.timers[2].cancelled, true, "the stop still finds it")
		end)
	end)

	helpers.it("a stop that ends the wizard's wait still waits for the install", function()
		World.run({}, function(world)
			wizard(world)
			local task = World.advance(world, "download")
			stop(world)
			helpers.assert_eq(world.calls.timers[1].cancelled, true)
			helpers.assert_eq(world.answers, {})
			task:complete(15, "", "")
			helpers.assert_eq(world.answers, { STOPPED })
		end)
	end)

	helpers.it("a stop is answered once the wizard started meanwhile ends its wait", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			stop(world)
			wizard(world)
			local wait = world.calls.timers[#world.calls.timers]
			task:complete(15, "", "")
			helpers.assert_eq(world.answers, {}, "the wizard's timer still runs")
			world.ready = true
			wait.callback()
			helpers.assert_eq(world.answers, { STOPPED })
		end)
	end)

	helpers.it("a stop whose task exits while a timer fails to arm is answered then", function()
		World.run({}, function(world)
			local task = World.advance(world, "download")
			stop(world)
			local scheduler = require("core.events.timer_scheduler")
			local before
			scheduler.every = function()
				if not before then
					task:complete(15, "", "")
					before = #world.answers
				end
				error("no timer", 0)
			end
			wizard(world)
			helpers.assert_eq({ before, world.answers }, { 0, { STOPPED } })
		end)
	end)
end)

helpers.describe("karabiner onboarding: a timer refused, then canceled, while the install exits", function()
	--- Stops an install and a wizard whose timer refuses that stop's cancellations.
	local function refused(run)
		World.run({}, function(world)
			local scheduler = require("core.events.timer_scheduler")
			wizard(world)
			local wait, task = world.calls.timers[1], World.advance(world, "download")
			local cancel = scheduler.cancel
			scheduler.cancel = function(handle)
				if handle == wait then return false end
				return cancel(handle)
			end
			stop(world)
			helpers.assert_eq({ world.answers, wait.cancelled }, { {}, false })
			run(world, wait, task, function() scheduler.cancel = cancel end)
		end)
	end

	helpers.it("(stop-timer-settled-late) a later stop that cancels it leaves nothing to report", function()
		refused(function(world, wait, task, let_go)
			let_go()
			stop(world)
			helpers.assert_eq({ world.answers, wait.cancelled }, { {}, true })
			task:complete(15, "", "")
			helpers.assert_eq(world.answers, { STOPPED, STOPPED })
		end)
	end)

	helpers.it("(stop-timer-settled-late) so does the timer's own next tick", function()
		refused(function(world, wait, task, let_go)
			let_go()
			wait.callback()
			helpers.assert_eq(wait.cancelled, true)
			task:complete(15, "", "")
			helpers.assert_eq(world.answers, { STOPPED })
		end)
	end)

	helpers.it("a timer still refused is reported to every caller, and to them alone", function()
		refused(function(world, _, task, let_go)
			stop(world)
			task:complete(15, "", "")
			local incomplete = { false, "onboarding-stop-incomplete" }
			helpers.assert_eq(world.answers, { incomplete, incomplete })
			let_go()
			local second = World.advance(world, "download")
			world.answers = {}
			stop(world)
			wizard(world)
			second:complete(15, "", "")
			helpers.assert_eq(world.answers, {}, "the next stop waits for its own timer")
			world.onboarding.stop()
			helpers.assert_eq(world.answers, { STOPPED })
		end)
	end)
end)

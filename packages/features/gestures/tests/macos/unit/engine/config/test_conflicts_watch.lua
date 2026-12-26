--- tests/unit/gestures/engine/config/test_conflicts_watch.lua

--- ==============================================================================
--- MODULE: System Gesture Settings Recheck
--- DESCRIPTION:
--- The recheck timer, what makes a tick read, what a changed answer tells the
--- menu, what boot reports and how a timer that will not stop is retried.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.system_conflicts_fixture")

local ON = "TrackpadThreeFingerTapGesture = 2;"
local OFF = "TrackpadThreeFingerTapGesture = 0;"
local SETTINGS = "com.apple.systempreferences"

--- Ticks once, settles what it started and returns the number of processes.
local function tick(env, timers, output)
	local before = #env.tasks
	timers.armed[#timers.armed].tick()
	local started = #env.tasks - before
	env.answer(output or OFF)
	return started
end

helpers.describe("system gesture settings recheck", function()
	helpers.it("arms one twenty-second timer and reads only when something can have changed", function()
		Fixture.with(function(env)
			local timers, front = Fixture.scheduler(), Fixture.front()
			env.read(OFF)
			helpers.assert_eq(env.subject.start_watch(timers, front), true)
			helpers.assert_eq(env.subject.start_watch(timers, front), true)
			helpers.assert_eq(#timers.armed, 1)
			helpers.assert_eq(timers.armed[1].interval, 20)
			helpers.assert_eq(env.texts("debug"), { "System gesture settings recheck armed." })
			helpers.assert_eq(env.texts("warn"), {})
			for period = 1, 2 do
				for number = 1, 14 do helpers.assert_eq(tick(env, timers), 0, period .. ":" .. number) end
				helpers.assert_eq(tick(env, timers), 4, "the fifteenth tick is five minutes")
				helpers.assert_eq(tick(env, timers), 0, "Settings never came to the front")
				for _ = 1, 13 do tick(env, timers) end
				helpers.assert_eq(tick(env, timers), 4)
			end
			front.activate(SETTINGS)
			helpers.assert_eq(tick(env, timers), 4)
		end)
	end)

	helpers.it("reads once after Settings left, and ignores other applications", function()
		Fixture.with(function(env)
			local timers, front = Fixture.scheduler(), Fixture.front()
			env.read(OFF)
			env.subject.start_watch(timers, front)
			front.activate("com.apple.Safari")
			helpers.assert_eq(tick(env, timers), 0)
			front.activate(SETTINGS)
			front.activate("com.apple.Safari")
			helpers.assert_eq(tick(env, timers), 4)
			helpers.assert_eq(tick(env, timers), 0)
		end)
	end)

	helpers.it("counts the slow period from zero, at the start and after each read", function()
		Fixture.with(function(env)
			local Timings = require("core.timing.engine.timings")
			local real_sec = Timings.sec
			local periods = { system_prefs_recheck_ms = 1, system_prefs_idle_recheck_ms = 3 }
			Timings.sec = function(section, key) return periods[key] or real_sec(section, key) end
			local ok, err = xpcall(function()
				local timers = Fixture.scheduler()
				env.read(OFF)
				env.subject.start_watch(timers, Fixture.front())
				local reads = {}
				for number = 1, 6 do reads[number] = tick(env, timers) end
				helpers.assert_eq(reads, { 0, 0, 4, 0, 0, 4 })
			end, debug.traceback)
			Timings.sec = real_sec
			if not ok then error(err, 0) end
		end)
	end)
end)

helpers.describe("system gesture recheck ownership", function()
	helpers.it("never reads from a timer it could not cancel", function()
		Fixture.with(function(env)
			local timers = Fixture.scheduler()
			env.subject.start_watch(timers, Fixture.front())
			timers.cancel_answer = false
			helpers.assert_eq(env.subject.stop_watch(), false)
			timers.armed[1].tick()
			helpers.assert_eq(#env.tasks, 0)
		end)
	end)

	helpers.it("keeps the timer armed while the previous one was being canceled", function()
		Fixture.with(function(env)
			local timers = Fixture.scheduler()
			env.subject.start_watch(timers, Fixture.front())
			local cancel, reentered = timers.cancel, false
			timers.cancel = function(handle)
				if not reentered then
					reentered = true
					helpers.assert_eq(env.subject.start_watch(timers, Fixture.front()), true)
				end
				return cancel(handle)
			end
			env.subject.stop_watch()
			helpers.assert_eq(#timers.armed, 2)
			helpers.assert_eq(env.subject.stop_watch(), true)
			helpers.assert_eq(timers.cancelled[#timers.cancelled], timers.armed[2])
		end)
	end)

	helpers.it("shares one read between overlapping rechecks and notifies once", function()
		Fixture.with(function(env)
			local changes = 0
			env.read(OFF)
			env.subject.set_state_listener(function() changes = changes + 1 end)
			env.logs = {}
			for _ = 1, 3 do helpers.assert_eq(env.subject.recheck(), true) end
			env.answer(ON)
			helpers.assert_eq(changes, 1)
			helpers.assert_eq(#env.texts("info"), 1)
			helpers.assert_eq(env.texts("error"), {}, "a listener that works is no error")
		end)
	end)

	helpers.it("reads again when asked after a shutdown canceled a recheck", function()
		Fixture.with(function(env)
			env.subject.recheck()
			for _, task in ipairs(env.tasks) do task.on_terminate = function() task.settled = true end end
			helpers.assert_eq(env.subject.restore_all_overrides(), true)
			helpers.assert_eq(env.subject.recheck(), true)
			helpers.assert_eq(#env.tasks, 8)
		end)
	end)
end)

helpers.describe("system gesture recheck ticks", function()
	helpers.it("reads on every tick while nothing or only part is known", function()
		Fixture.with(function(env)
			local timers = Fixture.scheduler()
			env.subject.start_watch(timers, Fixture.front())
			helpers.assert_eq(tick(env, timers), 4)
			env.subject.refresh()
			env.tasks[#env.tasks - 3].finish(1, "", "permission denied")
			env.answer(OFF)
			helpers.assert_eq(tick(env, timers), 4, "a failed domain is read again")
			helpers.assert_eq(tick(env, timers), 0)
		end)
	end)

	helpers.it("reads on every tick and says so when activations cannot be followed", function()
		for _, front in ipairs({ { watch = function() return nil end }, { watch = function() error("denied") end } }) do
			Fixture.with(function(env)
				local timers = Fixture.scheduler()
				env.read(OFF)
				helpers.assert_eq(env.subject.start_watch(timers, front), true)
				helpers.assert_eq(tick(env, timers), 4)
				helpers.assert_eq(tick(env, timers), 4)
				helpers.assert_eq(env.texts("warn"),
					{ "Application activations are unavailable; the gesture settings are read on every recheck." })
				helpers.assert_eq(env.subject.stop_watch(), true)
			end)
		end
	end)

	helpers.it("uses the shared timer scheduler and front application by default", function()
		Fixture.with(function(env)
			local timers, front = Fixture.scheduler(), Fixture.front()
			package.loaded["core.events.timer_scheduler"] = timers
			package.loaded["hotstrings.adapters.front_application"] = front
			helpers.assert_eq(env.subject.start_watch(), true)
			helpers.assert_eq(#timers.armed, 1)
			helpers.assert_type(front.activate, "function")
		end)
	end)
end)

helpers.describe("system gesture recheck timer arming", function()
	helpers.it("refuses a timer that did not commit, and drops it", function()
		local answers = {
			raised = function() error("no timer") end,
			nothing = function() return nil, true end,
			uncommitted = function() return { id = 1 }, false end,
			["not a table"] = function() return 7, false end,
		}
		for name, every in pairs(answers) do
			Fixture.with(function(env)
				local broken, broken_cancels = Fixture.scheduler(), 0
				broken.every = every
				broken.cancel = function() broken_cancels = broken_cancels + 1; return true end
				local front = Fixture.front()
				helpers.assert_eq(env.subject.start_watch(broken, front), false, name)
				helpers.assert_eq(env.texts("error"),
					{ "The system gesture settings recheck could not be scheduled." }, name)
				helpers.assert_nil(front.activate, name)
				local timers = Fixture.scheduler()
				helpers.assert_eq(env.subject.start_watch(timers, front), true, name)
				helpers.assert_eq(broken_cancels, 0, name)
			end)
		end
	end)

	helpers.it("keeps an uncommitted timer that exists, and cancels it before arming another", function()
		Fixture.with(function(env)
			local stuck = Fixture.scheduler()
			local handle = { timer = true }
			stuck.every = function() return handle, false end
			helpers.assert_eq(env.subject.start_watch(stuck, Fixture.front()), false)
			local timers = Fixture.scheduler()
			stuck.cancel_answer = "yes"
			helpers.assert_eq(env.subject.start_watch(timers, Fixture.front()), false, "only true cancels")
			stuck.cancel_raises = true
			helpers.assert_eq(env.subject.start_watch(timers, Fixture.front()), false)
			helpers.assert_eq(#timers.armed, 0)
			stuck.cancel_raises, stuck.cancel_answer = false, true
			helpers.assert_eq(env.subject.start_watch(timers, Fixture.front()), true)
			helpers.assert_eq(stuck.cancelled[#stuck.cancelled], handle)
			helpers.assert_eq(#timers.armed, 1)
		end)
	end)

	helpers.it("cancels a timer stopped while it was being armed, and never reads from it", function()
		Fixture.with(function(env)
			local timers, front = Fixture.scheduler(), Fixture.front()
			local stopped_while_starting, early_tick
			local arm = timers.every
			timers.every = function(interval, on_tick)
				local handle, committed = arm(interval, on_tick)
				on_tick()
				early_tick = #env.tasks
				stopped_while_starting = env.subject.stop_watch()
				return handle, committed
			end
			helpers.assert_eq(env.subject.start_watch(timers, front), false)
			helpers.assert_eq(early_tick, 0, "not active yet")
			helpers.assert_eq(stopped_while_starting, false)
			helpers.assert_eq(timers.cancelled, { timers.armed[1] })
			helpers.assert_nil(front.activate)
			timers.armed[1].tick()
			helpers.assert_eq(#env.tasks, 0)
			helpers.assert_eq(env.subject.stop_watch(), true)
			helpers.assert_eq(#timers.cancelled, 1, "already released")
		end)
	end)
end)

helpers.describe("system gesture recheck stop and listener", function()
	helpers.it("stops the activation watcher once and retries only what failed", function()
		Fixture.with(function(env)
			local timers, front = Fixture.scheduler(), Fixture.front()
			helpers.assert_eq(env.subject.stop_watch(), true, "nothing to stop")
			env.subject.start_watch(timers, front)
			front.stop_raises = true
			helpers.assert_eq(env.subject.stop_watch(), false)
			helpers.assert_eq(#timers.cancelled, 0)
			local errors = env.texts("error")
			helpers.assert_true(errors[1]:find("^The System Settings watcher remains pending cleanup: .*stop raised"), errors[1])
			front.stop_raises, timers.cancel_answer = false, false
			helpers.assert_eq(env.subject.stop_watch(), false)
			helpers.assert_eq(env.texts("error")[2], "The system gesture settings recheck remains pending cleanup.")
			helpers.assert_eq(env.subject.restore_all_overrides(), false, "the timer is still owned")
			timers.cancel_answer = true
			helpers.assert_eq(env.subject.restore_all_overrides(), true)
			helpers.assert_eq(front.stops, 2)
			local cancels = #timers.cancelled
			helpers.assert_eq(env.subject.stop_watch(), true)
			helpers.assert_eq(#timers.cancelled, cancels)
		end)
	end)

	helpers.it("tells the listener once per change, with every slot state", function()
		Fixture.with(function(env)
			local changes = 0
			env.read(OFF)
			env.subject.set_state_listener(function() changes = changes + 1 end)
			env.logs = {}
			helpers.assert_eq(env.subject.recheck(), true)
			env.answer(OFF)
			helpers.assert_eq(changes, 0)
			helpers.assert_eq(env.texts("info"), {})
			env.subject.recheck()
			env.answer(ON)
			helpers.assert_eq(changes, 1)
			helpers.assert_eq(env.texts("info"), { "System gesture settings changed: "
				.. "tap_2_conflict=free,swipe_2_conflict=taken,tap_3_conflict=taken,swipe_3_horiz_conflict=free,"
				.. "swipe_3_vert_conflict=free,swipe_4_horiz_conflict=taken,swipe_4_up_conflict=taken,"
				.. "swipe_4_down_conflict=free." })
		end)
	end)
end)

helpers.describe("system gesture recheck listener failures", function()
	helpers.it("survives a raising, missing or removed listener", function()
		Fixture.with(function(env)
			env.read(OFF)
			env.subject.recheck(); env.answer(ON)
			helpers.assert_eq(env.texts("error"), {}, "no listener, nothing to call")
			env.subject.set_state_listener(function() error("listener broke") end)
			env.subject.recheck(); env.answer(OFF)
			local errors = env.texts("error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find("^Gesture state listener failed: .*listener broke") ~= nil, errors[1])
			env.subject.set_state_listener(42)
			env.subject.recheck(); env.answer(ON)
			helpers.assert_eq(#env.texts("error"), 1)
		end)
	end)

	helpers.it("can recheck again after a read was refused", function()
		Fixture.with(function(env)
			env.on_spawn = function(task, index)
				if index == 1 then task.start_answer = false end
				return task.handle
			end
			env.subject.refresh()
			env.on_spawn = nil
			env.answer(OFF)
			env.tasks[1].settled = false
			helpers.assert_eq(env.subject.recheck(), false)
			helpers.assert_eq(env.subject.recheck(), false, "not left pending")
			env.tasks[1].settled = true
			helpers.assert_eq(env.subject.recheck(), true)
			helpers.assert_eq(#env.tasks, 8)
		end)
	end)
end)

helpers.describe("system gesture report at boot", function()
	--- Starts the module as boot does and settles the read with `output`.
	local function boot(env, actions, is_enabled, output)
		package.loaded["core.events.timer_scheduler"] = Fixture.scheduler()
		package.loaded["hotstrings.adapters.front_application"] = Fixture.front()
		local accepted = env.subject.apply_all_overrides(actions, is_enabled)
		env.answer(output)
		return accepted
	end
	local function yes() return true end
	local ENABLED = "Native macOS gesture 'tap_3_conflict' is enabled and overlaps slot tap_3."

	helpers.it("refuses a missing assignment table", function()
		Fixture.with(function(env)
			helpers.assert_nil(env.subject.apply_all_overrides(nil, yes))
			helpers.assert_eq(env.texts("error"), { "apply_all_overrides(): active_actions must be a table." })
			helpers.assert_eq(#env.tasks, 0)
		end)
	end)

	helpers.it("arms the recheck, reads and reports the bound conflicts once", function()
		Fixture.with(function(env)
			helpers.assert_eq(boot(env, { tap_3 = "lookup" }, yes, ON), true)
			helpers.assert_eq(#package.loaded["core.events.timer_scheduler"].armed, 1)
			helpers.assert_eq(env.texts("info"), { ENABLED })
			helpers.assert_eq(env.notices, {}, "a slot macOS holds opens no dialog")
			boot(env, { swipe_4_left = "lookup" }, yes, ON)
			helpers.assert_eq(env.texts("info"), { ENABLED }, "boot reports once")
		end)
	end)

	helpers.it("waits for a committed start before reporting", function()
		Fixture.with(function(env)
			boot(env, { tap_3 = "lookup" }, nil, ON)
			boot(env, { tap_3 = "lookup" }, function() return false end, ON)
			boot(env, { tap_3 = "lookup" }, function() return "yes" end, ON)
			helpers.assert_eq(env.texts("info"), {})
			helpers.assert_eq(env.texts("error"), {})
			boot(env, { tap_3 = "lookup" }, yes, ON)
			helpers.assert_eq(env.texts("info"), { ENABLED })
		end)
	end)

	helpers.it("claims nothing when the read found no preference", function()
		Fixture.with(function(env)
			boot(env, { tap_3 = "lookup" }, yes, "")
			helpers.assert_eq(env.texts("info"), {})
		end)
	end)

	helpers.it("answers false when the read is refused", function()
		Fixture.with(function(env)
			env.on_spawn = function(task, index)
				if index == 1 then task.start_answer = false end
				return task.handle
			end
			env.subject.refresh()
			env.on_spawn = nil
			env.answer(OFF)
			env.tasks[1].settled = false
			helpers.assert_eq(boot(env, {}, yes, OFF), false)
		end)
	end)
end)

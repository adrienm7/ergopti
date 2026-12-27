--- tests/unit/shortcuts/engine/apps_actions/test_apps_timer_guards.lua

--- ==============================================================================
--- MODULE: Guards Around the App Actions' Timers and Processes
--- DESCRIPTION:
--- A scheduler or a process that calls back twice, late or from inside another
--- call, and what the parent admits while a timer is still being acquired.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

--- Counts the calls the module makes to one scheduler method.
local function count_calls(w, name)
	local calls = { total = 0 }
	w.scheduler[name] = function(real, ...)
		calls.total = calls.total + 1
		return real(...)
	end
	return calls
end

--- Opens the home folder behind a launched manager, so that a timer is owned.
local function deferred(w)
	w.launchable["qspace"] = true
	return w.apps.open_finder()
end

helpers.describe("admission while a timer is being acquired", function()
	helpers.it("refuses another action while the observer is registered", function()
		World.run(function(w)
			local admitted
			w.scheduler.onSettled = function(real, ...)
				admitted = w.apps.open_settings()
				return real(...)
			end
			deferred(w)
			helpers.assert_eq(admitted, false)
		end)
	end)

	helpers.it("refuses another action while a committed timer has no native handle", function()
		World.run(function(w)
			local admitted
			w.scheduler.after = function() return { timer = nil }, true end
			w.scheduler.onSettled = function(real, ...)
				admitted = w.apps.open_settings()
				return real(...)
			end
			deferred(w)
			helpers.assert_eq(admitted, false)
		end)
	end)

	helpers.it("registers no observer for a refused timer that holds nothing", function()
		World.run(function(w)
			local registrations = count_calls(w, "onSettled")
			w.queue_timer({ start = "false" })
			deferred(w)
			helpers.assert_eq(registrations.total, 0)
		end)
	end)

	helpers.it("owns nothing when the scheduler claims a success without a handle", function()
		World.run(function(w)
			w.scheduler.after = function() return nil, true end
			helpers.assert_eq(deferred(w), true)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)
end)

helpers.describe("one observer per owned capability", function()
	helpers.it("registers a timer once, however often its cleanup is refused", function()
		World.run(function(w)
			local registrations = count_calls(w, "onSettled")
			w.queue_timer({ stop = "false" })
			deferred(w)
			w.apps.pause_apps_actions()
			w.apps.pause_apps_actions()
			helpers.assert_eq(registrations.total, 1)
		end)
	end)

	helpers.it("registers a process once, however often its termination stays pending", function()
		World.run(function(w)
			local registrations = 0
			w.on_shell = function(shell)
				local register = shell.onSettled
				shell.onSettled = function(observer)
					registrations = registrations + 1
					return register(observer)
				end
			end
			w.apps.open_finder()
			w.apps.pause_apps_actions()
			w.apps.pause_apps_actions()
			helpers.assert_eq(registrations, 1)
		end)
	end)
end)

helpers.describe("repeated and nested settlement", function()
	helpers.it("runs a deferred action delivered twice only once", function()
		World.run(function(w)
			local deliver
			w.scheduler.after = function(real, delay, callback)
				deliver = callback
				return real(delay, callback)
			end
			deferred(w)
			w.timers[1]:fire()
			w.shells[1].deliver(true)
			deliver()
			helpers.assert_eq(#w.shells, 1)
		end)
	end)

	helpers.it("cancels no timer whose delivery is already running", function()
		World.run(function(w)
			local cancels = count_calls(w, "cancel")
			local at_delivery, at_pause
			w.on_shell = function()
				at_delivery = cancels.total
				w.apps.pause_apps_actions()
				at_pause = cancels.total
			end
			deferred(w)
			w.timers[1]:fire()
			helpers.assert_eq(at_pause, at_delivery)
		end)
	end)

	helpers.it("leaves alone the timers a nested pause already stopped", function()
		World.run(function(w)
			deferred(w)
			deferred(w)
			local handles, nested = {}, false
			w.scheduler.cancel = function(real, handle)
				handles[#handles + 1] = handle
				if not nested then
					nested = true
					w.apps.pause_apps_actions()
				end
				return real(handle)
			end
			helpers.assert_eq(w.apps.pause_apps_actions(), true)
			-- The interrupted cancel, then the nested pause's two.
			helpers.assert_eq(#handles, 3)
		end)
	end)

	helpers.it("leaves alone the processes a nested pause already ended", function()
		World.run(function(w)
			local terminations, nested = 0, false
			w.on_shell = function(shell)
				shell.terminate = function()
					terminations = terminations + 1
					if not nested then
						nested = true
						w.apps.pause_apps_actions()
					end
					shell.settle()
					return true, "settled"
				end
				shell.onSettled = function() return true end
			end
			w.apps.open_finder()
			w.apps.open_finder()
			helpers.assert_eq(w.apps.pause_apps_actions(), true)
			helpers.assert_eq(terminations, 3)
		end)
	end)
end)

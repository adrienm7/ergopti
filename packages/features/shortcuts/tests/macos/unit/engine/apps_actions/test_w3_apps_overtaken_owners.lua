--- tests/unit/shortcuts/engine/apps_actions/test_w3_apps_overtaken_owners.lua

--- ==============================================================================
--- MODULE: App Action Owners Overtaken From Inside a Native Call
--- DESCRIPTION:
--- A scheduler, process handle or transaction that calls back while the app
--- actions are still looking at it: what stays owned, what is admitted and what
--- runs a second time.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

--- Makes the next process handle run `hook` when one of its methods is first read.
local function on_first_read(w, method, hook)
	w.on_shell = function(shell)
		w.on_shell = nil
		local value, pending = shell[method], true
		shell[method] = nil
		setmetatable(shell, { __index = function(_, key)
			if key ~= method then return nil end
			if pending then
				pending = false
				hook(shell)
			end
			return value
		end })
	end
end

helpers.describe("a process handle looked at before it is committed", function()
	helpers.it("admits no other action while the handle is being checked", function()
		World.run(function(w)
			local admitted
			on_first_read(w, "onSettled", function() admitted = w.apps.open_settings() end)
			w.apps.open_finder()
			helpers.assert_eq(admitted, false)
		end)
	end)

	helpers.it("delivers a result reported during that check once", function()
		World.run(function(w)
			on_first_read(w, "onSettled", function(shell) shell.report(true, "none") end)
			w.apps.open_downloads()
			helpers.assert_eq(#w.launches, 7, "each file manager is tried once")
		end)
	end)
end)

helpers.describe("a process that ends while its result is handled", function()
	helpers.it("stays owned until the next settlement when a pause arrives with it", function()
		World.run(function(w)
			w.on_launch = function()
				w.on_launch = nil
				w.shells[1].settle()
				w.apps.pause_apps_actions()
			end
			w.apps.open_downloads()
			w.shells[1].report(true, "none")
			helpers.assert_eq(w.apps.has_pending_apps_action(), true)
			helpers.assert_eq(w.apps.pause_apps_actions(), true)
		end)
	end)

	helpers.it("registers nothing on a process released while it was being ended", function()
		World.run(function(w)
			local registrations, asked, nested = 0, 0, false
			w.on_shell = function(shell)
				-- The observer is refused at the start, so nothing observes yet.
				shell.onSettled = function()
					registrations = registrations + 1
					return registrations > 1
				end
				shell.isSettled = function()
					asked = asked + 1
					return asked == 1
				end
				shell.terminate = function()
					if not nested then
						nested = true
						w.apps.pause_apps_actions()
					end
					return true, "pending"
				end
			end
			w.apps.open_finder()
			local register = registrations
			w.apps.pause_apps_actions()
			helpers.assert_eq(registrations, register)
		end)
	end)
end)

--- A committed timer whose native handle is already gone.
local function handleless_after(w, on_read)
	w.scheduler.after = function()
		local pending = true
		return setmetatable({}, { __index = function(_, key)
			if key == "timer" and pending then
				pending = false
				on_read()
			end
		end }), true
	end
end

helpers.describe("a timer overtaken while it is registered", function()
	helpers.it("is dropped by its observer, without a native cancel", function()
		World.run(function(w)
			local cancels = 0
			w.launchable["qspace"] = true
			handleless_after(w, function()
				w.apps.pause_apps_actions()
				w.apps.resume_apps_actions()
			end)
			w.scheduler.onSettled = function(_, _, observer)
				observer()
				return true
			end
			w.scheduler.cancel = function()
				cancels = cancels + 1
				return true
			end
			w.apps.open_finder()
			helpers.assert_eq(cancels, 0)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)

	helpers.it("keeps admission closed while a delivery that already ran is being registered", function()
		World.run(function(w)
			local admitted
			w.launchable["qspace"] = true
			w.scheduler.after = function(_, _, callback)
				callback()
				return { timer = nil }, true
			end
			w.scheduler.onSettled = function()
				admitted = w.apps.open_settings()
				return true
			end
			w.apps.open_finder()
			helpers.assert_eq(admitted, false)
		end)
	end)
end)

helpers.describe("a parent paused and resumed", function()
	helpers.it("launches nothing for the home folder while paused", function()
		World.run(function(w)
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.apps.open_finder(), false)
			helpers.assert_eq(#w.launches, 0)
			helpers.assert_eq(#w.activations, 0)
		end)
	end)

	helpers.it("reads nothing of the environment for Downloads while paused", function()
		World.run(function(w)
			local reads, getenv = 0, os.getenv
			w.apps.pause_apps_actions()
			os.getenv = function(name)
				reads = reads + 1
				return getenv(name)
			end
			local answer = w.apps.open_downloads()
			os.getenv = getenv
			helpers.assert_eq(answer, false)
			helpers.assert_eq(reads, 0)
		end)
	end)

	helpers.it("stays paused when a resume ends with work still owned", function()
		World.run(function(w)
			local terminations = 0
			w.on_shell = function(shell)
				w.on_shell = nil
				shell.terminate = function()
					terminations = terminations + 1
					-- The pause, then the resume, which resumes again from inside.
					if terminations == 2 then
						w.apps.resume_apps_actions()
						w.apps.open_finder()
					elseif terminations == 3 then
						shell.settle()
						return true, "settled"
					end
					return true, "pending"
				end
			end
			w.apps.open_finder()
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.apps.resume_apps_actions(), false)
			helpers.assert_eq(w.apps.is_apps_actions_paused(), true)
		end)
	end)
end)

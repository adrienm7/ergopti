--- tests/unit/core/lifecycle/engine/driver_control/test_session_cleanup.lua

--- ==============================================================================
--- MODULE: Driver Control Session Cleanup
--- DESCRIPTION:
--- Pins what a session does with a timer the scheduler refuses or cannot cancel,
--- and which session file it withdraws when it stops.
---
--- FEATURES & RATIONALE:
--- 1. The session file proves the driver can be asked. Another driver's file, or
---    one that cannot be read, must never be removed on its behalf.
--- 2. A refused native cleanup stays owned: a session that forgot its timer or its
---    watcher would report a clean stop while they still run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.core.lifecycle.driver_control_session")

local with_session, start, ring = Session.run, Session.start, Session.ring
local request_text, assert_log = Session.request_text, Session.assert_log
local SESSION, REQUEST, RESULT, TOKEN = Session.SESSION, Session.REQUEST, Session.RESULT, Session.TOKEN

helpers.describe("driver control session: the deferred request", function()
	for _, case in ipairs({
		{ "the scheduler raises", function() error("no scheduler") end, 0, "no scheduler" },
		{ "no handle is returned", function() return nil, true end, 0, "scheduler refused activation" },
		{ "the timer is not committed", function(_, timer) return timer, false end, 1, "scheduler refused activation" },
		{ "the commit is not exact", function(_, timer) return timer, "armed" end, 1, "scheduler refused activation" },
		{ "the work is delivered inline", function(run, timer) run(); return timer, true end, 1,
			"delivery preceded activation commitment" },
		{ "the session is stopped meanwhile", function(_, timer, session) session:stop(); return timer, true end, 1,
			"the session was retired during activation" },
	}) do
		helpers.it("runs nothing and keeps the request when " .. case[1], function()
			with_session(function(session, world)
				start(session, world)
				local timer, late = {}, nil
				world.ports.defer = function(run)
					late = run
					return case[2](run, timer, session)
				end
				world.files[REQUEST] = request_text("r1")
				helpers.assert_eq(session:queue_request(), false)
				late()
				helpers.assert_eq(world.files[REQUEST], request_text("r1"))
				helpers.assert_nil(world.files[RESULT])
				helpers.assert_eq(#world.cancelled, case[3])
				helpers.assert_eq(world.cancelled[1], case[3] == 1 and timer or nil)
				assert_log(world, "timer did not commit; request remains available for retry: ")
				helpers.assert_contains(world.log[1], case[4])
				helpers.assert_eq(session:stop(), true)
				helpers.assert_eq(#world.cancelled, case[3], "nothing is left to cancel")
			end)
		end)
	end

	helpers.it("does not claim to have stopped while its timer has no handle yet", function()
		with_session(function(session, world)
			start(session, world)
			local nested
			local healthy = world.ports.defer
			world.ports.defer = function(run)
				nested = session:stop()
				return healthy(run)
			end
			session:queue_request()
			helpers.assert_eq(nested, false)
			helpers.assert_eq(world.cancelled, { world.timers[1] })
		end)
	end)

	helpers.it("runs nothing when releasing its timer stops the session", function()
		with_session(function(session, world)
			start(session, world)
			world.ports.cancel = function() session:stop(); return true end
			ring(world, request_text("r1"))
			helpers.assert_eq(world.files[REQUEST], request_text("r1"))
			helpers.assert_eq(#world.reloads, 0)
		end)
	end)

	helpers.it("logs a timer that cannot be cancelled and keeps it", function()
		for _, case in ipairs({
			{ function() error("stop interrupted") end, "stop interrupted" },
			{ function() return false end, "retained: false" },
			{ function() return "stopped" end, "retained: stopped" },
		}) do
			with_session(function(session, world)
				start(session, world)
				session:queue_request()
				local healthy = world.ports.cancel
				world.ports.cancel = case[1]
				helpers.assert_eq(session:stop(), false)
				assert_log(world, "deferred control request could not stop; exact ownership ")
				helpers.assert_contains(world.log[1], case[2])
				world.ports.cancel = healthy
				helpers.assert_eq(session:stop(), true)
				helpers.assert_eq(world.cancelled, { world.timers[1] })
			end)
		end
	end)
end)

helpers.describe("driver control session: withdrawal", function()
	helpers.it("stops a session that never started without reading another driver's file", function()
		with_session(function(session, world)
			world.files[SESSION] = "another driver"
			world.ports.read = function() error("nothing was published") end
			helpers.assert_eq(session:stop(), true)
			helpers.assert_eq(world.files[SESSION], "another driver")
			assert_log(world)
		end)
	end)

	helpers.it("removes only a file that names its own token", function()
		for text, removed in pairs({
			['{"pid":1,"token":"' .. TOKEN .. '"}'] = true,
			['"token":"' .. TOKEN .. '"'] = true,
			['{"token":"' .. TOKEN .. '0"}'] = false,
			['{"previous":"' .. TOKEN .. '"}'] = false,
			[""] = false,
		}) do
			with_session(function(session, world)
				start(session, world)
				world.files[SESSION] = text
				helpers.assert_eq(session:stop(), true)
				helpers.assert_eq(world.files[SESSION] == nil, removed, text)
			end)
		end
	end)

	for _, case in ipairs({
		{ "its state is an error", function(world) return world.files[SESSION], "error" end },
		{ "it has no content", function() return nil, "ok" end },
	}) do
		helpers.it("keeps the file and the debt when " .. case[1], function()
			with_session(function(session, world)
				start(session, world)
				local healthy = world.ports.read
				world.ports.read = function() return case[2](world) end
				helpers.assert_eq(session:stop(), false)
				helpers.assert_not_nil(world.files[SESSION])
				assert_log(world, "session file could not be withdrawn: false")
				world.ports.read = healthy
				helpers.assert_eq(session:stop(), true)
				helpers.assert_nil(world.files[SESSION])
			end)
		end)
	end
end)

helpers.describe("driver control session: owed cleanup", function()
	helpers.it("runs a release left by a refused removal until it settles, then never again", function()
		with_session(function(session, world)
			start(session, world)
			local releases, settled = 0, false
			world.ports.remove_session = function(path)
				world.files[path] = nil
				return false, "lock held", {}, function() releases = releases + 1; return settled end
			end
			helpers.assert_eq(session:stop(), false)
			helpers.assert_eq(session:stop(), false)
			settled = true
			helpers.assert_eq(session:stop(), true)
			helpers.assert_eq(session:stop(), true)
			helpers.assert_eq(releases, 2)
		end)
	end)

	helpers.it("runs no release for a removal that succeeded, or that left none", function()
		with_session(function(session, world)
			start(session, world)
			world.ports.remove_session = function() return false, "refused", {}, "no function" end
			helpers.assert_eq(session:stop(), false)
			world.ports.remove_session = function(path)
				world.files[path] = nil
				return true, nil, nil, function() error("a settled removal owes no release") end
			end
			helpers.assert_eq(session:stop(), true)
			helpers.assert_eq(session:stop(), true)
		end)
	end)

	helpers.it("names a folder watcher that did not stop", function()
		with_session(function(session, world)
			start(session, world)
			world.watcher.stop = function() error("watcher collected") end
			helpers.assert_eq(session:stop(), false)
			assert_log(world, "control folder watcher could not stop")
			helpers.assert_contains(world.log[1], "watcher collected")
		end)
	end)
end)

return true

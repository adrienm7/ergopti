--- tests/unit/metrics/engine/physical/history/test_lease_session_release.lua

--- ==============================================================================
--- MODULE: When A History Session Lets Its Capture Go (macOS)
--- DESCRIPTION:
--- A session that lets its native capture go too early leaves keys counted by
--- nobody, or stops the capture of its successor. These cases state when the
--- capture is stopped, when its scope is released, and what the session answers
--- while a call is still in flight.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

local CAPTURE = "metrics.engine.capture.physical_capture"
local CLOCK = "shortcuts.adapters.physical_observation_clock"
local COORDINATOR = "metrics.engine.capture.physical_history_coordinator"

--- Wraps one function of a scripted collaborator before the session captures it.
local function wrap(name, method, build)
	local collaborator = package.loaded[name]
	collaborator[method] = build(collaborator[method])
end

--- Prepares a session whose collaborators `script` adjusted first.
local function prepared(script, body)
	world.run(function(w)
		script(w)
		w.session = w.adapter.init(32, w.refused)
		body(w, w.session)
	end)
end

--- Runs `during(w)` inside the named query of the coordinator.
local function in_coordinator(method, during)
	return function(w)
		wrap(COORDINATOR, "new", function(new) return function(...)
			local coordinator = new(...)
			local original = coordinator[method]
			coordinator[method] = function(...)
				during(w)
				return original(...)
			end
			return coordinator
		end end)
	end
end

--- Leaves the session with a clock but no coordinator to own it.
local function without_coordinator()
	package.loaded[COORDINATOR].new = function() error("coordinator broke") end
end

helpers.describe("the native capture of a history session", function()
	helpers.it("is stopped once even when its child had already ended", function()
		world.legacy(function(w, session)
			world.bound(w)
			w.capture_settled = true
			session.stop()
			helpers.assert_eq(w.capture_stops, 1)
			session.stop()
			helpers.assert_eq(w.capture_stops, 1)
			helpers.assert_eq(session.status().reason, nil)
		end)
	end)

	helpers.it("names the failure of its own stop, and never over an earlier reason", function()
		local function script() package.loaded[CAPTURE].stop = function() error("native stop broke") end end
		prepared(script, function(w, session)
			world.bound(w)
			helpers.assert_eq(session.stop(), true)
			helpers.assert_eq(session.status().reason, "physical_history_capture_stop_failed")
		end)
		prepared(script, function(w, session)
			world.bound(w)
			w.answers.capture_ready = false
			w.ports.baseline_ready()
			helpers.assert_eq(session.status().reason, "physical_history_baseline_ready_refused")
		end)
	end)

	helpers.it("is stopped with its coordinator as soon as the clock or the baseline is refused", function()
		world.legacy(function(w)
			w.answers.clock_refused = true
			w.ports.clock_ready(world.TIMEBASE)
			helpers.assert_eq(w.capture_stops, 1)
		end)
		world.legacy(function(w)
			world.bound(w)
			w.answers.capture_ready = false
			w.ports.baseline_ready()
			helpers.assert_eq({ w.capture_stops, w.coordinator_stops }, { 1, 1 })
		end)
	end)

	helpers.it("is never stopped again once its scope was released to a successor", function()
		prepared(function(w)
			wrap(CAPTURE, "bind_history_scope", function(bind) return function(...)
				local bound, scope = bind(...)
				local release = scope.release
				scope.release = function(...)
					helpers.assert_eq(w.session.retired(), false, "its release is still in flight")
					return release(...)
				end
				return bound, scope
			end end)
		end, function(w, session)
			world.bound(w)
			session.stop()
			helpers.assert_eq(session.retired(), false)
			helpers.assert_eq(w.releases, 1)
			w.capture_settled = false
			helpers.assert_eq(session.retired(), true)
			helpers.assert_eq({ w.capture_stops, w.releases }, { 1, 1 })
		end)
	end)
end)

helpers.describe("a history session stopped during a call", function()
	helpers.it("refuses a second clock announced while the first one binds", function()
		world.legacy(function(w)
			local binds, nested = 0, nil
			w.hooks.capture_bind = function()
				binds = binds + 1
				if binds == 1 then nested = w.ports.clock_ready(world.TIMEBASE) end
			end
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), true)
			helpers.assert_eq({ binds, nested }, { 1, false })
		end)
	end)

	helpers.it("does not accept a clock whose last check stopped it", function()
		prepared(in_coordinator("status", function(w)
			if not w.stopped then
				w.stopped = true
				w.session.stop()
			end
		end), function(w)
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), false)
			helpers.assert_eq(w.capture_stops, 1)
		end)
	end)

	helpers.it("waits for the baseline in flight before it stops the capture", function()
		local during
		prepared(in_coordinator("capture_ready", function(w)
			w.session.stop()
			during = { w.capture_stops, w.session.retired() }
		end), function(w)
			world.bound(w)
			helpers.assert_eq(w.ports.baseline_ready(), false)
			helpers.assert_eq(during, { 0, false })
			helpers.assert_eq(w.capture_stops, 1)
		end)
	end)

	helpers.it("still waits for a query after many others have returned", function()
		world.legacy(function(w, session)
			world.bound(w)
			w.ports.baseline_ready()
			w.ports.context("1")
			w.ports.context("2")
			local during
			w.hooks.context = function()
				session.stop()
				during = w.capture_stops
			end
			w.ports.context("3")
			helpers.assert_eq({ during, w.capture_stops }, { 0, 1 })
		end)
	end)
end)

helpers.describe("the retirement of a history session", function()
	helpers.it("is never granted to a running session, even with a settled capture", function()
		world.legacy(function(w, session)
			world.bound(w)
			w.capture_settled = true
			helpers.assert_eq(session.retired(), false)
			helpers.assert_eq(w.releases, 0)
		end)
	end)

	helpers.it("is final", function()
		world.legacy(function(w, session)
			world.bound(w)
			session.stop()
			helpers.assert_eq(session.retired(), true)
			w.answers.coordinator_retired = false
			helpers.assert_eq(session.retired(), true)
		end)
	end)

	helpers.it("waits for a poll made during an earlier or a later attempt", function()
		world.legacy(function(w, session)
			world.bound(w)
			session.stop()
			w.answers.coordinator_retired = false
			helpers.assert_eq(session.retired(), false)
			w.answers.coordinator_retired = true
			local nested
			w.hooks.coordinator_retired = function()
				w.hooks.coordinator_retired = nil
				nested = session.retired()
			end
			helpers.assert_eq(session.retired(), false)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(session.retired(), true)
		end)
	end)

	helpers.it("waits when the retry of the capture's stop polls it, and releases nothing yet", function()
		local polls = {}
		prepared(function(w)
			package.loaded[CAPTURE].stop = function()
				if #polls == 0 and not w.retrying then return end
				w.capture_settled = true
				polls[#polls + 1] = w.session.retired()
			end
		end, function(w, session)
			world.bound(w)
			session.stop()
			w.retrying = true
			helpers.assert_eq(session.retired(), false)
			helpers.assert_eq({ polls, w.releases }, { { false }, 0 })
			helpers.assert_eq(session.retired(), true)
			helpers.assert_eq({ #polls, w.releases }, { 1, 1 })
		end)
	end)

	helpers.it("needs its clock detached and retired when no coordinator was built", function()
		for _, missing in ipairs({ "clock_detach", "clock_retired" }) do
			prepared(without_coordinator, function(w, session)
				helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), false)
				w.answers[missing] = false
				helpers.assert_eq(session.retired(), false, missing)
				helpers.assert_eq(w.releases, 0, missing)
				w.answers[missing] = nil
				helpers.assert_eq(session.retired(), true, missing)
			end)
		end
	end)
end)

helpers.describe("the end of a session that has a clock and no coordinator", function()
	helpers.it("is announced by the clock", function()
		prepared(without_coordinator, function(w)
			w.ports.clock_ready(world.TIMEBASE)
			w.answers.clock_retired = false
			local heard = 0
			helpers.assert_eq(w.adapter.stop(function() heard = heard + 1 end), true)
			helpers.assert_eq(heard, 0)
			w.answers.clock_retired = true
			w.clock_hint()
			world.fire(w, 0)
			helpers.assert_eq(heard, 1)
		end)
	end)

	helpers.it("is refused when the clock cannot announce it", function()
		local function silent()
			without_coordinator()
			wrap(CLOCK, "bind_history_scope", function(bind) return function(...)
				local scope = bind(...)
				scope.on_retired = nil
				return scope
			end end)
		end
		for index, script in ipairs({ silent, function(w)
			without_coordinator()
			w.answers.clock_hint_accepted = false
		end }) do
			prepared(script, function(w)
				w.ports.clock_ready(world.TIMEBASE)
				helpers.assert_eq(w.adapter.stop(function() end), false, tostring(index))
				helpers.assert_eq(w.refusals[#w.refusals], "physical_history_retirement_signal_refused", tostring(index))
			end)
		end
	end)
end)

--- tests/unit/metrics/engine/physical/history/test_managed_owner_nested_calls.lua

--- ==============================================================================
--- MODULE: Answers That Come During A Call Of A Managed History (macOS)
--- DESCRIPTION:
--- The source, the policy and the scheduler may answer while the call that asked
--- them still runs. These cases state that such an answer is neither lost nor
--- taken for a failure, and name what a caller reads when it asked badly.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

local CAPTURE = "metrics.engine.capture.physical_capture"
local SCHEDULER = "core.events.timer_scheduler"
local ROTATION = 600

local function sampled(w) w.answers.sample = true end

--- Sends the running lease a verdict the policy answers with `action`.
local function verdict(w, action)
	w.answers.verdict = action
	return w.ports.on_verdict({ lease_token = w.lease_token, reason = "lost" })
end

--- Asserts that a call raises an error whose text holds `expected`.
local function raises(expected, call, ...)
	local ok, message = pcall(call, ...)
	helpers.assert_eq(ok, false, expected)
	helpers.assert_true(tostring(message):find(expected, 1, true) ~= nil, tostring(message))
end

helpers.describe("a managed lease that ends while it starts", function()
	helpers.it("leaves no timer behind when everything it stopped is already gone", function()
		world.managed(function(w, manager)
			w.hooks.start = function()
				w.capture_settled = true
				verdict(w, { action = "deny" })
			end
			manager.start(world.options())
			helpers.assert_eq({ manager.status().state, #w.timers }, { "retired", 0 })
		end, function(w)
			w.source.stop_lease = function(_, _, observer)
				observer(true)
				return true
			end
		end)
	end)

	helpers.it("is no refusal when a verdict retired it or its owner stopped it", function()
		for _, ending in ipairs({ "verdict", "owner" }) do
			world.managed(function(w, manager)
				w.hooks.start = function()
					if ending == "owner" then manager.stop() else verdict(w, { action = "retire" }) end
				end
				helpers.assert_eq(manager.start(world.options()), true, ending)
				helpers.assert_eq(w.refusals, {}, ending)
			end)
		end
	end)
end)

helpers.describe("the baseline of a managed lease", function()
	helpers.it("arms no rotation before the clock is known, and refuses nothing", function()
		world.managed(function(w, manager)
			helpers.assert_eq(manager.start(world.options()), true)
			helpers.assert_eq(w.ports.baseline_ready(), false)
			helpers.assert_eq({ #w.timers, w.refusals }, { 0, {} })
		end, sampled)
	end)

	helpers.it("is refused when a verdict retires the lease while its rotation is armed", function()
		world.managed(function(w, manager)
			helpers.assert_eq(manager.start(world.options()), true)
			w.ports.clock_ready(world.TIMEBASE)
			w.arming = function() verdict(w, { action = "retire" }) end
			helpers.assert_eq(w.ports.baseline_ready(), false)
			helpers.assert_eq(w.refusals, {})
		end, function(w)
			sampled(w)
			local scheduler = package.loaded[SCHEDULER]
			local after = scheduler.after
			scheduler.after = function(delay, callback)
				if delay == ROTATION then w.arming() end
				return after(delay, callback)
			end
		end)
	end)
end)

helpers.describe("an answer of the policy that is no action", function()
	helpers.it("ends the history, and the verdict that caused it was still taken", function()
		world.managed(function(w, manager)
			manager.start(world.options())
			helpers.assert_eq(verdict(w, true), true)
			helpers.assert_eq(manager.status().state, "stopped")
		end)
	end)

	helpers.it("is named when a rotation gave it", function()
		world.managed(function(w, manager)
			manager.start(world.options())
			w.ports.clock_ready(world.TIMEBASE)
			helpers.assert_eq(w.ports.baseline_ready(), true)
			w.answers.rotate = "retire"
			world.fire(w, ROTATION)
			helpers.assert_eq(w.refusals, { "physical_history_policy_refused" })
		end, sampled)
	end)
end)

helpers.describe("a caller that prepares or stops the history badly", function()
	helpers.it("reads what was wrong", function()
		local function init(...)
			local arguments = table.pack(...)
			return function(w) w.adapter.init(table.unpack(arguments, 1, arguments.n)) end
		end
		local function ignore() end
		for expected, call in pairs({
			["Invalid optional physical media constructor"] = init(32, ignore, { managed = true }, "media"),
			["Invalid optional physical spawn port"] = init(32, ignore, { managed = true }, nil, "spawn"),
			["Invalid native history session budget"] = init(0, ignore),
			["Missing native history session refusal observer"] = init(32, nil),
			["Invalid physical history stop observer"] = function(w) w.adapter.stop("later") end,
			["Missing native history port: stop"] = function(w)
				package.loaded[CAPTURE].stop = nil
				w.adapter.init(32, ignore)
			end,
			["Missing managed physical source identity"] = function(w)
				w.source.identity = function() end
				w.adapter.init(32, ignore, { managed = true })
			end,
		}) do
			world.run(function(w) raises(expected, call, w) end)
		end
		world.managed(function(_, manager)
			raises("Invalid physical history stop observer", manager.stop, "later")
		end)
	end)
end)

helpers.describe("a history polled while it stops", function()
	helpers.it("asks no clock to detach while the capture's own stop polls it", function()
		world.run(function(w)
			package.loaded["metrics.engine.capture.physical_history_coordinator"].new = function() error("broke") end
			local clock = package.loaded["shortcuts.adapters.physical_observation_clock"]
			local bind, detaches, polling = clock.bind_history_scope, 0, false
			clock.bind_history_scope = function(...)
				local scope = bind(...)
				scope.detach = function() detaches = detaches + 1; return true end
				return scope
			end
			local session
			package.loaded[CAPTURE].stop = function() if polling then session.retired() end end
			session = w.adapter.init(32, w.refused)
			w.ports.clock_ready(world.TIMEBASE)
			polling = true
			helpers.assert_eq({ session.retired(), detaches }, { false, 0 })
		end)
	end)

	helpers.it("is not gone while the native capture is still being asked to stop", function()
		world.run(function(w)
			local polls = {}
			local capture = package.loaded[CAPTURE]
			local stop = capture.stop
			capture.stop = function(observer)
				local answer = stop(observer)
				polls[#polls + 1] = w.adapter.retired()
				return answer
			end
			w.adapter.init(32, w.refused)
			world.bound(w)
			helpers.assert_eq(w.adapter.stop(function() end), true)
			helpers.assert_eq(polls, { false, false })
			helpers.assert_eq(w.adapter.retired(), true)
		end)
	end)

	helpers.it("tells its observer once a stop the native timer first refused is proven", function()
		world.legacy(function(w)
			world.bound(w)
			w.answers.stop_pending = true
			local heard = 0
			w.adapter.stop(function() heard = heard + 1 end)
			w.native_observer(true)
			w.answers.cancel_pending = true
			world.fire(w, 0)
			helpers.assert_eq({ heard, #w.timers }, { 0, 1 })
			w.answers.cancel_pending, w.capture_settled = false, true
			w.timers[1].settled()
			world.fire(w, 0)
			helpers.assert_eq({ heard, w.adapter.retired() }, { 1, true })
		end)
	end)

	helpers.it("releases nothing for a second stop asked during the first", function()
		world.run(function(w)
			local coordinator = package.loaded["metrics.engine.capture.physical_history_coordinator"]
			local new, released = coordinator.new, nil
			coordinator.new = function(...)
				local owner = new(...)
				owner.stop = function()
					if released then return end
					released = 0
					w.adapter.stop()
					released = w.releases
				end
				return owner
			end
			w.adapter.init(32, w.refused)
			world.bound(w)
			helpers.assert_eq(w.adapter.stop(), true)
			helpers.assert_eq({ released, w.releases }, { 0, 1 })
		end)
	end)
end)

--- tests/unit/metrics/engine/physical/history/test_managed_owner_timers.lua

--- ==============================================================================
--- MODULE: Timers And The End Of A Managed History (macOS)
--- DESCRIPTION:
--- The managed owner replaces its lease on a timer. A timer that fires twice,
--- fires late, or cannot be proven settled must neither start a second capture,
--- which would count each key twice, nor let the owner claim it is gone.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

local SCHEDULER = "core.events.timer_scheduler"
local POLICY = "metrics.engine.capture.physical_lease_policy"
local COORDINATOR = "metrics.engine.capture.physical_history_coordinator"
local SCHEDULER_REFUSED = "physical_history_scheduler_refused"
local ROTATION, RETRY = 600, 4

local function sampled(w) w.answers.sample = true end

--- Replaces one function of the scheduler; `build` receives the scripted one.
local function with_scheduler(method, build)
	return function(w)
		sampled(w)
		local scheduler = package.loaded[SCHEDULER]
		scheduler[method] = build(scheduler[method], w)
	end
end

--- Starts a lease and admits it.
--- @return any What the baseline was answered
local function admit(w, manager)
	helpers.assert_eq(manager.start(world.options()), true)
	helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), true)
	return w.ports.baseline_ready()
end

--- Sends the running lease a verdict the policy answers with `action`.
local function verdict(w, action)
	w.answers.verdict = action
	return w.ports.on_verdict({ lease_token = w.lease_token, reason = "lost" })
end

--- Counts the timers armed with a delay.
local function armed(w, delay)
	local count = 0
	for _, timer in ipairs(w.timers) do if timer.delay == delay then count = count + 1 end end
	return count
end

helpers.describe("a rotation timer the scheduler does not hold", function()
	helpers.it("refuses the baseline, and the owner never claims to be gone", function()
		for index, after in ipairs({ function() return nil end, function() error("scheduler broke") end }) do
			world.managed(function(w, manager)
				helpers.assert_eq(admit(w, manager), false, tostring(index))
				helpers.assert_eq(w.refusals, { SCHEDULER_REFUSED }, tostring(index))
				w.capture_settled = true
				helpers.assert_eq(manager.retired(), false, tostring(index))
			end, with_scheduler("after", function() return after end))
		end
	end)

	helpers.it("refuses a baseline whose timer already fired while it was armed", function()
		world.managed(function(w, manager)
			helpers.assert_eq(admit(w, manager), false)
			helpers.assert_eq(w.refusals, { SCHEDULER_REFUSED })
		end, with_scheduler("after", function(after) return function(delay, callback)
			if delay == ROTATION then callback() end
			return after(delay, callback)
		end end))
	end)

	helpers.it("refuses the baseline of an owner stopped while it was armed, and still retires", function()
		world.managed(function(w, manager)
			w.arming = function() manager.stop() end
			helpers.assert_eq(admit(w, manager), false)
			helpers.assert_eq(w.refusals, {})
			w.capture_settled = true
			world.fire(w, 0)
			helpers.assert_eq(manager.retired(), true)
		end, with_scheduler("after", function(after, w) return function(delay, callback)
			if delay == ROTATION then w.arming() end
			return after(delay, callback)
		end end))
	end)

	helpers.it("is a debt for good when its settlement cannot be observed", function()
		for index, observe in ipairs({ function() return false end, function() error("scheduler broke") end }) do
			world.managed(function(w, manager)
				helpers.assert_eq(admit(w, manager), true)
				w.answers.cancel_pending = true
				manager.stop()
				helpers.assert_eq(w.refusals, { SCHEDULER_REFUSED }, tostring(index))
				w.answers.cancel_pending, w.capture_settled = false, true
				helpers.assert_eq(manager.retired(), false, tostring(index))
			end, with_scheduler("onSettled", function() return observe end))
		end
	end)
end)

helpers.describe("a rotation timer that fires", function()
	helpers.it("late, after a stop, changes nothing", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.answers.cancel_pending = true
			manager.stop()
			world.fire(w, ROTATION)
			helpers.assert_eq(w.refusals, {})
			helpers.assert_eq(manager.status().reason, nil)
		end, sampled)
	end)

	helpers.it("after its lease was retired does not rotate it again", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.answers.rotate = { action = "deny" }
			w.answers.stop_lease = false
			helpers.assert_eq(verdict(w, { action = "retire" }), true)
			world.fire(w, ROTATION)
			helpers.assert_eq(w.refusals, {})
			helpers.assert_eq(manager.lease().status().state, "stopping")
		end, sampled)
	end)

	helpers.it("but cannot be settled stops the owner and says so", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.answers.cancel_pending = true
			world.fire(w, ROTATION)
			helpers.assert_eq(w.refusals, { SCHEDULER_REFUSED })
			helpers.assert_eq(manager.status().state, "stopped")
		end, sampled)
	end)

	helpers.it("names the answer that ended the history", function()
		for action, reason in pairs({ deny = "physical_history_manager_stopped",
			dance = "physical_history_policy_refused" }) do
			world.managed(function(w, manager)
				admit(w, manager)
				w.answers.rotate = { action = action }
				world.fire(w, ROTATION)
				helpers.assert_eq(w.refusals, { reason }, action)
			end, sampled)
		end
	end)
end)

helpers.describe("the successor of a managed lease", function()
	helpers.it("waits until the rotation timer of the old one is settled", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.answers.cancel_pending, w.capture_settled = true, true
			w.state, w.answers.continue = "retiring", { action = "start" }
			verdict(w, { action = "retire" })
			manager.retired()
			helpers.assert_eq(#w.starts, 1)
			w.answers.cancel_pending = false
			manager.retired()
			helpers.assert_eq(#w.starts, 2)
			helpers.assert_eq(w.refusals, {})
		end, sampled)
	end)

	helpers.it("arms nothing more once its predecessor is gone and it only waits", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.capture_settled, w.state = true, "retiring"
			w.answers.continue = { action = "retry", delay = RETRY }
			w.hooks.continue = function() w.state = "waiting" end
			world.fire(w, ROTATION)
			helpers.assert_eq({ armed(w, RETRY), armed(w, 0) }, { 1, 0 })
			world.fire(w, RETRY)
			helpers.assert_eq(#w.starts, 2)
		end, sampled)
	end)

	helpers.it("is looked for once more by itself while the old lease still settles", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.state = "retiring"
			world.fire(w, ROTATION)
			helpers.assert_eq({ armed(w, 0), #w.starts }, { 1, 1 })
			w.capture_settled, w.answers.continue = true, { action = "start" }
			world.fire(w, 0)
			helpers.assert_eq(#w.starts, 2)
		end, function(w) w.answers.sample, w.answers.stop_pending = true, true end)
	end)

	helpers.it("is not looked for while the lease is still running", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.hint()
			helpers.assert_eq({ armed(w, 0), #w.starts }, { 0, 1 })
		end, sampled)
	end)
end)

helpers.describe("the end of a managed history", function()
	helpers.it("asks the source again to stop a lease it did not stop at first", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.answers.stop_lease, w.capture_settled = false, true
			manager.stop()
			helpers.assert_eq(manager.retired(), false)
			w.answers.stop_lease = true
			helpers.assert_eq(manager.retired(), true)
		end, sampled)
	end)

	helpers.it("does not ask again for a lease the source has stopped", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.answers.coordinator_retired = false
			manager.stop()
			local asked = w.lease_stops
			w.capture_settled = true
			manager.retired()
			manager.retired()
			helpers.assert_eq(w.lease_stops, asked)
		end, sampled)
	end)
end)

helpers.describe("what a stopped managed history still waits for", function()
	helpers.it("waits for the policy, then for the source", function()
		world.managed(function(w, manager)
			w.answers.policy_retired, w.answers.source_retired = false, false
			manager.stop()
			helpers.assert_eq({ manager.retired(), w.shutdowns }, { false, 0 })
			w.answers.policy_retired = true
			helpers.assert_eq(manager.retired(), false)
			helpers.assert_eq(w.shutdowns > 0, true)
			helpers.assert_eq(manager.status().state, "stopped")
			w.answers.source_retired = true
			helpers.assert_eq(manager.retired(), true)
		end)
	end)

	helpers.it("waits for a policy that is not detached yet", function()
		world.managed(function(w, manager)
			manager.stop()
			helpers.assert_eq({ manager.retired(), w.shutdowns }, { false, 0 })
		end, function()
			local new = package.loaded[POLICY].new
			package.loaded[POLICY].new = function(...)
				local policy = new(...)
				local scope = policy.subscription()
				scope.detach = function() return false end
				policy.subscription = function() return scope end
				return policy
			end
		end)
	end)

	helpers.it("waits for the source's announcement without arming a timer of its own", function()
		world.managed(function(w, manager)
			w.answers.source_retired = false
			local heard = 0
			manager.stop(function() heard = heard + 1 end)
			helpers.assert_eq({ #w.timers, heard }, { 0, 0 })
			w.answers.source_retired = true
			w.shutdown_observer(true)
			world.fire(w, 0)
			helpers.assert_eq(heard, 1)
		end)
	end)

	helpers.it("is never claimed for a lease whose stop raised", function()
		world.managed(function(w, manager)
			manager.start(world.options())
			w.ports.clock_ready(world.TIMEBASE)
			w.answers.stop_raises = true
			w.ports.on_verdict(nil)
			w.answers.stop_raises, w.capture_settled = false, true
			helpers.assert_eq(manager.retired(), false)
			helpers.assert_eq(manager.retired(), false)
			helpers.assert_eq(w.refusals, { "physical_history_verdict_refused" })
		end, function(w)
			local new = package.loaded[COORDINATOR].new
			package.loaded[COORDINATOR].new = function(...)
				local coordinator = new(...)
				coordinator.stop = function() if w.answers.stop_raises then error("coordinator broke") end end
				return coordinator
			end
		end)
	end)
end)

helpers.describe("the stop observer of a managed history", function()
	helpers.it("is still told after a later stop that names none", function()
		world.managed(function(w, manager)
			w.answers.source_retired = false
			local heard = {}
			manager.stop(function(value) heard[#heard + 1] = value end)
			helpers.assert_eq(manager.stop(), true)
			w.answers.source_retired = true
			manager.retired()
			helpers.assert_eq(heard, { true })
		end)
	end)

	helpers.it("sees neither the owner nor its lease gone until it returns", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.capture_settled = true
			local seen
			manager.stop(function() seen = { manager.retired(), manager.lease().retired() } end)
			helpers.assert_eq(seen, { false, false })
			helpers.assert_eq({ manager.retired(), manager.lease().retired() }, { true, true })
		end, sampled)
	end)

	helpers.it("must be a function", function()
		world.managed(function(w, manager)
			helpers.assert_eq(pcall(manager.stop, "later"), false)
			helpers.assert_eq(w.policy_stops, 0)
		end)
	end)
end)

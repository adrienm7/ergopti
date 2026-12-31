--- tests/unit/metrics/engine/physical/history/test_managed_owner_late_calls.lua

--- ==============================================================================
--- MODULE: What Reaches A Managed History Too Late (macOS)
--- DESCRIPTION:
--- Timers, verdicts and polls still arrive once a lease is stopped or gone.
--- Acting on one of them would start a capture nobody owns or stop one twice,
--- so these cases state what each late call may still change.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

local SCHEDULER = "core.events.timer_scheduler"
local POLICY = "metrics.engine.capture.physical_lease_policy"
local COORDINATOR = "metrics.engine.capture.physical_history_coordinator"
local SCHEDULER_REFUSED = "physical_history_scheduler_refused"
local VERDICT_REFUSED = "physical_history_verdict_refused"
local ROTATION, RETRY = 600, 4

local function sampled(w) w.answers.sample = true end

--- Starts a lease and admits it.
local function admit(w, manager)
	helpers.assert_eq(manager.start(world.options()), true)
	helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), true)
	helpers.assert_eq(w.ports.baseline_ready(), true)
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

--- Rotates an admitted lease away and starts its successor.
local function succeed(w, manager)
	w.capture_settled, w.state, w.answers.continue = true, "retiring", { action = "start" }
	world.fire(w, ROTATION)
	helpers.assert_eq(#w.starts, 2)
	w.state, w.capture_settled = "starting", false
	return manager.lease()
end

--- Rotates an admitted lease away and leaves its successor waiting for a retry.
local function wait_for_retry(w)
	w.capture_settled, w.state = true, "retiring"
	w.answers.continue = { action = "retry", delay = RETRY }
	w.hooks.continue = function() w.state = "waiting" end
	world.fire(w, ROTATION)
	helpers.assert_eq(armed(w, RETRY), 1)
end

--- Records every timer the scheduler is asked to cancel, in `w.canceled`.
local function recording_cancels(w)
	sampled(w)
	w.canceled = {}
	local scheduler = package.loaded[SCHEDULER]
	local cancel = scheduler.cancel
	scheduler.cancel = function(timer)
		w.canceled[#w.canceled + 1] = timer.delay
		return cancel(timer)
	end
end

--- Counts, in `w.captured`, how often the policy is asked about an identity.
local function counting_captures(w)
	sampled(w)
	w.captured = 0
	local new = package.loaded[POLICY].new
	package.loaded[POLICY].new = function(...)
		local policy = new(...)
		local captured = policy.captured
		policy.captured = function(...)
			w.captured = w.captured + 1
			return captured(...)
		end
		return policy
	end
end

helpers.describe("the timers of a managed history", function()
	helpers.it("are not canceled again once settled", function()
		world.managed(function(w, manager)
			admit(w, manager)
			world.fire(w, ROTATION)
			helpers.assert_eq(w.canceled, { ROTATION })
			manager.retired()
			manager.stop()
			local rotations = 0
			for _, delay in ipairs(w.canceled) do if delay == ROTATION then rotations = rotations + 1 end end
			helpers.assert_eq(rotations, 1)
		end, recording_cancels)
	end)

	helpers.it("arm nothing for an owner a refusal has stopped", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.ports.on_verdict(nil)
			w.answers.rotate = { action = "retry", delay = RETRY }
			world.fire(w, ROTATION)
			helpers.assert_eq(armed(w, RETRY), 0)
			helpers.assert_eq(w.refusals, { VERDICT_REFUSED })
		end, sampled)
	end)

	helpers.it("are canceled at once when a verdict denies the history", function()
		world.managed(function(w, manager)
			admit(w, manager)
			wait_for_retry(w)
			w.canceled = {}
			helpers.assert_eq(verdict(w, { action = "deny" }), true)
			helpers.assert_eq(w.canceled, { RETRY })
		end, recording_cancels)
	end)

	helpers.it("ask for a retry only when a retry was due", function()
		world.managed(function(w, manager)
			w.answers.stop_lease, w.answers.retry_ready = false, { action = "deny" }
			admit(w, manager)
			world.fire(w, ROTATION)
			w.lease_observer(true)
			helpers.assert_eq(armed(w, 0), 1)
			world.fire(w, 0)
			helpers.assert_eq({ manager.status().state, w.refusals }, { "starting", {} })
		end, sampled)
	end)

	helpers.it("carry the end of a waiting history whose source announces it during the stop", function()
		world.managed(function(w, manager)
			admit(w, manager)
			wait_for_retry(w)
			w.answers.source_retired = false
			local heard = 0
			manager.stop(function() heard = heard + 1 end)
			w.answers.source_retired = true
			world.fire(w, 0)
			helpers.assert_eq(heard, 1)
		end, function(w)
			sampled(w)
			w.source.shutdown = function(_, _, observer) observer(true); return true end
		end)
	end)
end)

helpers.describe("the end a managed history announces", function()
	helpers.it("tells the stop observer once a stop the native timer first refused is proven", function()
		world.managed(function(w, manager)
			w.answers.stop_lease = false
			admit(w, manager)
			local heard = 0
			manager.stop(function() heard = heard + 1 end)
			w.lease_observer(true)
			helpers.assert_eq(armed(w, 0), 1)
			local continuation = w.timers[#w.timers]
			w.answers.cancel_pending = true
			world.fire(w, 0)
			helpers.assert_eq({ heard, w.refusals }, { 0, { SCHEDULER_REFUSED } })
			w.answers.cancel_pending, w.capture_settled = false, true
			continuation.settled()
			world.fire(w, 0)
			helpers.assert_eq(heard, 1)
		end, sampled)
	end)
end)

helpers.describe("a managed lease that is gone", function()
	helpers.it("is not stopped a second time with its owner", function()
		world.managed(function(w, manager)
			admit(w, manager)
			wait_for_retry(w)
			local stops = w.coordinator_stops
			manager.stop()
			helpers.assert_eq(w.coordinator_stops, stops)
		end, sampled)
	end)

	helpers.it("stays gone when a later refusal cannot stop it again", function()
		world.managed(function(w, manager)
			admit(w, manager)
			wait_for_retry(w)
			w.stop_raises = true
			w.ports.on_verdict(nil)
			helpers.assert_eq(manager.retired(), true)
		end, function(w)
			sampled(w)
			local new = package.loaded[COORDINATOR].new
			package.loaded[COORDINATOR].new = function(...)
				local coordinator = new(...)
				coordinator.stop = function() if w.stop_raises then error("coordinator broke") end end
				return coordinator
			end
		end)
	end)

	helpers.it("answers for itself without moving its successor's end", function()
		world.managed(function(w, manager)
			admit(w, manager)
			local first = manager.lease()
			succeed(w, manager)
			w.answers.source_retired = false
			manager.stop()
			local shutdowns = w.shutdowns
			helpers.assert_eq(first.retired(), true)
			helpers.assert_eq(w.shutdowns, shutdowns)
		end, sampled)
	end)

	helpers.it("wakes nothing when its announcement comes after its successor", function()
		world.managed(function(w, manager)
			admit(w, manager)
			local announce = w.hint
			wait_for_retry(w)
			w.capture_settled = false
			world.fire(w, RETRY)
			helpers.assert_eq({ #w.starts, armed(w, 0) }, { 2, 0 })
			announce()
			w.ports.on_verdict(nil)
			helpers.assert_eq(armed(w, 0), 0)
		end, sampled)
	end)
end)

helpers.describe("a managed lease that is stopping", function()
	helpers.it("denies a late key without asking its policy", function()
		for _, stop in ipairs({ "owner", "rotation" }) do
			world.managed(function(w, manager)
				w.answers.stop_lease = false
				admit(w, manager)
				if stop == "owner" then manager.stop() else world.fire(w, ROTATION) end
				w.captured = 0
				helpers.assert_eq(w.ports.context("1"), { allowed = false }, stop)
				helpers.assert_eq(w.captured, 0, stop)
			end, counting_captures)
		end
	end)

	helpers.it("denies the key during which it was stopped", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.hooks.context = function() manager.stop() end
			helpers.assert_eq(w.ports.context("1"), { allowed = false })
		end, sampled)
	end)

	helpers.it("still names the stop to a caller that starts it again", function()
		world.managed(function(w, manager)
			admit(w, manager)
			w.answers.source_retired = false
			manager.stop()
			local accepted, reason = manager.start(world.options())
			helpers.assert_eq({ accepted, reason }, { false, "physical_history_manager_stopped" })
		end, sampled)
	end)

	helpers.it("leaves the source alone once the whole history is gone", function()
		world.managed(function(w, manager)
			manager.stop()
			helpers.assert_eq(manager.retired(), true)
			local shutdowns = w.shutdowns
			helpers.assert_eq(manager.retired(), true)
			helpers.assert_eq(w.shutdowns, shutdowns)
		end)
	end)
end)

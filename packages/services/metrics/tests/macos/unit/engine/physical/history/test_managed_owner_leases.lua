--- tests/unit/metrics/engine/physical/history/test_managed_owner_leases.lua

--- What one managed lease may answer, how a verdict moves it, and when its
--- retirement lets a successor start.
local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

--- Starts the first lease; with `admit`, also its clock and complete baseline.
local function start(w, manager, admit)
	helpers.assert_eq(manager.start(world.options()), true)
	if admit then
		helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), true)
		helpers.assert_eq(w.ports.baseline_ready(), true)
	end
end

--- Lets the sources bind, as the coordinator does, so the context is sampled.
local function bind_context(w)
	w.dependencies.binders.context("owner", 32, function() end, function() end)
end

--- Starts and admits the first lease, then lets the policy rotate it while its
--- native stop is still pending.
local function rotate_pending(w, manager)
	start(w, manager, true)
	w.answers.stop_lease, w.state = false, "retiring"
	world.fire(w, 600)
end

--- Marks every exact native child and scope of the running lease settled.
local function settle(w)
	w.capture_settled = true
	w.lease_observer(true)
end

--- A verdict naming the running lease.
local function verdict(w, reason)
	return w.ports.on_verdict({ lease_token = w.lease_token, reason = reason })
end

helpers.describe("managed history baseline", function()
	helpers.it("arms one rotation once the context sample is acknowledged", function()
		world.managed(function(w, manager)
			w.answers.sample = true
			start(w, manager, false)
			w.ports.clock_ready(world.TIMEBASE)
			bind_context(w)
			helpers.assert_eq(w.ports.baseline_ready(), true)
			helpers.assert_eq(w.samples, { "context_token" })
			helpers.assert_eq(#w.timers, 1)
			helpers.assert_eq(w.timers[1].delay, 600)
		end)
	end)

	helpers.it("refuses the baseline when the context sample is not acknowledged", function()
		world.managed(function(w, manager)
			start(w, manager, false)
			w.ports.clock_ready(world.TIMEBASE)
			helpers.assert_eq(w.ports.baseline_ready(), false)
			helpers.assert_eq(w.refusals, { "physical_history_baseline_ready_refused" })
			helpers.assert_eq(#w.timers > 0 and w.timers[1].delay == 600, false)
		end)
	end)

	helpers.it("refuses a lease whose sources will not promise a retirement hint", function()
		world.managed(function(w, manager)
			w.answers.hint_accepted = false
			start(w, manager, false)
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), false)
			helpers.assert_eq(w.refusals, { "physical_history_retirement_signal_refused" })
		end)
	end)
end)

helpers.describe("managed history context routes", function()
	helpers.it("deny without reaching the sources when no lease can be identified", function()
		world.managed(function(w, manager)
			local asked = 0
			w.hooks.context = function() asked = asked + 1 end
			helpers.assert_eq(w.ports.context("1"), { allowed = false })
			helpers.assert_eq(w.ports.context_interval("1", "2"), { allowed = false })
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), false)
			start(w, manager, false)
			w.ports.clock_ready(world.TIMEBASE)
			for _, case in ipairs({ { "captured", false }, { "source_current", false } }) do
				w.answers[case[1]] = case[2]
				helpers.assert_eq(w.ports.context("1"), { allowed = false }, case[1])
				w.answers[case[1]] = nil
			end
			helpers.assert_eq(asked, 0)
			helpers.assert_eq(w.ports.context("1"), { allowed = true, at = "1" })
			w.lease_token = {}
			helpers.assert_eq(w.ports.context("1"), { allowed = false }, "another lease's token")
			helpers.assert_eq(asked, 1)
			helpers.assert_eq(w.refusals, {})
		end)
	end)
end)

helpers.describe("managed history capture verdicts", function()
	helpers.it("refuses a verdict that names no lease or another one", function()
		for index, record in ipairs({ false, { lease_token = {} }, {} }) do
			world.managed(function(w, manager)
				start(w, manager, false)
				helpers.assert_eq(w.ports.on_verdict(record or nil), false, tostring(index))
				helpers.assert_eq(w.refusals, { "physical_history_verdict_refused" }, tostring(index))
				helpers.assert_eq(#w.verdicts, 0)
			end)
		end
	end)

	helpers.it("refuses a verdict for a lease the policy never captured", function()
		world.managed(function(w, manager)
			w.answers.captured = false
			local accepted
			w.hooks.start = function() accepted = verdict(w, "lost") end
			manager.start(world.options())
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(w.refusals[1], "physical_history_verdict_refused")
			helpers.assert_eq(#w.verdicts, 0)
		end)
	end)

	helpers.it("refuses an action the policy does not define", function()
		for index, action in ipairs({ { action = "dance" }, false }) do
			world.managed(function(w, manager)
				start(w, manager, false)
				w.answers.verdict = action or "retire"
				verdict(w, "lost")
				helpers.assert_eq(w.refusals, { "lost" }, tostring(index))
				helpers.assert_eq(manager.status().state, "stopped")
			end)
		end
	end)

	helpers.it("stops the owner on a denial, keeping the verdict's reason", function()
		world.managed(function(w, manager)
			start(w, manager, false)
			w.answers.verdict = { action = "deny" }
			helpers.assert_eq(verdict(w, "incomplete_coverage"), true)
			helpers.assert_eq(manager.status(), { state = "stopped", reason = "incomplete_coverage", retries_used = 2 })
			helpers.assert_eq(w.lease_stops, 1)
		end)
	end)

	helpers.it("waits the policy's delay before starting a successor", function()
		world.managed(function(w, manager)
			start(w, manager, false)
			w.answers.verdict = { action = "retry", delay = 4 }
			helpers.assert_eq(verdict(w, "lost"), true)
			helpers.assert_eq(#w.starts, 1)
			world.fire(w, 4)
			helpers.assert_eq(#w.starts, 2)
			helpers.assert_eq(w.refusals, {})
		end)
	end)
end)

helpers.describe("managed history lease retirement", function()
	helpers.it("does not count a lease retired before its native stop is reported", function()
		world.managed(function(w, manager)
			rotate_pending(w, manager)
			local first = manager.lease()
			w.capture_settled = true
			helpers.assert_eq(first.retired(), false)
			helpers.assert_eq(first.status().state, "stopping")
			w.lease_observer(false)
			helpers.assert_eq(first.retired(), false)
			w.lease_observer(true)
			helpers.assert_eq(first.retired(), true)
			helpers.assert_eq(first.status().state, "retired")
		end, function(w) w.answers.sample = true end)
	end)

	helpers.it("lets only the running lease stop the owner", function()
		world.managed(function(w, manager)
			start(w, manager, true)
			local first = manager.lease()
			w.state, w.answers.continue = "retiring", { action = "start" }
			w.capture_settled = true
			world.fire(w, 600)
			world.fire(w, 0)
			helpers.assert_eq(#w.starts, 2)
			helpers.assert_eq(first.stop(), true)
			helpers.assert_eq(w.policy_stops, 0, "a retired lease stops nothing")
			helpers.assert_eq(first.retired(), true)
			helpers.assert_eq(manager.lease().stop(), true)
			helpers.assert_eq(w.policy_stops, 1)
		end, function(w) w.answers.sample = true end)
	end)

	helpers.it("stays quiet while the policy is still retiring and refuses any other answer", function()
		for _, case in ipairs({ { "policy_retirement_pending", {} },
			{ "policy_identity_refused", { "physical_history_policy_refused" } } }) do
			world.managed(function(w, manager)
				start(w, manager, true)
				w.state, w.answers.continue_refusal, w.capture_settled = "retiring", case[1], true
				world.fire(w, 600)
				manager.retired()
				helpers.assert_eq(w.refusals, case[2], case[1])
			end, function(w) w.answers.sample = true end)
		end
	end)

end)

helpers.describe("managed history lease continuation", function()
	helpers.it("reports a policy that raises while it continues", function()
		world.managed(function(w, manager)
			start(w, manager, true)
			w.state = "retiring"
			w.hooks.continue = function() error("policy broke") end
			world.fire(w, 600)
			helpers.assert_eq(w.refusals, { "physical_history_policy_refused" })
			helpers.assert_eq(manager.status().reason, "physical_history_policy_refused")
		end, function(w) w.answers.sample = true end)
	end)

	helpers.it("arms one continuation however often a retiring lease is polled", function()
		world.managed(function(w, manager)
			rotate_pending(w, manager)
			settle(w)
			settle(w)
			local armed = #w.timers
			manager.retired()
			manager.retired()
			helpers.assert_eq(#w.timers, armed)
			helpers.assert_eq(armed, 2, "one rotation and one continuation")
		end, function(w) w.answers.sample = true end)
	end)

	helpers.it("observes a timer it cannot cancel once, and retires when it settles", function()
		world.managed(function(w, manager)
			start(w, manager, true)
			w.answers.cancel_pending = true
			manager.stop()
			local rotation = w.timers[1]
			manager.retired()
			helpers.assert_eq(manager.retired(), false)
			helpers.assert_eq(rotation.settled_observers, 1)
			w.answers.cancel_pending = false
			w.capture_settled = true
			rotation.settled()
			world.fire(w, 0)
			helpers.assert_eq(manager.retired(), true)
		end, function(w) w.answers.sample = true end)
	end)
end)

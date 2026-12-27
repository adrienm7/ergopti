--- tests/unit/metrics/engine/physical/history/test_managed_owner_admission.lua

--- ==============================================================================
--- MODULE: What Lets A Managed Lease Record (macOS)
--- DESCRIPTION:
--- A lease records keys only after its clock, its context and its baseline are
--- all current. An admission given too early, or kept after a stop, would count
--- keys nobody is allowed to count.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

local CAPTURE = "metrics.engine.capture.physical_capture"
local CLOCK = "shortcuts.adapters.physical_observation_clock"
local POLICY = "metrics.engine.capture.physical_lease_policy"
local POLICY_REFUSED = "physical_history_policy_refused"
local VERDICT_REFUSED = "physical_history_verdict_refused"

--- Answers the `current` of the capture and of the clock through `w.probe`.
local function probe_current(w)
	w.answers.sample = true
	local capture, clock = package.loaded[CAPTURE], package.loaded[CLOCK]
	local bind_capture, bind_clock = capture.bind_history_scope, clock.bind_history_scope
	capture.bind_history_scope = function(...)
		local bound, scope = bind_capture(...)
		scope.current = function() return w.probe("capture") end
		return bound, scope
	end
	clock.bind_history_scope = function(...)
		local scope = bind_clock(...)
		scope.current = function() return w.probe("clock") end
		return scope
	end
end

--- Replaces methods of the policy the manager builds.
local function with_policy(methods)
	return function(w)
		w.answers.sample = true
		local new = package.loaded[POLICY].new
		package.loaded[POLICY].new = function(...)
			local policy = new(...)
			for name, method in pairs(methods) do policy[name] = method end
			return policy
		end
	end
end

--- Starts a lease and gives it its clock and, as the coordinator does, its
--- context, without which a sample would leave no trace to count.
local function clocked(w, manager)
	helpers.assert_eq(manager.start(world.options()), true)
	helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), true)
	w.dependencies.binders.context("owner", 32, function() end, function() end)
end

local function sampled(w) w.answers.sample = true end

helpers.describe("the baseline of a managed lease", function()
	helpers.it("is refused, unsampled, when its capture or its clock is no longer current", function()
		for _, stale in ipairs({ "capture", "clock" }) do
			world.managed(function(w, manager)
				w.probe = function(name) return name ~= stale end
				clocked(w, manager)
				helpers.assert_eq(w.ports.baseline_ready(), false, stale)
				helpers.assert_eq(#w.samples, 0, stale)
				helpers.assert_eq(w.refusals, { "physical_history_baseline_ready_refused" }, stale)
			end, probe_current)
		end
	end)

	helpers.it("is refused, unsampled, when the owner stops while it is being checked", function()
		for _, moment in ipairs({ "capture", "clock" }) do
			world.managed(function(w, manager)
				w.probe = function(name)
					if name == moment then manager.stop() end
					return true
				end
				clocked(w, manager)
				helpers.assert_eq(w.ports.baseline_ready(), false, moment)
				helpers.assert_eq(#w.samples, 0, moment)
			end, probe_current)
		end
	end)

	helpers.it("is refused when its capture is lost during the sample", function()
		world.managed(function(w, manager)
			w.probe = function() return #w.samples == 0 end
			clocked(w, manager)
			helpers.assert_eq(w.ports.baseline_ready(), false)
			helpers.assert_eq(#w.samples, 1)
			helpers.assert_eq(#w.refusals, 1)
		end, probe_current)
	end)

	helpers.it("is not granted before the clock", function()
		world.managed(function(w, manager)
			manager.start(world.options())
			helpers.assert_eq(w.ports.baseline_ready(), false)
			helpers.assert_eq(#w.timers, 0)
			helpers.assert_eq(w.refusals, {})
		end, sampled)
	end)

	helpers.it("is refused when the policy admits it without a rotation", function()
		for index, action in ipairs({ { action = "start", delay = 600 }, "arm_rotation" }) do
			world.managed(function(w, manager)
				w.answers.admitted = action
				clocked(w, manager)
				helpers.assert_eq(w.ports.baseline_ready(), false, tostring(index))
				helpers.assert_eq(w.refusals, { POLICY_REFUSED }, tostring(index))
			end, sampled)
		end
	end)

	helpers.it("is refused when the policy raises", function()
		world.managed(function(w, manager)
			clocked(w, manager)
			helpers.assert_true(not w.ports.baseline_ready())
			helpers.assert_eq(w.refusals, { POLICY_REFUSED })
			helpers.assert_eq(manager.status().state, "stopped")
		end, with_policy({ admitted = function() error("policy broke") end }))
	end)
end)

helpers.describe("the clock of a managed lease", function()
	helpers.it("is accepted once and asks its sources for one announcement", function()
		world.managed(function(w, manager)
			clocked(w, manager)
			helpers.assert_eq(manager.lease().status().state, "bound")
			w.answers.hint_accepted = false
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), false)
			helpers.assert_eq(w.refusals, {})
		end)
	end)
end)

helpers.describe("the start of a managed lease", function()
	helpers.it("is refused when the policy does not capture its identity", function()
		world.managed(function(w, manager)
			w.answers.captured = false
			helpers.assert_eq({ manager.start(world.options()) }, { false, "physical_history_managed_start_refused" })
			helpers.assert_eq(w.refusals, { "physical_history_managed_start_refused" })
			helpers.assert_eq(w.lease_stops > 0, true)
		end)
	end)

	helpers.it("does not happen when the policy grants no lease", function()
		world.managed(function(w, manager)
			helpers.assert_eq({ manager.start(world.options()) }, { false, "physical_history_manager_not_prepared" })
			helpers.assert_eq(#w.starts, 0)
			helpers.assert_eq(manager.lease(), nil)
		end, with_policy({ begin = function() return nil end }))
	end)

	helpers.it("is told why it is refused while the first lease runs, and after a stop still closing", function()
		world.managed(function(w, manager)
			manager.start(world.options())
			helpers.assert_eq({ manager.start(world.options()) }, { false, "physical_history_manager_not_prepared" })
			w.answers.source_retired, w.state = false, "prepared"
			manager.stop()
			helpers.assert_eq({ manager.start(world.options()) }, { false, "physical_history_manager_stopped" })
			helpers.assert_eq(#w.starts, 1)
		end)
	end)

	helpers.it("names a refusal even when the owner stopped during it", function()
		world.managed(function(w, manager)
			w.answers.start = false
			w.hooks.start = function() manager.stop() end
			helpers.assert_eq({ manager.start(world.options()) }, { false, "physical_history_managed_start_refused" })
			helpers.assert_eq(w.refusals, {})
		end)
	end)

	helpers.it("refuses arguments that carry behavior", function()
		world.managed(function(w, manager)
			local options = world.options()
			setmetatable(options.arguments, {})
			helpers.assert_eq(manager.start(options), false)
			helpers.assert_eq(#w.starts, 0)
		end)
	end)
end)

helpers.describe("a verdict on a managed lease", function()
	helpers.it("is accepted while the start is still in flight, and starts nothing twice", function()
		world.managed(function(w, manager)
			local accepted
			w.answers.verdict = { action = "start" }
			w.hooks.start = function()
				if accepted == nil then
					accepted = false
					accepted = w.ports.on_verdict({ lease_token = w.lease_token, reason = "lost" })
				end
			end
			manager.start(world.options())
			helpers.assert_eq(accepted, true)
			helpers.assert_eq({ #w.verdicts, #w.starts }, { 1, 1 })
			helpers.assert_eq(w.refusals, {})
		end)
	end)

	helpers.it("is refused once the source moved to another lease", function()
		world.managed(function(w, manager)
			manager.start(world.options())
			w.lease_token = {}
			w.answers.verdict = { action = "retry", delay = 4 }
			helpers.assert_eq(w.ports.on_verdict({ lease_token = w.lease_token, reason = "lost" }), false)
			helpers.assert_eq(w.refusals, { VERDICT_REFUSED })
			helpers.assert_eq(#w.verdicts, 0)
		end)
	end)

	helpers.it("is acknowledged without a new decision after the owner stopped", function()
		world.managed(function(w, manager)
			manager.start(world.options())
			manager.stop()
			helpers.assert_eq(w.ports.on_verdict({ lease_token = w.lease_token, reason = "lost" }), true)
			helpers.assert_eq(#w.verdicts, 0)
			helpers.assert_eq(manager.status().reason, nil)
		end)
	end)

	helpers.it("is refused when the policy has no answer to it", function()
		world.managed(function(w, manager)
			manager.start(world.options())
			helpers.assert_eq(w.ports.on_verdict({ lease_token = w.lease_token, reason = "lost" }), false)
			helpers.assert_eq(w.refusals, { VERDICT_REFUSED })
		end)
	end)

	helpers.it("reports one refusal however many follow", function()
		world.managed(function(w, manager)
			manager.start(world.options())
			w.ports.on_verdict(nil)
			w.ports.on_verdict(nil)
			helpers.assert_eq(w.refusals, { VERDICT_REFUSED })
		end)
	end)
end)

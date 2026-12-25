--- tests/unit/diagnostics/ui/healthcheck/test_probes_behaviour.lua

--- ==============================================================================
--- MODULE: Diagnostics Probe Plumbing Behaviour (macOS)
--- DESCRIPTION:
--- The plumbing of a probe run, the configuration probe and the slices of the
--- local state probe: timeouts, durations, failure details and cleanup.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.diagnostics_healthcheck.probes_world")

local YIELD, case, start = World.YIELD, World.case, World.start
local timer_of, request_of, run_yields = World.timer_of, World.request_of, World.run_yields

helpers.describe("diagnostics probe plumbing (macOS)", function()
	case("arms each probe with its own timeout", function(Probes, world)
		start(Probes, world)
		local watchdogs = {}
		for _, timer in ipairs(world.timers) do
			if timer.delay ~= YIELD then watchdogs[#watchdogs + 1] = timer.delay end
		end
		helpers.assert_eq(watchdogs, { 1, 2, 3, 4, 5, 6, 7, 8, 9 })
		helpers.assert_true(world.appleevent_config == world.schema.probes.appleevent_transport)
	end)

	case("rounds the duration and logs the answer with its failure detail", function(Probes, world)
		start(Probes, world)
		world.now = 112.5
		request_of(world, "https://api.invalid").callback({ status = 503 })
		helpers.assert_eq(world.published.github_api.result, { state = "error", detail = "HTTP 503", ms = 13 })
		helpers.assert_eq(world.dones[#world.dones], "Probe 'github_api' answered: error (13 ms): HTTP 503.")
		helpers.assert_eq(timer_of(world, 3).cancels, 1)
	end)

	case("rounds a duration below the half down", function(Probes, world)
		start(Probes, world)
		world.now = 112.45
		request_of(world, "https://api.invalid").callback({ status = 503 })
		helpers.assert_eq(world.published.github_api.result.ms, 12)
	end)

	case("stops the AI and PAC requests of a probe that times out", function(Probes, world)
		world.pac_url = "http://proxy.invalid/pac"
		start(Probes, world)
		timer_of(world, 5).callback()
		helpers.assert_eq(world.client_cancels, 1)
		world.tasks["/usr/sbin/scutil"].on_done(0, "settings")
		timer_of(world, 4).callback()
		helpers.assert_eq(world.client_cancels, 2)
	end)

	case("cancels a whole run, stopping every actor and timer", function(Probes, world)
		local cancels = 0
		world.actor = {
			snapshot = function() return { cleanup = "settled" } end,
			cancel = function()
				cancels = cancels + 1
				error("controlled actor", 0)
			end,
		}
		local run = start(Probes, world)
		local configuration_yield
		for _, timer in ipairs(world.timers) do
			if timer.delay == YIELD then configuration_yield = configuration_yield or timer end
		end
		world.appleevent_done({ state = "ok" })
		run.cancel()
		helpers.assert_eq(run.cancelled, true)
		helpers.assert_eq(configuration_yield.cancels, 1)
		helpers.assert_eq(cancels, 1)
		helpers.assert_eq(world.errors, { "Probe 'appleevent_transport' could not be stopped: controlled actor." })
		helpers.assert_nil(world.published.github_api)
		helpers.assert_eq(run.results.github_api.state, "cancelled")
	end)

	case("adds no detail to an ok answer, nor an empty one", function(Probes, world)
		world.actor = { snapshot = function() return { cleanup = "settled" } end }
		start(Probes, world)
		world.appleevent_done({ state = "ok", detail = "nonce_acknowledged" })
		helpers.assert_eq(world.dones[#world.dones], "Probe 'appleevent_transport' answered: ok (0 ms).")
		request_of(world, "https://api.invalid").callback({ error = "" })
		helpers.assert_eq(world.dones[#world.dones], "Probe 'github_api' answered: error (0 ms).")
	end)

end)

helpers.describe("diagnostics probe failures (macOS)", function()
	case("times out a silent probe once and stops its request", function(Probes, world)
		start(Probes, world)
		timer_of(world, 3).callback()
		helpers.assert_eq(world.published.github_api.result.state, "timeout")
		helpers.assert_eq(world.client_cancels, 1)
		request_of(world, "https://api.invalid").callback({ status = 200 })
		helpers.assert_eq(world.published.github_api.count, 1)
	end)

	case("runs no body when its timeout cannot be armed", function(Probes, world)
		world.refuse[3] = true
		start(Probes, world)
		helpers.assert_eq(world.published.github_api.result,
			{ state = "error", detail = "the timeout could not be armed", ms = 0 })
		helpers.assert_nil(request_of(world, "https://api.invalid"))
		helpers.assert_eq(timer_of(world, 3).cancels, 1)
	end)

	case("turns a raising body into the first line of its error", function(Probes, world)
		world.get_throws = "broken client\nsecond line"
		start(Probes, world)
		helpers.assert_eq(world.published.github_api.result.detail, "broken client")
		helpers.assert_eq(world.published.github_api.result.state, "error")
	end)

end)

helpers.describe("diagnostics probe cancellation and AppleEvent watchdog (macOS)", function()
	case("logs a canceller that raises and still publishes", function(Probes, world)
		world.cancel_throws = true
		start(Probes, world)
		request_of(world, "https://api.invalid").callback({ status = 503 })
		helpers.assert_eq(world.errors, { "Probe 'github_api' could not be stopped: controlled client cancel." })
		helpers.assert_eq(world.published.github_api.result.state, "error")
	end)

	case("copies the AppleEvent answer before timing it", function(Probes, world)
		world.actor = { snapshot = function() return { cleanup = "settled" } end }
		local run = start(Probes, world)
		local owned = { state = "ok", cleanup = "pending" }
		world.appleevent_done(owned)
		helpers.assert_eq(owned, { state = "ok", cleanup = "pending" }, "the actor keeps its own table")
		helpers.assert_eq(run.results.appleevent_transport, { state = "ok", cleanup = "settled", ms = 0 })
		helpers.assert_eq(run.watchdogs, {})
	end)

end)

helpers.describe("diagnostics probe cleanup debt (macOS)", function()
	case("turns an unretired watchdog into cleanup debt", function(Probes, world)
		world.actor = { snapshot = function() return { cleanup = "settled" } end }
		world.stop_refused = { [9] = true }
		local run = start(Probes, world)
		world.appleevent_done({ state = "ok" })
		local result = world.published.appleevent_transport.result
		helpers.assert_eq(result.state, "error")
		helpers.assert_eq(result.detail, "watchdog_cleanup_debt")
		helpers.assert_eq(result.cleanup, "pending")
		helpers.assert_eq(run.has_pending_cleanup(), true)
		run.refresh_cleanup()
		helpers.assert_eq(run.results.appleevent_transport.cleanup, "pending")
		timer_of(world, 9).on_settled()
		helpers.assert_eq(run.watchdogs, {})
		helpers.assert_eq(run.has_pending_cleanup(), false)
	end)

	case("keeps a failed answer's detail under watchdog debt", function(Probes, world)
		world.stop_refused = { [9] = true }
		start(Probes, world)
		world.appleevent_done({ state = "error", detail = "permission_refused" })
		local result = world.published.appleevent_transport.result
		helpers.assert_eq(result.state, "error")
		helpers.assert_eq(result.detail, "permission_refused")
		helpers.assert_eq(result.cleanup, "pending")
	end)

	case("refuses a watchdog it cannot observe", function(Probes, world)
		world.observer_refused = true
		start(Probes, world)
		local result = world.published.appleevent_transport.result
		helpers.assert_eq(result.state, "error")
		helpers.assert_eq(result.detail, "watchdog_observer_refused")
		helpers.assert_eq(result.cleanup, "pending")
		helpers.assert_nil(world.appleevent_done, "the body never ran")
		helpers.assert_eq(timer_of(world, 9).cancels, 1)
	end)

	case("refreshes the retained actor's facts and keeps debt visible", function(Probes, world)
		local status = { cleanup = "pending", runtime_pid = 5, sender_context = "s", qualification_scope = "q",
			native_status = -3 }
		world.actor = { snapshot = function() return status end }
		local run = start(Probes, world)
		run.refresh_cleanup()
		helpers.assert_nil(run.results.appleevent_transport)
		world.appleevent_done({ state = "error" })
		helpers.assert_eq(run.has_pending_cleanup(), true)
		status = { cleanup = "settled", runtime_pid = 6, sender_context = "s2", qualification_scope = "q2",
			native_status = -4 }
		run.refresh_cleanup()
		helpers.assert_eq(run.results.appleevent_transport, { state = "error", ms = 0, cleanup = "settled",
			runtime_pid = 6, sender_context = "s2", qualification_scope = "q2", native_status = -4 })
		helpers.assert_eq(run.has_pending_cleanup(), false)
	end)

	case("runs only the local probes when asked", function(Probes, world)
		local run = start(Probes, world, { local_only = true, overrides = "overrides" })
		helpers.assert_eq(#world.requests, 0)
		helpers.assert_eq(next(world.tasks), nil)
		helpers.assert_eq(run.has_pending_cleanup(), false)
		run.refresh_cleanup()
		run.cancel()
		helpers.assert_eq(run.cancelled, true)
		helpers.assert_eq(run.results.configuration.state, "cancelled")
		helpers.assert_eq(run.results.local_state.state, "cancelled")
		helpers.assert_eq(world.published, {})
		helpers.assert_eq(world.dones[1], "Probe 'configuration' cancelled after 0 ms.")
		helpers.assert_eq(timer_of(world, YIELD).cancels, 1)
	end)
end)

--- Steps that each hold the thread for one duration.
local function steps(world, durations)
	local ran = {}
	for index, duration in ipairs(durations) do
		world.steps[index] = function()
			ran[#ran + 1] = index
			world.now = world.now + duration
		end
	end
	return ran
end

helpers.describe("diagnostics configuration and local state probes (macOS)", function()
	case("reads the configuration after one yield", function(Probes, world)
		start(Probes, world, { local_only = true, overrides = "overrides" })
		helpers.assert_eq(world.published, {})
		run_yields(world)
		helpers.assert_eq(world.context_calls, { { world.schema, "overrides" } })
		helpers.assert_eq(world.published.configuration.result.state, "ok")
		helpers.assert_eq(world.published.configuration.sections, { configuration = "rows" })
	end)

	case("reports a raising configuration reader", function(Probes, world)
		world.configuration_throws = true
		start(Probes, world, { local_only = true })
		run_yields(world)
		helpers.assert_eq(world.published.configuration.result,
			{ state = "error", cleanup = "settled", detail = "broken reader", ms = 0 })
	end)

	case("slices the steps at the phase A budget", function(Probes, world)
		local ran = steps(world, { 9, 1, 4, 4 })
		start(Probes, world, { local_only = true })
		helpers.assert_true(world.step_snapshot == world.snapshot)
		run_yields(world)
		helpers.assert_eq(ran, { 1, 2 }, "the slice stops once it reaches the budget")
		helpers.assert_nil(world.published.local_state)
		run_yields(world)
		helpers.assert_eq(ran, { 1, 2, 3, 4 })
		helpers.assert_eq(world.published.local_state.result.state, "ok")
		helpers.assert_true(world.published.local_state.sections == world.sections)
	end)

	case("arms no further slice after the last step", function(Probes, world)
		steps(world, { 50 })
		start(Probes, world, { local_only = true })
		run_yields(world)
		local yields = 0
		for _, timer in ipairs(world.timers) do if timer.delay == YIELD then yields = yields + 1 end end
		helpers.assert_eq(yields, 2, "one for the configuration, one for the only slice")
		helpers.assert_eq(world.published.local_state.result.state, "ok")
	end)

end)

helpers.describe("diagnostics local state failures (macOS)", function()
	case("is an error on a single raising step", function(Probes, world)
		world.steps = { function() error("only fact", 0) end }
		start(Probes, world, { local_only = true })
		run_yields(world)
		helpers.assert_eq(world.published.local_state.result.state, "error")
		helpers.assert_eq(world.published.local_state.result.detail, "step 1: only fact")
	end)

	case("names every raising step and keeps going", function(Probes, world)
		local last = false
		world.steps = {
			function() error("first fact\ntrace", 0) end,
			function() error("second fact", 0) end,
			function() last = true end,
		}
		start(Probes, world, { local_only = true })
		run_yields(world)
		local answer = world.published.local_state
		helpers.assert_eq(answer.result.state, "error")
		helpers.assert_eq(answer.result.detail, "step 1: first fact; step 2: second fact")
		helpers.assert_true(answer.sections == world.sections)
		helpers.assert_true(last)
	end)

	case("stops when the next slice cannot be armed", function(Probes, world)
		local ran = steps(world, { 10, 1 })
		start(Probes, world, { local_only = true })
		world.refuse[YIELD] = true
		run_yields(world)
		helpers.assert_eq(ran, { 1 })
		helpers.assert_eq(world.published.local_state.result.detail, "the next slice could not be armed")
		helpers.assert_eq(world.published.local_state.result.state, "error")
		helpers.assert_true(world.published.local_state.sections == world.sections)
	end)

	case("fails at once when the first slice cannot be armed", function(Probes, world)
		world.refuse[YIELD] = true
		start(Probes, world, { local_only = true })
		helpers.assert_eq(world.published.local_state.result.detail, "the first slice could not be armed")
		helpers.assert_eq(world.published.local_state.result.state, "error")
	end)

	case("cancels the pending slice only", function(Probes, world)
		local run = start(Probes, world, { local_only = true })
		local slice = world.timers[#world.timers]
		helpers.assert_eq(slice.delay, YIELD)
		run.cancel()
		helpers.assert_eq(slice.cancels, 1)
		local second = start(Probes, world, { local_only = true })
		local ran = world.timers[#world.timers]
		ran.callback()
		second.cancel()
		helpers.assert_eq(ran.cancels, 0)
	end)
end)

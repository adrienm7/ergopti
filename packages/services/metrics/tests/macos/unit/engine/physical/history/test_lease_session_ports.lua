--- tests/unit/metrics/engine/physical/history/test_lease_session_ports.lua

--- What one history session answers its capture ports, and when it lets the
--- native capture and its exact scopes go.
local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

--- Calls a source binder as the coordinator does and returns everything it answered.
local function bind(w, name)
	return table.pack(w.dependencies.binders[name]("owner", 32, function() end, function() end))
end

helpers.describe("physical history session source binders", function()
	helpers.it("hand the coordinator each source's token and scope", function()
		world.legacy(function(w)
			world.bound(w)
			for _, name in ipairs({ "configuration", "context", "engine", "system", "pause" }) do
				local result = bind(w, name)
				helpers.assert_eq(result[1], name .. "_token", name)
				helpers.assert_eq(result[2], nil, name)
				helpers.assert_true(rawequal(result[3], w.binds[name].scope), name)
			end
		end)
	end)

	helpers.it("keep the scope and the reason of a source that refused its bootstrap", function()
		world.legacy(function(w)
			world.bound(w)
			w.answers.bind_refused = true
			for _, name in ipairs({ "configuration", "context" }) do
				local result = bind(w, name)
				helpers.assert_eq(result[1], nil, name)
				helpers.assert_eq(result[2], "bind_refused", name)
				helpers.assert_true(rawequal(result[3], w.binds[name].scope), name)
			end
		end)
	end)

	helpers.it("ask only the lifecycle sources for an initial snapshot", function()
		world.legacy(function(w)
			world.bound(w)
			for _, name in ipairs({ "engine", "system", "pause" }) do
				bind(w, name)
				helpers.assert_eq(w.binds[name].arguments[5], true, name)
			end
			bind(w, "configuration")
			helpers.assert_eq(w.binds.configuration.arguments.n, 4)
		end)
	end)
end)

helpers.describe("physical history session readiness", function()
	helpers.it("ignores a baseline announced before its clock, without a refusal", function()
		world.legacy(function(w, session)
			helpers.assert_eq(w.ports.baseline_ready(), false)
			helpers.assert_eq(w.refusals, {})
			helpers.assert_eq(session.status().state, "prepared")
		end)
	end)

	helpers.it("accepts its clock once and reports the bound state", function()
		world.legacy(function(w, session)
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), true)
			helpers.assert_eq(w.capacity, 32)
			helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), false)
			helpers.assert_eq(session.status().state, "bound")
			helpers.assert_eq(w.ports.baseline_ready(), true)
			helpers.assert_eq(#w.samples, 0, "the per-lease session never samples the context")
			helpers.assert_eq(w.refusals, {})
		end)
	end)

	helpers.it("refuses its clock when any scope or the coordinator is missing", function()
		for _, case in ipairs({ { "capture_bound", false }, { "clock_refused", true },
			{ "coordinator_state", "refused" } }) do
			world.legacy(function(w, session)
				w.answers[case[1]] = case[2]
				helpers.assert_eq(w.ports.clock_ready(world.TIMEBASE), false, case[1])
				helpers.assert_eq(w.refusals, { "physical_history_clock_ready_refused" }, case[1])
				helpers.assert_eq(session.status().reason, "physical_history_clock_ready_refused", case[1])
			end)
		end
	end)

	helpers.it("refuses a baseline the coordinator does not confirm", function()
		world.legacy(function(w)
			world.bound(w)
			w.answers.capture_ready = false
			helpers.assert_eq(w.ports.baseline_ready(), false)
			helpers.assert_eq(w.refusals, { "physical_history_baseline_ready_refused" })
		end)
	end)
end)

helpers.describe("physical history session context queries", function()
	helpers.it("answers the coordinator's decision only while it is running", function()
		world.legacy(function(w, session)
			helpers.assert_eq(w.ports.context("7"), { allowed = false })
			world.bound(w)
			helpers.assert_eq(w.ports.context("7"), { allowed = true, at = "7" })
			helpers.assert_eq(w.ports.context_interval("1", "2"), { allowed = true, at = "1", to = "2" })
			session.stop()
			helpers.assert_eq(w.ports.context("7"), { allowed = false })
			helpers.assert_eq(w.ports.context_interval("1", "2"), { allowed = false })
		end)
	end)

	helpers.it("denies and reports a coordinator query that raises", function()
		world.legacy(function(w)
			world.bound(w)
			w.hooks.context = function() error("coordinator broke") end
			helpers.assert_eq(w.ports.context("7"), { allowed = false })
			helpers.assert_eq(w.refusals, { "physical_history_context_failed" })
			helpers.assert_eq(w.capture_stops, 1)
		end)
	end)

	helpers.it("stops the capture only after the query in flight has returned", function()
		world.legacy(function(w, session)
			world.bound(w)
			local during
			w.hooks.context = function()
				session.stop()
				during = { stops = w.capture_stops, retired = session.retired() }
			end
			helpers.assert_eq(w.ports.context("7"), { allowed = false })
			helpers.assert_eq(during, { stops = 0, retired = false })
			helpers.assert_eq(w.capture_stops, 1)
			helpers.assert_eq(session.retired(), true)
		end)
	end)
end)

helpers.describe("physical history session retirement", function()
	helpers.it("waits for the coordinator, the capture and its release in turn", function()
		world.legacy(function(w, session)
			world.bound(w)
			w.answers.stop_pending, w.answers.coordinator_retired, w.answers.release = true, false, false
			helpers.assert_eq(session.retired(), false, "a running session is not retired")
			session.stop()
			helpers.assert_eq(session.status().state, "stopping")
			helpers.assert_eq(session.retired(), false)
			w.answers.coordinator_retired = true
			helpers.assert_eq(session.retired(), false)
			helpers.assert_eq(w.releases, 0, "an unsettled capture is not released")
			w.capture_settled = true
			helpers.assert_eq(session.retired(), false)
			w.answers.release = true
			helpers.assert_eq(session.retired(), true)
			helpers.assert_eq(session.status().state, "retired")
			local releases = w.releases
			helpers.assert_eq(session.retired(), true)
			helpers.assert_eq(w.releases, releases)
		end)
	end)
end)

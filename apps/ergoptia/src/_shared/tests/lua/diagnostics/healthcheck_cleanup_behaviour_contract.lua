--- _shared/tests/lua/diagnostics/healthcheck_cleanup_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostic cleanup receipts
--- DESCRIPTION:
--- Cancel and archive keep every actor reachable until it reports it has no
--- pending cleanup, and never rewrite a result that already settled.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local Cleanup = require("diagnostics.engine.healthcheck.cleanup")

--- A probe run that records its calls in order.
local function actor(name, calls, pending, results)
	return {
		results = results,
		cancel = function() calls[#calls + 1] = name .. ".cancel" end,
		refresh_cleanup = function() calls[#calls + 1] = name .. ".refresh" end,
		has_pending_cleanup = function() return pending end,
	}
end

--- Registers the "diagnostics cleanup: refresh" cases.
local function describe_refresh()
	helpers.describe("diagnostics cleanup: refresh", function()
		helpers.it("refreshes live and retired actors and drops only the settled ones", function()
			local calls = {}
			local settled, busy, unknown = actor("a", calls, false), actor("b", calls, true), actor("c", calls, nil)
			local session = { probes = actor("live", calls, false), snapshot = {},
				probe_history = { { run = settled, probes = "A" }, { run = busy, probes = "B" }, { run = unknown, probes = "C" },
					{ probes = "D" } } }
			Cleanup.refresh(session)
			helpers.assert_eq(calls, { "live.refresh", "a.refresh", "b.refresh", "c.refresh" })
			helpers.assert_eq(session.probe_history[1].run, nil)
			helpers.assert_true(session.probe_history[2].run == busy and session.probe_history[3].run == unknown)
			helpers.assert_eq(session.snapshot.retired_probes,
				{ { probes = "A" }, { probes = "B" }, { probes = "C" }, { probes = "D" } })
			helpers.assert_true(session.probes ~= nil, "the live run is never dropped by refresh")
		end)

		helpers.it("works with no run, no history and actors without the optional methods", function()
			local session = { snapshot = {} }
			Cleanup.refresh(session)
			helpers.assert_eq(session.snapshot.retired_probes, {})
			local run = {}
			session = { probes = {}, snapshot = {}, probe_history = { { run = run, probes = "x" } } }
			Cleanup.refresh(session)
			helpers.assert_true(session.probe_history[1].run == run, "an actor that cannot say is kept")
		end)
	end)
end

--- Registers the "diagnostics cleanup: cancel" cases.
local function describe_cancel()
	helpers.describe("diagnostics cleanup: cancel", function()
		helpers.it("cancels then refreshes the run and every retained cohort", function()
			local calls = {}
			local session = { probes = actor("live", calls, true), snapshot = { probes = {} },
				probe_history = { { run = actor("old", calls, true), probes = "p" }, { probes = "q" } } }
			Cleanup.cancel(session)
			helpers.assert_eq(calls, { "live.cancel", "live.refresh", "old.cancel", "old.refresh", "live.refresh", "old.refresh" })
			helpers.assert_eq(#session.snapshot.retired_probes, 2)
		end)

		helpers.it("marks each pending probe with what was observed, else cancelled with pending cleanup", function()
			local observed = { state = "ok", ms = 3 }
			local withclean = { state = "error", cleanup = "settled" }
			local calls = {}
			local run = actor("live", calls, true, { seen = observed, clean = withclean, done = { state = "other" } })
			local done = { state = "ok" }
			local session = { probes = run, snapshot = { probes = {
				seen = { state = "pending" }, clean = { state = "pending" }, lost = { state = "pending" }, done = done,
			} } }
			Cleanup.cancel(session)
			local probes = session.snapshot.probes
			helpers.assert_true(probes.seen == observed)
			helpers.assert_eq(probes.seen, { state = "ok", ms = 3, cleanup = "pending" })
			helpers.assert_eq(probes.clean, { state = "error", cleanup = "settled" })
			helpers.assert_eq(probes.lost, { state = "cancelled", cleanup = "pending" })
			helpers.assert_true(probes.done == done)
			helpers.assert_eq(done, { state = "ok" })
		end)

		helpers.it("cancels pending probes when no run exists or it cannot refresh", function()
			local session = { snapshot = { probes = { a = { state = "pending" } } } }
			Cleanup.cancel(session)
			helpers.assert_eq(session.snapshot.probes.a, { state = "cancelled", cleanup = "pending" })
			local count = 0
			session = { probes = { cancel = function() count = count + 1 end }, snapshot = { probes = {} },
				probe_history = { { run = { cancel = function() count = count + 10 end }, probes = "p" } } }
			Cleanup.cancel(session)
			helpers.assert_eq(count, 11)
		end)
	end)
end

--- Registers the "diagnostics cleanup: archive" cases.
local function describe_archive()
	helpers.describe("diagnostics cleanup: archive", function()
		helpers.it("does nothing without a run", function()
			local session = { snapshot = { probes = { a = { state = "pending" } } } }
			Cleanup.archive(session)
			helpers.assert_eq(session, { snapshot = { probes = { a = { state = "pending" } } } })
		end)

		helpers.it("appends the cancelled run with its snapshot's probes and forgets it", function()
			local calls = {}
			local run, first = actor("live", calls, true), { probes = "first" }
			local probes = { a = { state = "pending" } }
			local session = { probes = run, snapshot = { probes = probes }, probe_history = { first } }
			Cleanup.archive(session)
			helpers.assert_eq(session.probes, nil)
			helpers.assert_eq(#session.probe_history, 2)
			helpers.assert_true(session.probe_history[1] == first)
			helpers.assert_true(session.probe_history[2].run == run and session.probe_history[2].probes == probes)
			helpers.assert_eq(session.snapshot.retired_probes, { { probes = "first" }, { probes = probes } })
			helpers.assert_eq(probes.a, { state = "cancelled", cleanup = "pending" })
			helpers.assert_eq(calls[1], "live.cancel")
		end)

		helpers.it("starts a history and releases an actor already settled", function()
			local session = { probes = actor("live", {}, false), snapshot = { probes = {} } }
			Cleanup.archive(session)
			helpers.assert_eq(#session.probe_history, 1)
			helpers.assert_eq(session.probe_history[1].run, nil)
		end)
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	describe_refresh()
	describe_cancel()
	describe_archive()
end

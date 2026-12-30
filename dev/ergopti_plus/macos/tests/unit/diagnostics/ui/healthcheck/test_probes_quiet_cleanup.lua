--- tests/unit/diagnostics/ui/healthcheck/test_probes_quiet_cleanup.lua

--- ==============================================================================
--- MODULE: Diagnostics Probe Cleanup Traces (macOS)
--- DESCRIPTION:
--- What a probe run leaves in the log and in its debts: each start is traced
--- under the probes' tag, a stop that works logs nothing, and a watchdog whose
--- second cancel is acknowledged is no longer owed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.diagnostics_healthcheck.probes_world")

local case, start = World.case, World.start

helpers.describe("diagnostics probe traces and debts (macOS)", function()
	case("traces each start under its own tag", function(Probes, world)
		local traces = {}
		package.loaded["core.logger.engine.logger"].trace = function(tag, message, ...)
			traces[#traces + 1] = tag .. ": " .. string.format(message, ...)
		end
		start(Probes, world)
		helpers.assert_eq(traces[3], "healthcheck.probes: Probe 'github_api' started (timeout 3000 ms)…")
		helpers.assert_eq(#traces, 9)
	end)

	case("logs no failure for a run every part of which stops", function(Probes, world)
		world.actor = { snapshot = function() return { cleanup = "settled" } end, cancel = function() end }
		local run = start(Probes, world)
		world.appleevent_done({ state = "ok" })
		run.cancel()
		helpers.assert_eq(world.errors, {})
	end)

	case("leaves alone a sampler that offers no way to stop", function(Probes, world)
		hs.host.cpuUsage = function() return {} end
		local run = start(Probes, world)
		run.cancel()
		helpers.assert_eq(world.errors, {})
	end)

	case("owes no watchdog once its retried cancel is acknowledged", function(Probes, world)
		world.actor = { snapshot = function() return { cleanup = "settled" } end }
		world.stop_refused = { [9] = true }
		local run = start(Probes, world)
		world.appleevent_done({ state = "ok" })
		helpers.assert_eq(run.has_pending_cleanup(), true)
		world.stop_refused = nil
		run.cancel()
		helpers.assert_eq(run.has_pending_cleanup(), false)
	end)
end)

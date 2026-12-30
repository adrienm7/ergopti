--- tests/unit/ai/adapters/test_native_python_probe_clock_gap.lua

--- ==============================================================================
--- MODULE: Retained Python Header Probe — a clock lost for one reading
--- DESCRIPTION:
--- The deadline timer needs one reading of the clock once the task exists. When
--- that reading fails, no timer bounds the task, so it is never started, even if
--- the clock answers again at the very next reading.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.support.ai.native_probe_fixture")

local INVALID_READING = -1

helpers.describe("native header probe without a deadline", function()
	helpers.it("retires the task instead of starting it unbounded", function()
		Probe.with_hooked_probe(function(probe, world)
			world.spawn_hook = function() world.first_reading = INVALID_READING end
			local path, state = probe.get(Probe.CANDIDATE, Probe.NAMESPACE, "arm64")
			helpers.assert_nil(path)
			helpers.assert_eq(state, "pending")
			helpers.assert_eq({ #world.spawns, #world.timers, world.started, world.terminated }, { 1, 0, 0, 1 })

			world.spawns[1].settled = true
			world.spawns[1].observer()
			world.spawn_hook = nil
			path, state = probe.get(Probe.CANDIDATE, Probe.NAMESPACE, "arm64")
			helpers.assert_nil(path)
			helpers.assert_eq(state, "pending", "a retired attempt leaves no verdict behind")
			helpers.assert_eq({ #world.spawns, #world.timers, world.started }, { 2, 1, 1 })
		end)
	end)
end)

return true

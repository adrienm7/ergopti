--- tests/unit/core/lifecycle/engine/test_main_thread_settings.lua

--- ==============================================================================
--- MODULE: Main-Thread Settings
--- DESCRIPTION:
--- Pins the two sets of constants that protect the keyboard event taps from
--- main-thread work: the hold thresholds shared by the logger and the field run,
--- and the exact pacing given to Lua's collector.
---
--- FEATURES & RATIONALE:
--- 1. The bounds are a contract between two readers: a reader that could change
---    them would make the other judge by another bound.
--- 2. The behaviour of the pacing is measured by test_collector_pacing; its exact
---    request is pinned here, since Lua silently accepts any value.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("main-thread hold thresholds", function()
	helpers.it("counts from 250 ms and names from one second", function()
		local hold = require("core.lifecycle.engine.main_thread_hold")
		helpers.assert_eq(hold.COUNT_MS, 250)
		helpers.assert_eq(hold.REPORT_MS, 1000)
	end)

	helpers.it("refuses every write, at the writer's line", function()
		local hold = require("core.lifecycle.engine.main_thread_hold")
		for _, name in ipairs({ "COUNT_MS", "EXTRA_MS" }) do
			local before = hold[name]
			local ok, err = pcall(function() hold[name] = 1 end)
			helpers.assert_eq(ok, false, name)
			helpers.assert_contains(err, "test_main_thread_settings.lua:")
			helpers.assert_contains(err, "main_thread_hold is read-only")
			helpers.assert_eq(hold[name], before)
		end
	end)
end)

helpers.describe("collector pacing request", function()
	helpers.it("asks once for the incremental collector, keeping Lua's step size", function()
		local pacing = require("core.lifecycle.engine.collector_pacing")
		local calls, original = {}, collectgarbage
		collectgarbage = function(...) calls[#calls + 1] = table.pack(...) end
		local ok, err = pcall(pacing.apply)
		collectgarbage = original
		helpers.assert_eq(ok, true, tostring(err))
		-- A pause of 150 %, the smallest multiplier, and 0 for "unchanged".
		helpers.assert_eq(calls, { { n = 4, "incremental", 150, 1, 0 } })
	end)
end)

return true

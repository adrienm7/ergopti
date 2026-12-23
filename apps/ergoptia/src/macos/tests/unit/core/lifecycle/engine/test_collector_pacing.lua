--- tests/unit/core/lifecycle/engine/test_collector_pacing.lua

--- ==============================================================================
--- MODULE: Garbage collector pacing
--- DESCRIPTION:
--- A collection cycle must never fall on a few key presses, and the driver must
--- apply its pacing before it allocates anything.
---
--- ROOT CAUSE ENCODED:
--- With Lua's default pacing a cycle over the booted driver's heap swept eight
--- megabytes inside one key-down callback and held four keys 16 to 42 ms
--- (hs-perf-collector-pacing). The bytes one small allocation frees do not
--- depend on the machine, so they are the measure here, never a clock.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pacing = require("core.lifecycle.engine.collector_pacing")

-- Garbage of the order of the driver's own between two cycles.
local GARBAGE_OBJECTS = 150000
local ALLOCATION_BYTES = 1024
local ALLOCATIONS_MAX = 60000
local FREED_AT_ONCE_MAX_KB = 512
-- What one expansion allocates, in small tables, and the most it may free.
local EXPANSION_OBJECTS = 1500
local FREED_BY_EXPANSION_MAX_KB = 1024
-- The peak Lua's own pacing reaches over the same live heap, with a margin.
local PEAK_GROWTH_MAX = 1.15
local EXPANSIONS = 2500

--- The most one small allocation frees over a complete cycle.
--- @return number kilobytes
--- @return boolean completed
local function largest_sweep()
	collectgarbage("collect")
	local floor_kb = collectgarbage("count")
	collectgarbage("stop")
	-- A chain, not an array: one large table would be freed whole at any pacing.
	local garbage = nil
	for _ = 1, GARBAGE_OBJECTS do garbage = { garbage } end
	garbage = nil
	collectgarbage("restart")
	local largest, before = 0, collectgarbage("count")
	local peak = before
	for index = 1, ALLOCATIONS_MAX do
		local text = string.rep("x", ALLOCATION_BYTES - 8) .. index
		local after = collectgarbage("count")
		if #text > 0 and before - after > largest then largest = before - after end
		before = after
		if after < floor_kb + (peak - floor_kb) / 4 then return largest, true end
	end
	return largest, false
end

helpers.describe("collector pacing (hs-perf-collector-pacing)", function()
	helpers.it("spreads the sweep of a cycle over many small allocations", function()
		local mode = collectgarbage("incremental", 200, 100, 13)
		local ok, err = pcall(function()
			local default_kb = largest_sweep()
			helpers.assert_true(default_kb > FREED_AT_ONCE_MAX_KB,
				string.format("the default pacing must show the burst this guards (freed %.0f KB)", default_kb))
			Pacing.apply()
			local paced_kb, completed = largest_sweep()
			helpers.assert_true(completed, "a paced cycle must still finish and free the garbage")
			helpers.assert_true(paced_kb < FREED_AT_ONCE_MAX_KB,
				string.format("one allocation freed %.0f KB at once", paced_kb))
		end)
		collectgarbage("incremental", 200, 100, 13)
		collectgarbage(mode)
		if not ok then error(err, 0) end
	end)

	helpers.it("asks little of an expansion, and lets the heap grow no further (hs-perf-expansion-tail)", function()
		--- Allocates as a series of expansions does.
		--- @return number freed_kb The most one of them freed.
		--- @return number peak_kb
		local function expansions()
			collectgarbage("collect")
			collectgarbage("collect")
			local freed, peak = 0, 0
			for _ = 1, EXPANSIONS do
				local before = collectgarbage("count")
				local chain = nil
				for _ = 1, EXPANSION_OBJECTS do chain = { chain } end
				local after = collectgarbage("count")
				freed, peak = math.max(freed, before - after), math.max(peak, after)
			end
			return freed, peak
		end
		-- A live heap the driver could have, so that a cycle has something to walk.
		local live = {}
		for index = 1, GARBAGE_OBJECTS do live[index] = { index } end
		local mode = collectgarbage("incremental", 200, 4, 13)
		local ok, err = pcall(function()
			local former_kb, former_peak = expansions()
			helpers.assert_true(former_kb > FREED_BY_EXPANSION_MAX_KB,
				string.format("the former pacing must show what this guards (freed %.0f KB)", former_kb))
			Pacing.apply()
			local freed_kb, peak = expansions()
			helpers.assert_true(freed_kb < FREED_BY_EXPANSION_MAX_KB,
				string.format("one expansion freed %.0f KB", freed_kb))
			helpers.assert_true(peak < former_peak * PEAK_GROWTH_MAX,
				string.format("the heap peaked at %.0f KB instead of %.0f", peak, former_peak))
		end)
		collectgarbage("incremental", 200, 100, 13)
		collectgarbage(mode)
		helpers.assert_eq(#live, GARBAGE_OBJECTS)
		if not ok then error(err, 0) end
	end)

	helpers.it("is applied before the driver loads its other modules", function()
		local source = helpers.read_driver_source("BootGuard.is_guarded"):gsub("%-%-[^\n]*", "")
		local applied = source:find('require("core.lifecycle.engine.collector_pacing").apply()', 1, true)
		helpers.assert_true(applied ~= nil, "init.lua must apply the pacing")
		local first_module = source:find('require("core.logger.engine.logger")', 1, true)
		helpers.assert_true(first_module ~= nil and applied < first_module, "and must do so before its modules load")
	end)
end)

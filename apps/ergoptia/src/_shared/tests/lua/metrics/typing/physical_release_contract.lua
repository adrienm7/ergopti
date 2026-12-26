--- _shared/tests/lua/metrics/typing/physical_release_contract.lua

--- ==============================================================================
--- MODULE: Physical Release And Interval Contract
--- DESCRIPTION:
--- How long a key was held is counted once, as a tap or a hold, and only when
--- every moment of that hold was allowed to be recorded: these cases pin the
--- accepted durations, the hold counters and the permission over an interval.
--- ==============================================================================

local M = {}

--- Durations and the counters of one hold row.
local function release_cases(helpers)
	local Release = require("metrics.engine.capture.physical_release")

	helpers.describe("metrics.engine.capture.physical_release: the hold counters", function()
		helpers.it("accepts whole milliseconds up to what 64-bit nanoseconds hold", function()
			helpers.assert_eq(Release.duration(0), 0)
			helpers.assert_eq(Release.duration(9223372036854), 9223372036854)
			for _, refused in ipairs({ -1, 1.5, 9223372036855, "5", 0 / 0, math.huge }) do
				local ok, why = pcall(Release.duration, refused)
				helpers.assert_true(not ok and tostring(why):find("nonnegative integer hold_ms", 1, true) ~= nil,
					tostring(refused))
			end
		end)

		helpers.it("adds one release to its row, a tap up to the threshold and a hold past it", function()
			local row = { sum_ms = 0, count = 0, max_ms = 0, tap_count = 0, hold_count = 0 }
			Release.accumulate(row, 200, 200)
			helpers.assert_eq(row, { sum_ms = 200, count = 1, max_ms = 200, tap_count = 1, hold_count = 0 })
			Release.accumulate(row, 201, 200)
			Release.accumulate(row, 50, 200)
			helpers.assert_eq(row, { sum_ms = 451, count = 3, max_ms = 201, tap_count = 2, hold_count = 1 })
		end)

		helpers.it("leaves the row untouched for a duration it refuses", function()
			local row = { sum_ms = 0, count = 0, max_ms = 0, tap_count = 0, hold_count = 0 }
			helpers.assert_true(not pcall(Release.accumulate, row, -5, 200))
			helpers.assert_eq(row, { sum_ms = 0, count = 0, max_ms = 0, tap_count = 0, hold_count = 0 })
		end)
	end)
end

--- The permission held over a whole press.
local function interval_cases(helpers)
	local Interval = require("metrics.engine.capture.physical_interval")

	--- Observations as { at, allowed } pairs.
	local function seen(...)
		local out = {}
		for _, pair in ipairs({ ... }) do out[#out + 1] = { at = pair[1], allowed = pair[2] } end
		return out
	end

	helpers.describe("metrics.engine.capture.physical_interval: nothing forbidden is recorded", function()
		helpers.it("needs an allowed observation at or before the press", function()
			helpers.assert_eq(Interval.permits(seen(), 10, 20), false)
			helpers.assert_eq(Interval.permits(seen({ 11, true }), 10, 20), false, "nothing covers the press")
			helpers.assert_eq(Interval.permits(seen({ 10, true }), 10, 20), true, "observed at the press")
			helpers.assert_eq(Interval.permits(seen({ 1, false }), 10, 20), false)
			helpers.assert_eq(Interval.permits(seen({ 1, false }, { 5, true }), 10, 20), true, "the last one before counts")
			helpers.assert_eq(Interval.permits(seen({ 1, true }, { 5, false }), 10, 20), false)
		end)

		helpers.it("refuses a hold with any forbidden moment, its release included", function()
			helpers.assert_eq(Interval.permits(seen({ 1, true }, { 15, false }, { 16, true }), 10, 20), false)
			helpers.assert_eq(Interval.permits(seen({ 1, true }, { 20, false }), 10, 20), false)
			helpers.assert_eq(Interval.permits(seen({ 1, true }, { 21, false }), 10, 20), true, "after the release")
			helpers.assert_eq(Interval.permits(seen({ 1, true }, { 15, "yes" }), 10, 20), false)
			helpers.assert_eq(Interval.permits(seen({ 1, "yes" }), 10, 20), false, "only true allows")
			helpers.assert_eq(Interval.permits(seen({ 1, true }, { 15, true }, { 20, true }), 10, 20), true)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	release_cases(helpers)
	interval_cases(helpers)
end

return M

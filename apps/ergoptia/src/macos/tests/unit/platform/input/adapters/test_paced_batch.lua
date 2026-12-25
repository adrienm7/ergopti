--- tests/unit/platform/input/adapters/test_paced_batch.lua

--- ==============================================================================
--- MODULE: Paced Batch
--- DESCRIPTION:
--- The pacing arithmetic of a synthetic batch: which requests it refuses, how many
--- events of a batch are paced, and how long it waits between erases and text.
--- ==============================================================================

local helpers = require("tests.helpers")
local PacedBatch = require("platform.input.paced_batch")

helpers.describe("paced batch: the requests it accepts", function()
	for _, case in ipairs({
		{ 1, 1000, nil, "one erase at the shortest delay" },
		{ 7, 2500.5, nil, "a delay between two microseconds" },
		{ 0, 1000, 0, "a wholly paced batch without erase nor settle" },
		{ 2, 1000, 15000, "a wholly paced batch with erases and a settle" },
		{ 3.0, 1000, nil, "a whole number held as a float" },
	}) do
		helpers.it("accepts " .. case[4], function()
			local accepted, refusal = pcall(PacedBatch.require_valid, case[1], case[2], case[3])
			helpers.assert_eq(accepted, true, tostring(refusal))
		end)
	end
end)

helpers.describe("paced batch: the requests it refuses", function()
	for _, case in ipairs({
		{ 0, 1000, nil, "delete_pairs", "no erase when only erases are paced" },
		{ -1, 1000, 0, "delete_pairs", "a negative erase count" },
		{ 1.5, 1000, nil, "delete_pairs", "half an erase" },
		{ "2", 1000, nil, "delete_pairs", "an erase count that is no number" },
		{ 1, 999, nil, "delay", "a delay under one millisecond" },
		{ 1, "1000", nil, "delay", "a delay that is no number" },
		{ 1, nil, nil, "delay", "a missing delay" },
		{ 1, 1000, -1, "settle", "a negative settle" },
		{ 1, 1000, "5", "settle", "a settle that is no number" },
	}) do
		helpers.it("refuses " .. case[5] .. " and names the argument", function()
			local refusal = helpers.assert_throws(function()
				PacedBatch.require_valid(case[1], case[2], case[3])
			end, case[5] .. " must be refused")
			helpers.assert_contains(tostring(refusal), case[4], "the refusal names the faulty argument")
		end)
	end
end)

helpers.describe("paced batch: how much of a batch is paced", function()
	for _, case in ipairs({
		-- events, erase events, delay, settle, paced events, settle ticks, promise
		{ 10, 4, 1000, nil, 4, 0, "a terminal paces its erases alone" },
		{ 9, 4, 1000, nil, 4, 0, "a terminal batch may hold a lone event" },
		{ 10, 4, 1000, 5000, 10, 4, "one tick of the settle already separates two pairs" },
		{ 10, 4, 1000, 5001, 10, 5, "a started tick is waited in full" },
		{ 10, 4, 1000, 1000, 10, 0, "a settle of one tick adds none" },
		{ 10, 4, 1000, 0, 10, 0, "no settle never gives a negative wait" },
		{ 10, 0, 1000, 5000, 10, 0, "a batch without erase has nothing to settle" },
		{ 10, 10, 1000, 5000, 10, 0, "a batch of erases alone has nothing to settle" },
	}) do
		helpers.it(case[7], function()
			local paced, ticks = PacedBatch.extent(case[1], case[2], case[3], case[4])
			helpers.assert_eq(paced, case[5], "paced events")
			helpers.assert_eq(ticks, case[6], "ticks between the erases and the rest")
		end)
	end

	helpers.it("refuses a wholly paced batch that holds a lone event", function()
		local refusal = helpers.assert_throws(function() PacedBatch.extent(9, 4, 1000, 5000) end)
		helpers.assert_contains(tostring(refusal), "pairs", "the refusal says what the batch must hold")
	end)
end)

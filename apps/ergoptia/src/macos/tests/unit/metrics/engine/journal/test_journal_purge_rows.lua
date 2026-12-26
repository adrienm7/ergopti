--- tests/unit/metrics/engine/journal/test_journal_purge_rows.lua

--- ==============================================================================
--- MODULE: Rows of a Purged Batch Tests
--- DESCRIPTION:
--- Which rows of one ingest batch may still be counted when the batch holds a
--- purge: nothing up to the newest purge instant, everything after it.
---
--- FEATURES & RATIONALE:
--- 1. The answer is checked row by row, so a purged count cannot come back.
--- ==============================================================================

local helpers = require("tests.helpers")

local PurgeRows = helpers.load_with_stubs("metrics.engine.journal.purge_rows")
local TOMBSTONE = helpers.load_with_stubs("metrics.engine.maintenance").TOMBSTONE_ACTION

local function row(name, timestamp)
	return { entry = { name = name, timestamp = timestamp } }
end

local function purge(name, timestamp)
	return { entry = { name = name, timestamp = timestamp, action = TOMBSTONE } }
end

--- Asks which rows of a batch may be counted.
--- @return table names Names of the rows kept, in order.
--- @return number resets How often the pending word context was dropped.
--- @return table items The rows as answered.
local function aggregate(batch)
	local resets = 0
	local items = PurgeRows.to_aggregate(batch, { reset_ngram_ctx = function() resets = resets + 1 end })
	local names = {}
	for index, item in ipairs(items) do names[index] = item.entry.name end
	return names, resets, items
end

helpers.describe("rows of a batch without a purge", function()
	helpers.it("are all counted, and the pending word goes on", function()
		local batch = { row("a", "2026-03-04 10:00:00.000"), row("b"),
			{ entry = { name = "c", action = "other", timestamp = "2026-03-04 11:00:00.000" } } }
		local names, resets, items = aggregate(batch)
		helpers.assert_eq(names, { "a", "b", "c" })
		helpers.assert_eq(items, batch)
		helpers.assert_eq(resets, 0)
	end)

	helpers.it("are all counted when the purge row has no readable instant", function()
		for _, instant in ipairs({ false, 1700000000 }) do
			local names, resets = aggregate({ row("a", "2026-03-04 10:00:00.000"), purge("p", instant or nil) })
			helpers.assert_eq(names, { "a", "p" })
			helpers.assert_eq(resets, 0)
		end
	end)
end)

helpers.describe("rows of a batch with a purge", function()
	helpers.it("counts only the rows after the purge instant and drops the pending word", function()
		local names, resets = aggregate({
			row("before", "2026-03-04 09:59:59.999"),
			row("same instant", "2026-03-04 10:00:00.000"),
			purge("p", "2026-03-04 10:00:00.000"),
			row("after", "2026-03-04 10:00:00.001"),
			row("undated"),
			row("numbered", 1700000000),
			row("later", "2026-03-04 12:00:00.000"),
		})
		helpers.assert_eq(names, { "after", "later" })
		helpers.assert_eq(resets, 1)
	end)

	helpers.it("answers no row when the purge covers the whole batch", function()
		local names, resets = aggregate({ row("a", "2026-03-04 09:00:00.000"), purge("p", "2026-03-04 10:00:00.000") })
		helpers.assert_eq(names, {})
		helpers.assert_eq(resets, 1)
	end)

	helpers.it("obeys the newest of two purges, whichever was read first", function()
		local older, newer = "2026-03-04 10:00:00.000", "2026-03-04 12:00:00.000"
		for _, order in ipairs({ { older, newer }, { newer, older } }) do
			local names = aggregate({ purge("p1", order[1]), purge("p2", order[2]),
				row("between", "2026-03-04 11:00:00.000"), row("after", "2026-03-04 13:00:00.000") })
			helpers.assert_eq(names, { "after" })
		end
	end)
end)

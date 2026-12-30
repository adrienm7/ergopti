--- tests/unit/metrics/engine/journal/test_ledger_cursor.lua

--- ==============================================================================
--- MODULE: Where today.log Resumes After Damaged Markers
--- DESCRIPTION:
--- The newest consumed position is found in data.sql also when the line breaks
--- around its markers were lost: a position read too low counts the same keys
--- twice, one read too high loses keys.
--- ==============================================================================

local helpers = require("tests.helpers")
local LedgerCursor = require("metrics.engine.journal.ledger_cursor")

local FIRST = "-- === ingest batch 2026-10-16 10:00:00.000 (offset 0 -> 40, 1 entry(ies)) ==="
local SECOND = "-- === ingest batch 2026-10-17 09:00:00.000 (offset 40 -> 90, 1 entry(ies)) ==="
local ROLLOVER = "-- === day rollover 2026-10-16 -> 2026-10-17 ==="
local NEXT_ROLLOVER = "-- === day rollover 2026-10-17 -> 2026-10-18 ==="

local function cursor(ledger) return LedgerCursor.cursor(ledger, #ledger) end

helpers.describe("the today.log position data.sql records", function()
	helpers.it("is the start of a new journal when nothing was ever ingested", function()
		local start = { offset = 0, trailing_rollover = false }
		helpers.assert_eq(LedgerCursor.cursor(nil, nil), start)
		helpers.assert_eq(LedgerCursor.cursor(FIRST, nil), start, "no batch is known to be complete")
	end)

	helpers.it("is the end of the batch that touches the day rollover before it", function()
		helpers.assert_eq(cursor(FIRST .. "\n" .. ROLLOVER .. SECOND),
			{ offset = 90, date = "2026-10-17", trailing_rollover = false })
	end)

	helpers.it("belongs to the last of two day rollovers that touch", function()
		helpers.assert_eq(cursor(FIRST .. "\n" .. ROLLOVER .. NEXT_ROLLOVER),
			{ offset = 0, date = "2026-10-18", trailing_rollover = false })
	end)

	helpers.it("belongs to a day rollover that is the first thing in the file", function()
		helpers.assert_eq(cursor(ROLLOVER .. "\n"), { offset = 0, date = "2026-10-17", trailing_rollover = false })
	end)

	helpers.it("is read past a header cut short after its own position", function()
		local cut = FIRST:match("^.-%-> 40,")
		helpers.assert_eq(cursor(cut .. SECOND), { offset = 90, date = "2026-10-16", trailing_rollover = false })
	end)
end)

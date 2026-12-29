--- tests/unit/metrics/engine/journal/id_repair/test_restarted_copy.lua

--- ==============================================================================
--- MODULE: What The Repaired File Holds, Byte For Byte
--- DESCRIPTION:
--- The repair writes the only durable copy of the statistics again. What it does
--- not understand must stop it, and everything it has no reason to change must be
--- there as it was: the markers place the journal, the other rows are not its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Memory = require("tests.support.metrics.id_restarts_memory")

local typed, batch, ledger = Memory.typed, Memory.batch, Memory.ledger
local FIRST = batch(typed(1, 1, "a"), typed(2, 2, "b"))
local UNREADABLE, CUT = "a row could not be read", "its last batch is cut"

helpers.describe("the file a repair writes", function()
	helpers.it("changes the numbers of the later rows and nothing else", function()
		local foreign = typed(1, 1, "x", { device = "'mac-b'" })
		local tail = "\n-- === day rollover 2026-03-04 -> 2026-03-05 ===\n"
		local function later(one, two) return batch(typed(one, 11, "c"), foreign, typed(two, 12, "it's; -- d\r")) end
		local world = Memory.run(ledger(FIRST, "\nDELETE FROM events_typing WHERE id=9;\n", later(1, 2), tail))
		helpers.assert_eq(world.published, ledger(FIRST, "\nDELETE FROM events_typing WHERE id=9;\n", later(3, 4), tail))
	end)

	helpers.it("keeps the frame and the position of a batch that lost every row", function()
		local world = Memory.run(ledger(FIRST, batch(typed(1, 1, "a"))))
		helpers.assert_eq(world.published, ledger(FIRST, batch(typed(1, 1, "a"):gsub(".+", ""), nil)))
	end)

	helpers.it("ends as the former one, with or without a last line break", function()
		for _, ending in ipairs({ "", "\n", "\n\n", "\n-- a remark\n" }) do
			local later = batch(typed(1, 11, "c")):gsub("\n$", "") .. ending
			for _, budget_ms in ipairs({ 1, math.huge }) do
				local world = Memory.run(ledger(FIRST, later), { budget_ms = budget_ms })
				helpers.assert_eq(world.published, ledger(FIRST, (later:gsub("%('mac%-a', 1,", "('mac-a', 3,"))))
			end
		end
	end)
end)

helpers.describe("a history the repair cannot write again", function()
	local later = batch(typed(1, 11, "c"))
	local one_more = ", ('mac-a', 2, '" .. Memory.at(2) .. "', 'Editor', 'b', '[]', NULL);"
	local several = typed(1, 1, "a"):gsub(";$", one_more)
	local refused = {
		{ "several rows in one statement after the restart", ledger(FIRST, batch(several)), UNREADABLE },
		{ "several rows in one statement before the restart", ledger(batch(several), later), UNREADABLE },
		{ "a statement that is no row", ledger(FIRST, later, batch("INSERT INTO events_typing SELECT * FROM events_typing;")), UNREADABLE },
		{ "a row without a number", ledger(FIRST, later, batch(typed("NULL", 12, "d"))), UNREADABLE },
		{ "a number that is not whole", ledger(FIRST, later, batch(typed("4.5", 12, "d"))), UNREADABLE },
		{ "a row without an instant", ledger(FIRST, later, batch((typed(4, 12, "d"):gsub("'2026[^']*'", "NULL")))), UNREADABLE },
		{ "a last batch without its end", ledger(FIRST, later) .. "\nBEGIN TRANSACTION;\n" .. typed(2, 12, "d") .. "\n", CUT },
		{ "a last statement cut", ledger(FIRST, later) .. "\nBEGIN TRANSACTION;\n" .. typed(2, 12, "d"):sub(1, 60) .. "\n", CUT },
		{ "a last remark cut", ledger(FIRST, later) .. "-- === ingest ba", CUT },
	}
	for _, case in ipairs(refused) do
		helpers.it("is left as it is: " .. case[1], function()
			local world = Memory.run(case[2])
			helpers.assert_eq({ world.status, world.reason, world.published }, { "failed", case[3] })
		end)
	end
end)

helpers.describe("a history with a row nobody can read", function()
	helpers.it("is refused before a byte of the new file is written", function()
		local bad = ledger(FIRST, batch(typed(1, 11, "c")), batch(typed("NULL", 12, "d")))
		local world = Memory.run(bad, { budget_ms = 1 })
		helpers.assert_eq({ world.status, world.reason, world.stage }, { "failed", UNREADABLE, "" })
	end)
end)

helpers.describe("a batch cut before its end, further up the file", function()
	local function cut(...) return "\nBEGIN TRANSACTION;\n" .. table.concat({ ... }, "\n") .. "\n" end

	helpers.it("takes the number of no other row, in any generation", function()
		local row_c, row_d, row_e = typed(2, 3, "c"), typed(3, 4, "d"), typed(4, 5, "e")
		local world = Memory.run(ledger(batch(typed(1, 1, "a")), batch(typed(1, 2, "b")), cut(row_c, row_d), batch(row_c, row_d, row_e)))
		helpers.assert_eq(world.status, "done")
		helpers.assert_eq(Memory.shown(world.published), { "a", "b", "c", "d", "e" })
	end)

	helpers.it("hides no row typed twice in a generation that follows", function()
		local row_c = typed(1, 3, "c")
		local world = Memory.run(ledger(batch(typed(1, 1, "a")), batch(typed(1, 2, "b")), cut(typed(2, 3, "c")), batch(typed(2, 3, "c")),
			batch(row_c, typed(2, 3, "c"))))
		helpers.assert_eq({ world.status, Memory.shown(world.published) }, { "done", { "a", "b", "c", "c" } })
	end)

	helpers.it("is no restart by itself", function()
		local row = typed(3, 3, "c")
		helpers.assert_eq(Memory.run(ledger(FIRST, cut(row), batch(row, typed(4, 4, "d")))).status, "healthy")
	end)
end)

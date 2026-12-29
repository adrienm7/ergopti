--- tests/unit/metrics/engine/journal/id_repair/test_restarted_generations.lua

--- ==============================================================================
--- MODULE: Rows Whose Numbers Started Again
--- DESCRIPTION:
--- A cache shows the first row written under a number and hides the others. These
--- cases write a history whose numbers started again and read what a cache built
--- from the repaired file shows: a missing word is a day lost from the statistics,
--- a word there twice is a day counted twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Memory = require("tests.support.metrics.id_restarts_memory")

local typed, switched, batch = Memory.typed, Memory.switched, Memory.batch
local ROLLOVER = "\n-- === day rollover 2026-03-03 -> 2026-03-04 ===\n"

local function repaired(ledger)
	local world = Memory.run(ledger)
	helpers.assert_eq({ world.status, world.reason }, { "done" })
	return Memory.shown(world.published), world
end

--- Repairs these batches and answers what the new file shows.
local function shown_after(...) return repaired(Memory.ledger(...)) end

local CASES = {
	{ name = "the day counted again after the old days, with the rows typed since",
		ledger = { batch(typed(1, 1, "old1"), typed(2, 2, "old2"), typed(3, 3, "old3")), ROLLOVER,
			batch(typed(4, 11, "day1"), typed(5, 12, "day2")), batch(typed(1, 11, "day1"), typed(2, 12, "day2")),
			batch(typed(3, 21, "new1"), typed(4, 22, "new2"), typed(5, 23, "new3"), typed(6, 24, "new4")) },
		shows = { "day1", "day2", "new1", "new2", "new3", "new4", "old1", "old2", "old3" }, counts = { 4, 2 }, highest = 11 },
	{ name = "a restart before any day was over",
		ledger = { batch(typed(1, 1, "a"), typed(2, 2, "b")), batch(typed(1, 1, "a"), typed(2, 2, "b"), typed(3, 3, "c")) },
		shows = { "a", "b", "c" }, counts = { 1, 2 }, highest = 5 },
	{ name = "two restarts",
		ledger = { batch(typed(1, 1, "a"), typed(2, 2, "b")), batch(typed(1, 2, "b"), typed(2, 3, "c")),
			batch(typed(3, 4, "d")), batch(typed(1, 4, "d"), typed(2, 5, "e")) },
		shows = { "a", "b", "c", "d", "e" }, counts = { 3, 2 }, highest = 7 },
	{ name = "a row typed in two generations is dropped from each later one",
		ledger = { batch(typed(1, 1, "a"), typed(2, 2, "b")), batch(typed(1, 1, "a"), typed(2, 3, "c")),
			batch(typed(1, 1, "a"), typed(2, 3, "c"), typed(3, 4, "d")) },
		shows = { "a", "b", "c", "d" }, counts = { 2, 3 }, highest = 7 },
	{ name = "a number free in one table and taken in another",
		ledger = { batch(typed(1, 1, "a"), switched(2, 2, "Mail")), batch(switched(1, 11, "Notes"), typed(2, 12, "b")) },
		shows = { "Mail", "Notes", "a", "b" }, counts = { 2, 0 }, highest = 4 },
	{ name = "a repeated row whose number was free in its table",
		ledger = { batch(typed(1, 1, "a"), switched(2, 2, "Mail")), batch(switched(1, 2, "Mail"), typed(2, 3, "b")) },
		shows = { "Mail", "a", "b" }, counts = { 1, 1 }, highest = 4 },
	{ name = "numbers that start again above 1, from a cache filled in part",
		ledger = { batch(typed(1, 1, "a"), typed(2, 2, "b"), typed(3, 3, "c")), batch(typed(3, 4, "d"), typed(4, 5, "e")) },
		shows = { "a", "b", "c", "d", "e" }, counts = { 2, 0 }, highest = 7 },
	{ name = "a batch written out of order",
		ledger = { batch(typed(3, 3, "c"), typed(1, 1, "a"), typed(2, 2, "b")), batch(typed(2, 5, "e"), typed(1, 4, "d")) },
		shows = { "a", "b", "c", "d", "e" }, counts = { 2, 0 }, highest = 5 },
	{ name = "rows outside any batch",
		ledger = { "\n" .. typed(1, 1, "a") .. "\n", "\n" .. typed(2, 2, "b") .. "\n", "\n" .. typed(1, 2, "b") .. "\n",
			"\n" .. typed(2, 3, "c") .. "\n" },
		shows = { "a", "b", "c" }, counts = { 1, 1 }, highest = 4 },
	{ name = "a generation whose later batches go back further than its first one",
		ledger = { batch(typed(1, 5, "a")), batch(typed(1, 20, "x")), batch(typed(2, 5, "a"), typed(3, 21, "y")) },
		shows = { "a", "x", "y" }, counts = { 2, 1 }, highest = 4 },
	{ name = "a history without its heading",
		ledger = { batch(typed(1, 1, "a")), batch(typed(1, 2, "b")) }, bare = typed(1, 0, "0") .. "\n",
		shows = { "0", "a", "b" }, counts = { 2, 0 }, highest = 3 },
	{ name = "a day counted again by several smaller batches",
		ledger = { batch(typed(1, 1, "a"), typed(2, 2, "b"), typed(3, 3, "c")), batch(typed(1, 1, "a")), batch(typed(2, 2, "b")),
			batch(typed(3, 3, "c")), batch(typed(4, 4, "d")) },
		shows = { "a", "b", "c", "d" }, counts = { 1, 3 }, highest = 7 },
}

helpers.describe("a history whose row numbers started again", function()
	for _, case in ipairs(CASES) do
		helpers.it("shows every row once: " .. case.name, function()
			local ledger = case.bare and case.bare .. table.concat(case.ledger) or Memory.ledger(table.unpack(case.ledger))
			local shown, world = repaired(ledger)
			helpers.assert_eq(shown, case.shows)
			helpers.assert_eq({ world.repair.counts() }, case.counts, "rows renumbered, rows dropped")
			helpers.assert_eq(world.highest, case.highest, "the next row goes above it")
			helpers.assert_eq(Memory.run(world.published).status, "healthy", "and is not repaired again")
		end)
	end
end)

helpers.describe("equal rows of a history", function()
	helpers.it("stay two when one generation holds both", function()
		local shown = shown_after(batch(typed(1, 1, "a")), batch(typed(1, 2, "b"), typed(2, 2, "b")))
		helpers.assert_eq(shown, { "a", "b", "b" })
		shown = shown_after(batch(typed(1, 2, "b")), batch(typed(2, 2, "b")), batch(typed(1, 1, "c")))
		helpers.assert_eq(shown, { "b", "b", "c" }, "in two batches too")
	end)

	helpers.it("stay when the generations before hold it once, however often it was counted", function()
		local twice = batch(typed(1, 2, "b"), typed(2, 2, "b"))
		helpers.assert_eq(shown_after(batch(typed(1, 2, "b")), batch(typed(1, 2, "b"), typed(2, 3, "c")), twice), { "b", "b", "c" })
	end)

	helpers.it("go once for each time an earlier generation holds them", function()
		local twice = { typed(1, 2, "b"), typed(2, 2, "b"), typed(3, 2, "b") }
		helpers.assert_eq(shown_after(batch(typed(1, 2, "b"), typed(2, 2, "b")), batch(table.unpack(twice))), { "b", "b", "b" })
		helpers.assert_eq(shown_after(batch(table.unpack(twice)), batch(typed(1, 2, "b"), typed(2, 4, "c"))), { "b", "b", "b", "c" })
	end)

	helpers.it("are only equal with the same instant, table and values", function()
		local shown = shown_after(batch(typed(1, 1, "a"), typed(2, 2, "b"), switched(3, 2, "Editor")),
			batch(typed(1, 1, "a", { app = "'Mail'" }), typed(2, 3, "b"), switched(3, 2, "Mail")))
		helpers.assert_eq(shown, { "Editor", "Mail", "a", "a", "b", "b" })
	end)
end)

helpers.describe("a batch appended twice", function()
	local first, second = batch(typed(1, 1, "a"), typed(2, 2, "b")), batch(typed(3, 3, "c"))

	helpers.it("is no restart", function()
		local world = Memory.run(Memory.ledger(first, first, second, second))
		helpers.assert_eq({ world.status, world.stage }, { "healthy", "" })
	end)

	helpers.it("keeps the numbers of its first copy when a restart follows or precedes it", function()
		local later = batch(typed(1, 11, "d"), typed(2, 12, "e"))
		local shown, world = shown_after(first, first, second, later, first, later, batch(typed(3, 13, "f")))
		helpers.assert_eq(shown, { "a", "b", "c", "d", "e", "f" })
		helpers.assert_eq(world.highest, 6)
	end)

	helpers.it("brings back no row its first copy lost", function()
		local again = batch(typed(1, 1, "a"), typed(2, 2, "b"), typed(3, 3, "c"))
		helpers.assert_eq(shown_after(first, again, again, batch(typed(4, 4, "d"))), { "a", "b", "c", "d" })
		local repeated = batch(typed(1, 1, "a"), typed(2, 3, "c"))
		helpers.assert_eq(shown_after(first, second, repeated, repeated, batch(typed(3, 4, "d"))), { "a", "b", "c", "d" })
	end)

	helpers.it("is not taken for a batch whose first row alone is the same", function()
		helpers.assert_eq(shown_after(first, batch(typed(1, 1, "a"), typed(2, 3, "c"))), { "a", "b", "c" })
	end)

	helpers.it("is told from another batch by its numbers, its rows, its size and its instant", function()
		for name, other in pairs({ instant = batch(typed(1, 5, "a"), typed(2, 6, "b")), size = batch(typed(1, 1, "a"), typed(2, 2, "bb")),
			numbers = batch(typed(2, 1, "a"), typed(3, 2, "b")),
			millisecond = batch(typed(1, 1, "a"), (typed(2, 2, "b"):gsub("%.000'", ".001'"))) }) do
			helpers.assert_eq(Memory.run(Memory.ledger(first, other)).status, "done", name)
		end
	end)

	helpers.it("is told from a long one that only differs in its first row", function()
		local one, other = { typed(1, 1, "a") }, { typed(1, 2, "a") }
		for id = 2, 40 do one[id], other[id] = typed(id, 9, "z"), typed(id, 9, "z") end
		local _, world = shown_after(batch(table.unpack(one)), batch(table.unpack(other)))
		helpers.assert_eq({ world.repair.counts() }, { 1, 39 })
	end)

	helpers.it("loses no row for another generation's repeated one", function()
		local late = batch(typed(8, 30, "z"))
		local _, world = shown_after(batch(typed(1, 1, "a"), typed(2, 2, "b"), typed(3, 3, "c"), typed(4, 4, "d"), typed(5, 5, "e")),
			batch(typed(1, 11, "f"), typed(2, 12, "g"), typed(3, 3, "c"), typed(4, 14, "h"), typed(5, 15, "i")),
			batch(typed(1, 21, "j")), late, late)
		helpers.assert_eq({ world.repair.counts() }, { 7, 1 })
	end)
end)

helpers.describe("a sound history", function()
	local sound = Memory.ledger(batch(typed(1, 1, "a"), switched(2, 2, "Mail")), ROLLOVER, batch(typed(5, 3, "b")), batch())
	local others = { ["an empty file"] = "", ["a heading alone"] = Memory.HEADING, ["numbers with a gap"] = sound,
		["a last batch cut"] = sound .. "\nBEGIN TRANSACTION;\n" .. typed(6, 4, "c"),
		["a row nobody can read"] = sound .. batch("INSERT INTO events_typing SELECT * FROM events_typing;"),
		["rows of another device under the same numbers"] = sound .. batch(typed(1, 9, "x", { device = "'mac-b'" })) }

	for name, ledger in pairs(others) do
		helpers.it("is neither copied nor replaced: " .. name, function()
			local world = Memory.run(ledger)
			helpers.assert_eq({ world.status, world.stage, world.source == ledger, world.repair.has_started() },
				{ "healthy", "", true, false })
		end)
	end
end)

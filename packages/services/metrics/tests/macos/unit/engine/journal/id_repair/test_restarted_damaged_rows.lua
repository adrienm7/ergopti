--- tests/unit/metrics/engine/journal/id_repair/test_restarted_damaged_rows.lua

--- ==============================================================================
--- MODULE: Restarted Numbers Among Unusual Rows
--- DESCRIPTION:
--- A batch taken for a second copy of another one hides its rows for good, and a
--- row taken for a repeated one is dropped. These histories hold batches that
--- almost look alike, damaged instants or numbers, and texts that almost say the
--- same: every row must still be shown, or the history left as it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local Memory = require("tests.support.metrics.id_restarts_memory")

local typed, batch, ledger = Memory.typed, Memory.batch, Memory.ledger

--- The same row with another instant, whole or cut.
local function at(instant, row) return (row:gsub("'2026[^']*'", "'" .. instant .. "'", 1)) end

--- A text of a given length that starts with its own letter.
local function long(letter, length) return letter .. ("x"):rep(length - 1) end

--- Batches that a short sum of their numbers, sizes and instants could confuse.
local PAIRS = {
	{ name = "rows in another order, with other lengths",
		first = { typed(1, 1, "a"), typed(2, 2, long("b", 32)) }, second = { typed(2, 1, long("c", 32)), typed(1, 2, "d") } },
	{ name = "a number and an instant that both moved",
		first = { typed(1, 1, "a"), typed(10, 2, "b"), typed(100, 3, "c") },
		second = { at("2026-03-04 10:00:01.001", typed(1, 1, "d")), typed(41, 2, "e"), typed(100, 3, "f") } },
	{ name = "an instant whose first character is damaged",
		first = { typed(1, 1, "a") }, second = { at("0026-03-04 10:00:01.000", typed(1, 1, "b")) } },
	{ name = "an instant that is gone and one cut to its first character",
		first = { at("", typed(1, 1, long("a", 34102))) }, second = { at("2", typed(1, 1, "b")) } },
	{ name = "other numbers whose digits read the same side by side",
		first = { at("", typed(1, 1, "a")), at("", typed(11, 1, long("b", 956))) }, second = { at("20", typed(1, 1, long("c", 2080))) } },
}

helpers.describe("two batches that almost look alike", function()
	for _, pair in ipairs(PAIRS) do
		helpers.it("keep every row: " .. pair.name, function()
			local world = Memory.run(ledger(batch(table.unpack(pair.first)), batch(table.unpack(pair.second))))
			helpers.assert_eq({ world.status, world.reason }, { "done" })
			helpers.assert_eq(#Memory.shown(world.published), #pair.first + #pair.second)
		end)
	end
end)

helpers.describe("a restarted history with a damaged row", function()
	helpers.it("keeps two equal rows of the generation that started at number 0", function()
		local world = Memory.run(ledger(batch(typed(1, 1, "a")), batch(typed(0, 1, "a")), batch(typed(1, 1, "a"), typed(2, 3, "c"))))
		helpers.assert_eq(world.status, "done")
		helpers.assert_eq(Memory.shown(world.published), { "a", "a", "c" })
		helpers.assert_eq({ { world.repair.counts() }, world.highest }, { { 2, 1 }, 3 }, "one repeated row, no second restart")
	end)

	helpers.it("leaves an old row it need not compare as it is, though one of its columns is named twice", function()
		local damaged = typed(1, 1, "a"):gsub("ts, app", "ts, ts x, app", 1):gsub("('2026[^']*'), ", "%1, %1, ", 1)
		local world = Memory.run(ledger(batch(damaged), batch(typed(1, 11, "b"))))
		helpers.assert_eq({ world.status, world.reason }, { "done" })
		helpers.assert_true(world.published:find(damaged, 1, true) ~= nil, "the old row keeps every byte")
	end)

	helpers.it("says that a row could not be read when an old one names a column wrongly", function()
		local damaged = typed(1, 1, "a"):gsub("app, ", "ap p, ", 1)
		local world = Memory.run(ledger(batch(damaged), batch(typed(1, 11, "b"))))
		helpers.assert_eq({ world.status, world.reason, world.published }, { "failed", "a row could not be read" })
	end)
end)

helpers.describe("two texts typed at the same instant", function()
	helpers.it("are two rows when they only differ by a blank after a leading one", function()
		local world = Memory.run(ledger(batch(typed(1, 1, " [1]")), batch(typed(1, 1, " [1 ]"))))
		helpers.assert_eq(world.status, "done")
		helpers.assert_eq(Memory.shown(world.published), { " [1 ]", " [1]" })
	end)
end)

helpers.describe("the last look at the file before it is replaced", function()
	helpers.it("ends the repair when it is refused, though the next one would be answered", function()
		local world = Memory.run(ledger(batch(typed(1, 1, "a")), batch(typed(1, 2, "b"))), { before = function(world, number)
			world.refuse.read = number == 4
		end })
		helpers.assert_eq({ world.status, world.reason, world.published }, { "failed", "the ledger could not be read" })
	end)
end)

--- tests/unit/metrics/engine/journal/id_repair/test_repaired_files.lua

--- ==============================================================================
--- MODULE: A History File Whose Row Numbers Restarted, Repaired
--- DESCRIPTION:
--- A lost cache once numbered its rows from 1 again. Without the repair the old
--- days or the recent rows are missing from the statistics, depending on the
--- cache, and the day's rows are counted twice on the other computers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local row = World.row
local OLD, DAY, NEW = "2026-03-04 10:00:0%d.000", "2026-03-05 10:00:0%d.000", "2026-03-05 11:00:0%d.000"

local function rows(pattern, word, count)
	local list = {}
	for index = 1, count do list[index] = row(pattern:format(index), word .. index) end
	return list
end

local ALL = { "day1", "day2", "new1", "new2", "new3", "new4", "old1", "old2", "old3" }

--- Leaves the files an older version left: three old rows, two of the day, then the
--- cache emptied, the day counted again and four new rows, all numbered from 1.
local function restarted(world)
	world.run({ steps = { { "type", rows = rows(OLD, "old", 3) }, { "rollover" }, { "type", rows = rows(DAY, "day", 2) } } })
	local healthy = world.ledger()
	local batch = healthy:match("\n%-%- === ingest batch [^\n]*\nBEGIN TRANSACTION;\n.*$", (healthy:find("-- === day rollover", 1, true)))
	local folder = world.folder()
	local journal = World.read(folder .. "today.log")
	local lines = {}
	for _, one in ipairs(rows(NEW, "new", 4)) do lines[#lines + 1] = World.journal_line(one.ts, one.text) end
	local first = batch:gsub("(VALUES %('[^']+', )(%d+)", function(head, id) return head .. (tonumber(id) - 3) end)
	local one_day = first:match("INSERT[^\n]*day1[^\n]*\n")
	local second = { ("\n-- === ingest batch 2026-03-05 11:00:05 (offset %d -> %d, 4 rows) ===\nBEGIN TRANSACTION;\n")
		:format(#journal, #journal + #table.concat(lines)) }
	for index, one in ipairs(rows(NEW, "new", 4)) do
		second[#second + 1] = one_day:gsub("day1", one.text):gsub("2026%-03%-05 %d%d:%d%d:%d%d%.000", one.ts)
			:gsub("(VALUES %('[^']+', )%d+", "%1" .. (2 + index))
	end
	second[#second + 1] = "COMMIT;\n"
	World.append(folder .. "data.sql", first .. table.concat(second))
	World.append(folder .. "today.log", table.concat(lines))
	world.lose_cache()
	os.remove(folder .. "data.sql.append-journal.json")
end

helpers.describe("a history file whose row numbers restarted", function()
	helpers.it("shows every row once from the next start", function()
		World.with(function(world)
			restarted(world)
			local seen = world.run({})
			helpers.assert_true(#seen.rows < #ALL, "rows are missing before the repair")
			helpers.assert_eq(world.run({}).rows, ALL)
			world.lose_cache()
			helpers.assert_eq(world.run({}).rows, ALL, "and from any new cache")
			helpers.assert_eq(world.holding("old1"), { "by_device/" .. world.ids.a .. "/data.sql" }, "no other copy stays")
		end)
	end)

	helpers.it("gives the rows typed after it numbers of their own", function()
		World.with(function(world)
			restarted(world)
			world.run({ steps = { { "type", rows = { row("2026-03-05 12:00:00.000", "after") } } } })
			world.lose_cache()
			local expected = { "after", table.unpack(ALL) }
			helpers.assert_eq(world.run({}).rows, expected)
		end)
	end)

	helpers.it("shows every row once on another computer that had read the former file", function()
		World.with(function(world)
			restarted(world)
			local before = world.run({ device = "b" })
			helpers.assert_true(#before.all_rows ~= #ALL, "the other computer counts wrong before the repair")
			world.run({})
			if os.getenv("SHOW") then print(world.ledger()) end
			helpers.assert_eq(world.run({ device = "b" }).all_rows, ALL)
		end)
	end)

	helpers.it("leaves a sound file as it is", function()
		World.with(function(world)
			world.run({ steps = { { "type", rows = rows(OLD, "old", 3) }, { "rollover" }, { "type", rows = rows(DAY, "day", 2) } } })
			local before = world.ledger()
			local outcome = world.run({})
			helpers.assert_eq({ world.ledger() == before, outcome.replacements }, { true, 0 })
		end)
	end)

	helpers.it("repairs at the next start when stopped before the new file is in place", function()
		World.with(function(world)
			restarted(world)
			local damaged = world.ledger()
			helpers.assert_eq(world.run({ stop_at_replace = true }).stopped, true)
			helpers.assert_eq(world.ledger() == damaged, true, "the former file is whole")
			world.run({})
			helpers.assert_eq(world.run({}).rows, ALL)
		end)
	end)
end)

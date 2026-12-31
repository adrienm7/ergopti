--- tests/unit/metrics/engine/journal/id_repair/test_repair_stopped_anywhere.lua

--- ==============================================================================
--- MODULE: A Repair Stopped At Any Step, And A Purge Around It
--- DESCRIPTION:
--- Real files and a real SQLite. The Mac may stop at any moment of the repair of
--- the history file: the next starts must still show every row once, give no number
--- twice and leave no second copy of the typed text; and a purge must find it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local row = World.row
local LEDGER_FILES = { "data.sql" }

--- Leaves two old rows, one of the day before last, then the last batch written
--- again from number 1 with a new row: what a lost cache once did.
--- @return table texts What must be shown.
local function restarted(world, words)
	words = words or { "old1", "old2", "day1", "new1" }
	world.run({ steps = { { "type", rows = { row("2099-03-04 10:00:01.000", words[1]), row("2099-03-04 10:00:02.000", words[2]) } },
		{ "rollover" }, { "type", rows = { row("2099-03-05 10:00:01.000", words[3]) } } } })
	local ledger, folder = world.ledger(), world.folder()
	local last = ledger:match(".*(\n%-%- === ingest batch .*)$")
	local day = last:match("INSERT[^\n]*\n")
	local function under(id, line) return (line:gsub("(VALUES %('[^']+', )%d+", "%1" .. id)) end
	local new = under(2, (day:gsub(words[3], words[4]):gsub("10:00:01", "11:00:01")))
	World.append(folder .. "data.sql", (last:gsub("INSERT[^\n]*\n", function() return under(1, day) .. new end)))
	world.lose_cache()
	os.remove(folder .. "data.sql.append-journal.json")
	table.sort(words)
	return words
end

--- @return table names The files of this device's folder that hold a word.
local function holding(world, word)
	local names = {}
	for _, path in ipairs(world.holding(word)) do names[#names + 1] = path:match("[^/]+$") end
	return names
end

local STOPS = {
	{ "after the next number is stored", { stop_before = "ledger_before_id_repair" } },
	{ "after the cache is marked", { stop_after = "ledger_before_id_repair" } },
	{ "before the new file is in place", { stop_at_replace = true } },
	{ "before the new file is compared", { stop_before = "ledger_ids_checked" } },
	{ "at the very end", { stop_after = "ledger_ids_checked" } },
}

helpers.describe("a repair stopped", function()
	for _, stop in ipairs(STOPS) do
		helpers.it("loses and doubles nothing: " .. stop[1], function()
			World.with(function(world)
				local all = restarted(world)
				helpers.assert_eq(world.run(stop[2]).stopped, true)
				world.run({ steps = { { "type", rows = { row("2099-03-05 12:00:00.000", "zz") } } } })
				all[#all + 1] = "zz"
				helpers.assert_eq(world.run({}).rows, all)
				world.lose_cache()
				helpers.assert_eq(world.run({}).rows, all, "and from a new cache")
				helpers.assert_eq(holding(world, "old1"), LEDGER_FILES, "no other copy stays")
				World.assert_framed(world.ledger())
			end)
		end)
	end

	helpers.it("while the next start changes caches shows every row at the one after", function()
		World.with(function(world)
			local all = restarted(world)
			world.run({})
			helpers.assert_eq(world.run({ stop_before = "INSERT OR IGNORE INTO events_typing" }).stopped, true)
			helpers.assert_eq(world.run({}).rows, all)
		end)
	end)
end)

helpers.describe("a repair refused", function()
	helpers.it("leaves the former file alone, without a second one", function()
		World.with(function(world)
			restarted(world)
			local damaged = world.ledger()
			world.run({ refuse_replace = true })
			helpers.assert_eq({ world.ledger() == damaged, holding(world, "old1") }, { true, LEDGER_FILES })
		end)
	end)
end)

helpers.describe("a purge around a repair", function()
	local KEPT_ROW = { "type", rows = { row(World.LATER, "kept") } }

	--- Leaves the files a repair keeps for a while, with purged text in them.
	local function left_files(world)
		world.run({ steps = { { "type", rows = { row(World.BEFORE, World.PURGED) } } } })
		for _, suffix in ipairs({ ".ids", ".before-repair" }) do
			World.append(world.folder() .. "data.sql" .. suffix, world.ledger())
		end
	end

	helpers.it("erases the stage and the former file too", function()
		World.with(function(world)
			left_files(world)
			world.run({ steps = { { "purge" }, KEPT_ROW } })
			helpers.assert_eq(world.holding(World.PURGED), {})
			helpers.assert_eq(world.run({}).rows, { "kept" })
		end)
	end)

	helpers.it("erases them with the metrics off", function()
		World.with(function(world)
			left_files(world)
			helpers.assert_eq(world.run({ steps = { { "purge" } }, stop_at_replace = true }).stopped, true)
			for _, suffix in ipairs({ ".ids", ".before-repair" }) do
				World.append(world.folder() .. "data.sql" .. suffix, World.PURGED)
			end
			world.run({ off = true })
			helpers.assert_eq(world.holding(World.PURGED), {})
		end)
	end)

	helpers.it("goes first, and the rows typed after it are repaired once", function()
		World.with(function(world)
			restarted(world)
			world.run({ steps = { { "type", rows = { row(World.BEFORE, World.PURGED) } }, { "purge" } } })
			helpers.assert_eq(world.holding(World.PURGED), {})
			helpers.assert_eq(world.run({}).rows, { "day1", "new1", "old1", "old2" })
			helpers.assert_eq(world.holding(World.PURGED), {})
		end)
	end)
end)

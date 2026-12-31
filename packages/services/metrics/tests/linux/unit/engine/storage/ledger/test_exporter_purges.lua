--- tests/unit/metrics/engine/storage/ledger/test_exporter_purges.lua

--- ==============================================================================
--- MODULE: Ledger Exporter And Purges Tests (Linux)
--- DESCRIPTION:
--- A purge must leave the user's file as well as the store, once, whatever stops
--- the daemon in between; and a store that lost its rows must never replace a
--- file that still holds them, unless a purge explains why they are gone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local World = require("tests.support.metrics.mutation.ledger_world")

local Version = require("metrics.engine.journal.ledger_version")
local HEADER = Version.header(World.DEVICE)
local MARKER = "\n-- === ingest batch NOW (offset 0 -> 7, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
local FIRST_ROW = "INSERT OR IGNORE INTO events_typing (device_id, id, ts) VALUES ('linux-memory', 7, '2026-11-05 10:00:00');\n"
local OLD_FILE = HEADER .. MARKER .. FIRST_ROW .. "COMMIT;\n"
local KEPT = "the store holds none of what data.sql has; the file is kept"

--- A ledger exported once with the purges the store holds, as a daemon that stopped leaves it.
local function exported(world, exporter, purge_rows)
	world.purge_rows = purge_rows
	assert(exporter:prepare())
	World.add(world, 2)
	assert(World.run(exporter) == "idle")
	world.told = nil
end

helpers.describe("ledger purges: a purge the file has not followed yet", function()
	helpers.it("writes the file again at the next start, tells the safety copy once, and never again", function()
		World.with(function(world, exporter, lines)
			exported(world, exporter, 1)
			world.purge_rows = 2
			local again = World.ledger(world)
			assert(again:prepare())
			helpers.assert_eq(again:status().rebuilding, true)
			helpers.assert_eq(Isolated.count(lines, "info", "(a purge erased stored text)"), 1)
			helpers.assert_eq(World.run(again), "idle")
			helpers.assert_eq(world.told, 1)
			local third = World.ledger(world)
			assert(third:prepare())
			helpers.assert_eq(third:status().rebuilding, false, "the purge is covered")
			helpers.assert_eq(world.told, 1)
		end)
	end)

	helpers.it("leaves alone a file as recent as the purges of the store", function()
		for _, purge_rows in ipairs({ 0, 1 }) do
			World.with(function(world, exporter)
				exported(world, exporter, purge_rows)
				local again = World.ledger(world)
				assert(again:prepare())
				helpers.assert_eq(again:status().rebuilding, false, tostring(purge_rows))
				again:request_rebuild()
				helpers.assert_eq(World.run(again), "idle")
				helpers.assert_nil(world.told, "no new purge to tell of")
			end)
		end
	end)

	helpers.it("takes a store that does not say how many purges it holds for one without any", function()
		World.with(function(world, exporter)
			exported(world, exporter, nil)
			world.meta[world.Ledger.META.purges] = nil
			local again = World.ledger(world)
			assert(again:prepare())
			helpers.assert_eq(again:status().rebuilding, false)
			again:request_rebuild()
			helpers.assert_eq(World.run(again), "idle")
			helpers.assert_nil(world.told)
		end)
	end)

	helpers.it("covers the first purge of a file written before purges were counted", function()
		World.with(function(world, exporter)
			exported(world, exporter, nil)
			world.meta[world.Ledger.META.purges], world.purge_rows = nil, 1
			local again = World.ledger(world)
			assert(again:prepare())
			helpers.assert_eq(again:status().rebuilding, true)
			helpers.assert_eq(World.run(again), "idle")
			helpers.assert_eq({ world.told, world.meta[world.Ledger.META.purges] }, { 1, "1" })
		end)
	end)

	helpers.it("does not count as covered a purge that arrives while rows are only added", function()
		World.with(function(world, exporter)
			exported(world, exporter, 1)
			world.purge_rows = 2
			World.add(world, 1)
			helpers.assert_eq(World.run(exporter), "idle")
			helpers.assert_eq(world.meta[world.Ledger.META.purges], "1", "the file still holds what it erased")
		end)
	end)
end)

helpers.describe("ledger purges: the safety copy and the recorded position", function()
	helpers.it("is not finished while the safety copy could not be told, and tells it again", function()
		World.with(function(world, exporter)
			exported(world, exporter, 1)
			world.purge_rows, world.copy_answer = 2, false
			local again = World.ledger(world)
			assert(again:prepare())
			local why = "the safety copy's refresh could not be recorded"
			helpers.assert_eq({ World.run(again) }, { "failed", why })
			helpers.assert_eq({ again:step() }, { "failed", why })
			helpers.assert_eq(world.meta[world.Ledger.META.purges], "1")
			world.copy_answer = true
			again:retry()
			helpers.assert_eq(World.run(again), "idle")
			helpers.assert_eq({ world.told, world.meta[world.Ledger.META.purges] }, { 2, "2" })
		end)
	end)

	helpers.it("cannot be left without anyone to tell the safety copy", function()
		World.with(function(world)
			local ok, why = pcall(world.Ledger.new, { metrics_dir = "/m", identity = world.identity, store = world.store,
				fs = world.fs, logger = world.logger })
			helpers.assert_eq(ok, false)
			helpers.assert_true(why:find("the ledger needs after_purge", 1, true) ~= nil, why)
		end)
	end)

	helpers.it("records the position under the names a later version reads", function()
		World.with(function(world, exporter)
			exported(world, exporter, 1)
			helpers.assert_eq(world.meta, { linux_ledger_device = World.DEVICE, linux_ledger_cursor = "2",
				linux_ledger_date = "2026-11-05", linux_ledger_size = tostring(#world.files[World.FILE]),
				linux_ledger_purges = "1" })
		end)
	end)
end)

--- Starts over a file with nothing recorded; returns what the start answered.
local function started(change, body)
	World.with(function(world, exporter)
		world.files[World.FILE] = OLD_FILE
		change(world)
		local answer = { exporter:prepare() }
		body(world, answer, exporter)
	end)
end

helpers.describe("ledger purges: a store that never wrote the file it finds", function()
	for label, change in pairs({
		["without its first row"] = { function(world) world.first_row = 0 end, true },
		["holding several rows like it"] = { function(world) world.first_row = 2 end, false },
		["that cannot be asked"] = { function(world) world.first_row = nil end },
	}) do
		helpers.it("keeps the file, in front of a store " .. label, function()
			started(change[1], function(world, answer, exporter)
				helpers.assert_eq(answer, { false, KEPT, change[2] }, "and says whether the rows are lost")
				helpers.assert_eq({ exporter:step() }, { "failed", "the ledger was not prepared" })
				exporter:request_rebuild()
				helpers.assert_eq(world.files[World.FILE], OLD_FILE)
				helpers.assert_nil(world.files[World.REBUILD])
			end)
		end)
	end

	helpers.it("keeps the file while its rows are being read back, even in front of its first row or a purge", function()
		for _, purge_rows in ipairs({ 0, 1 }) do
			started(function(world)
				world.first_row, world.purge_rows, world.meta.linux_ledger_restore = 1, purge_rows, "7"
			end, function(world, answer)
				helpers.assert_eq(answer, { false, KEPT, true })
				helpers.assert_nil(world.asked, "nothing is left to ask")
			end)
		end
	end)
end)

helpers.describe("ledger purges: a file the store may write again", function()
	helpers.it("writes the file again when the store holds its first row", function()
		started(function(world) world.first_row = 1 end, function(world, answer)
			helpers.assert_eq(answer, { true })
			helpers.assert_eq(world.asked, { "events_typing", "7", "2026-11-05 10:00:00" })
		end)
	end)

	helpers.it("writes the file again when a purge explains the missing rows", function()
		for _, purge_rows in ipairs({ 1, 2 }) do
			started(function(world) world.first_row, world.purge_rows = 0, purge_rows end, function(world, answer)
				helpers.assert_eq(answer, { true })
				helpers.assert_nil(world.asked)
			end)
		end
	end)

	helpers.it("writes again a file that holds no row yet", function()
		started(function(world) world.files[World.FILE] = HEADER end, function(world, answer)
			helpers.assert_eq(answer, { true })
			helpers.assert_nil(world.asked)
		end)
	end)

	helpers.it("asks nothing of the store for a file it recorded itself", function()
		World.with(function(world, exporter)
			exported(world, exporter, nil)
			world.files[World.FILE], world.first_row = OLD_FILE, 0
			helpers.assert_eq({ World.ledger(world):prepare() }, { true })
			helpers.assert_nil(world.asked)
		end)
	end)

	helpers.it("keeps the file when its first row can no longer be read", function()
		started(function(world)
			local read, reads = world.fs.read_range, 0
			world.fs.read_range = function(...)
				reads = reads + 1
				-- The version is read first
				if reads > 1 then return nil end
				return read(...)
			end
		end, function(_, answer) helpers.assert_eq(answer, { false, KEPT }) end)
	end)

	helpers.it("looks for the first row in the head of a long file alone", function()
		started(function(world) world.files[World.FILE], world.first_row = OLD_FILE .. string.rep("x", 1000000), 0 end,
			function(world, answer)
				helpers.assert_eq(answer, { false, KEPT, true })
				helpers.assert_eq(world.ranges[2], { World.FILE, 0, 8 * Version.HEAD_BYTES })
			end)
	end)
end)

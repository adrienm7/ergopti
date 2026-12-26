--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_erases_ledger.lua

--- ==============================================================================
--- MODULE: A Purge Erases The Text From data.sql
--- DESCRIPTION:
--- After the dashboard's Purge no file of the metrics folder holds a byte of the
--- purged text, and what was typed later is kept, framed and read back once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local PURGED, row = World.PURGED, World.row

helpers.describe("the dashboard's purge", function()
	helpers.it("leaves no byte of a typed word in any file of the metrics folder", function()
		World.with(function(world)
			world.run({ steps = { { "type", rows = { row(World.BEFORE, PURGED) } } } })
			helpers.assert_true(#world.holding(PURGED) > 0, "the word is stored before the purge")
			local outcome = world.run({ steps = { { "purge" } } })
			helpers.assert_eq(outcome.rows, {})
			helpers.assert_eq(world.holding(PURGED), {}, "files still holding the purged word")
			helpers.assert_eq(outcome.replies, { { ok = true } })
			local ledger = world.ledger()
			helpers.assert_true(ledger:find("'metrics_purge'", 1, true) ~= nil, "the tombstone stays")
			World.assert_framed(ledger)
		end)
	end)

	helpers.it("keeps the later rows of a batch that straddles its instant, and drops an emptied batch", function()
		World.with(function(world)
			world.run({ steps = {
				{ "type", rows = { row(World.BEFORE, PURGED .. " alone") } },
				{ "type", rows = { row(World.BEFORE, PURGED .. " mixed"), row(World.LATER, "keptstraddle") } },
				{ "purge" },
				{ "type", rows = { row(World.LATER, "keptafter") } },
			} })
			helpers.assert_eq(world.holding(PURGED), {}, "files still holding the purged word")
			local ledger = world.ledger()
			World.assert_framed(ledger)
			helpers.assert_true(ledger:find("keptstraddle", 1, true) ~= nil, "the later row of the mixed batch stays")
			helpers.assert_true(ledger:find("keptafter", 1, true) ~= nil, "a row written after the purge stays")

			world.lose_cache()
			local rebuilt = world.run({ steps = { { "type", rows = { row(World.LATER, "keptagain") } } } })
			helpers.assert_eq(rebuilt.rows, { "keptafter", "keptagain", "keptstraddle" })
		end)
	end)

	helpers.it("never imports again a purged line, even when every row before the newest position went", function()
		World.with(function(world)
			world.run({ steps = { { "type", rows = { row(World.BEFORE, PURGED), row(World.BEFORE, PURGED) } }, { "purge" } } })
			helpers.assert_eq(world.holding(PURGED), {}, "files still holding the purged word")
			world.lose_cache()
			local rebuilt = world.run({ steps = { { "type", rows = { row(World.LATER, "keptfresh") } } } })
			helpers.assert_eq(rebuilt.rows, { "keptfresh" })
			helpers.assert_eq(world.holding(PURGED), {}, "files holding the word after the rebuild")
		end)
	end)

	helpers.it("keeps the markers of the batches that survive it", function()
		World.with(function(world)
			world.run({ steps = {
				{ "type", rows = { row(World.BEFORE, PURGED) } },
				{ "rollover" },
				{ "type", rows = { row(World.LATER, "keptnextday") } },
			} })
			local before = world.ledger()
			local rollover = before:match("\n(%-%- === day rollover [^\n]*)\n")
			local surviving, scanned = nil, 0
			for header, body in before:gmatch("\n(%-%- === ingest batch [^\n]*)\n(.-)\nCOMMIT;") do
				scanned = scanned + 1
				if body:find("keptnextday", 1, true) then surviving = header end
			end
			helpers.assert_eq(scanned, 2, "batches read from the ledger")
			helpers.assert_true(rollover ~= nil and surviving ~= nil, "the ledger holds both markers")
			world.run({ steps = { { "purge" } } })
			local ledger = world.ledger()
			helpers.assert_true(ledger:find(PURGED, 1, true) == nil, "the purged word stays in data.sql")
			helpers.assert_true(ledger:find(rollover, 1, true) ~= nil, "the day rollover marker stays")
			helpers.assert_true(ledger:find(surviving, 1, true) ~= nil, "the surviving batch keeps its offsets")
			world.lose_cache()
			helpers.assert_eq(world.run({}).rows, { "keptnextday" })
		end)
	end)
end)

--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_sibling_ledger.lua

--- ==============================================================================
--- MODULE: A Purge And The Other Device's Ledger
--- DESCRIPTION:
--- A device rewrites only its own data.sql. A sibling leaves it alone when it
--- purges, and replaying a sibling's tombstone makes a device rewrite its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local PURGED, row = World.PURGED, World.row
local SIBLING = "qzjwkvsibling"

helpers.describe("a purge seen from two devices", function()
	helpers.it("rewrites each device's own data.sql, and only its own", function()
		World.with(function(world)
			world.run({ device = "a", steps = { { "type", rows = { row(World.BEFORE, PURGED) } } } })
			world.run({ device = "b", steps = { { "type", rows = { row(World.BEFORE, SIBLING) } } } })
			local first = world.ledger("a")
			helpers.assert_true(first:find(PURGED, 1, true) ~= nil)

			world.run({ device = "b", steps = { { "purge" } } })
			helpers.assert_eq(world.ledger("a"), first, "the sibling's data.sql is left untouched")
			helpers.assert_eq(world.holding(SIBLING), {}, "the purging device still holds its own text")

			local purged = world.ledger("b")
			local replayed = world.run({ device = "a" })
			helpers.assert_eq(replayed.all_rows, {}, "the replayed tombstone empties the cache")
			helpers.assert_eq(world.holding(PURGED), {}, "the replayed tombstone did not rewrite this device's file")
			World.assert_framed(world.ledger("a"))
			helpers.assert_eq(world.ledger("b"), purged, "the sibling's data.sql is left untouched")
		end)
	end)

	helpers.it("is read once by a device that had imported the longer file", function()
		World.with(function(world)
			world.run({ device = "a", steps = { { "type", rows = { row(World.BEFORE, PURGED), row(World.LATER, "keptshared") } } } })
			local imported = world.run({ device = "b" })
			helpers.assert_eq(imported.all_rows, { "keptshared", PURGED })
			local longer = #world.ledger("a")
			world.run({ device = "a", steps = { { "purge" } } })
			helpers.assert_true(#world.ledger("a") < longer, "the purged file is shorter")
			local outcome = world.run({ device = "b", steps = { { "type", rows = { row(World.LATER, "keptown") } } } })
			helpers.assert_eq(outcome.all_rows, { "keptown", "keptshared" })
			helpers.assert_eq(world.holding(PURGED), {}, "files still holding the purged word")
		end)
	end)
end)

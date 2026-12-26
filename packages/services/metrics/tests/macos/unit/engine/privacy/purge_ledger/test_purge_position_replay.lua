--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_position_replay.lua

--- ==============================================================================
--- MODULE: A Purged File Grown Past Its Old Length
--- DESCRIPTION:
--- A position kept in data.sql means nothing once the file is rewritten: every
--- row is read exactly once after the new file outgrows the old one, by this
--- device's rebuilt cache and by a sibling that had imported the old file.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local PURGED, row = World.PURGED, World.row
local LATER_ROWS = { "keptone", "keptthree", "kepttwo" }

--- Types the later rows, one batch each, long enough to outgrow the purged file.
local function grow(world)
	local steps = {}
	for index, text in ipairs(LATER_ROWS) do
		steps[index] = { "type", rows = { row(World.LATER, text) } }
	end
	return world.run({ device = "a", steps = steps })
end

helpers.describe("a rewritten data.sql that grows past its old length", function()
	helpers.it("is replayed with every row exactly once", function()
		World.with(function(world)
			world.run({ steps = { { "type", rows = { row(World.BEFORE, PURGED) } } } })
			local old_length = #world.ledger()
			world.run({ steps = { { "purge" } } })
			helpers.assert_true(#world.ledger() < old_length, "the purged file is shorter")
			grow(world)
			helpers.assert_true(#world.ledger() > old_length, "the file outgrew the old position")
			world.lose_cache()
			helpers.assert_eq(world.run({}).rows, LATER_ROWS)
		end)
	end)

	helpers.it("is imported by a sibling exactly once per row, shorter then longer", function()
		World.with(function(world)
			world.run({ device = "a", steps = { { "type", rows = { row(World.BEFORE, PURGED) } } } })
			world.run({ device = "b" })
			local old_length = #world.ledger("a")
			world.run({ device = "a", steps = { { "purge" } } })
			helpers.assert_true(#world.ledger("a") < old_length, "the purged file is shorter")
			helpers.assert_eq(world.run({ device = "b" }).all_rows, {})
			grow(world)
			helpers.assert_true(#world.ledger("a") > old_length, "the file outgrew the imported position")
			helpers.assert_eq(world.run({ device = "b" }).all_rows, LATER_ROWS)
			helpers.assert_eq(world.run({ device = "b" }).all_rows, LATER_ROWS)
		end)
	end)
end)

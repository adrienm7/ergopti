--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_metrics_off.lua

--- ==============================================================================
--- MODULE: A Purge With The Metrics Off
--- DESCRIPTION:
--- A recorded purge, this device's or a sibling's, erases this device's history
--- file at the next start even with the metrics off, and leaves the positions
--- the cache keeps as they were.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local PURGED, row = World.PURGED, World.row

local function typed(world, device)
	return world.run({ device = device, steps = { { "type",
		rows = { row(World.BEFORE, PURGED), row(World.LATER, "keptstored") } } } })
end

helpers.describe("a start with the metrics off", function()
	helpers.it("erases this device's text for a sibling's purge and keeps its positions", function()
		World.with(function(world)
			local before = typed(world, "a")
			world.run({ device = "b" })
			world.run({ device = "b", steps = { { "purge" } } })
			helpers.assert_true(world.ledger("a"):find(PURGED, 1, true) ~= nil)
			-- What an interrupted atomic write leaves beside its file
			World.append(world.folder("a") .. "data.sql.tmp.left", PURGED)
			local off = world.run({ device = "a", off = true })
			helpers.assert_eq(world.holding(PURGED, world.folder("a")), {}, "files still holding the purged word")
			World.assert_framed(world.ledger("a"))
			helpers.assert_true(#before.positions >= 2, "the positions were read")
			helpers.assert_eq(off.positions, before.positions)
			helpers.assert_eq(world.run({ device = "a" }).rows, { "keptstored" })
		end)
	end)

	for label, failure in pairs({ interrupted = "stop_at_replace", refused = "refuse_replace" }) do
		helpers.it("finishes this device's own " .. label .. " purge", function()
			World.with(function(world)
				typed(world, "a")
				world.run({ [failure] = true, steps = { { "purge" } } })
				helpers.assert_true(world.ledger():find(PURGED, 1, true) ~= nil, "the text is still there")
				world.run({ off = true })
				helpers.assert_eq(world.holding(PURGED), {}, "files still holding the purged word")
				helpers.assert_true(world.ledger():find("keptstored", 1, true) ~= nil, "the later row stays")
				helpers.assert_eq(world.run({}).rows, { "keptstored" })
			end)
		end)
	end

	helpers.it("replaces nothing when there is nothing to erase", function()
		World.with(function(world)
			typed(world, "a")
			local ledger = world.ledger()
			world.run({ off = true })
			helpers.assert_eq(world.ledger(), ledger)
			world.run({ steps = { { "purge" } } })
			helpers.assert_eq(world.run({ off = true }).replacements, 0)
		end)
	end)
end)

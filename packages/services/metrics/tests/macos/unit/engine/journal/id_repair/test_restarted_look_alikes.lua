--- tests/unit/metrics/engine/journal/id_repair/test_restarted_look_alikes.lua

--- ==============================================================================
--- MODULE: Two Batches The Repair Confuses
--- DESCRIPTION:
--- Two different batches must never be taken for one appended twice: the rows of
--- the second one would stay hidden for good.
--- ==============================================================================

local helpers = require("tests.helpers")
local Memory = require("tests.support.metrics.id_restarts_memory")

local typed, batch = Memory.typed, Memory.batch

helpers.describe("two different batches", function()
	helpers.it("are told apart when the rows of one are in another order and sizes make up for it", function()
		local world = Memory.run(Memory.ledger(batch(typed(1, 1, "a" .. ("x"):rep(31)), typed(2, 2, "b")),
			batch(typed(2, 1, "c"), typed(1, 2, "d" .. ("x"):rep(31)))))
		helpers.assert_eq({ world.status, #Memory.shown(world.published or world.source) }, { "done", 4 })
	end)
end)

helpers.describe("a damaged column name after the restart", function()
	helpers.it("is refused as a row nobody can read", function()
		local world = Memory.run(Memory.ledger(batch(typed(1, 1, "a")), batch((typed(1, 2, "b"):gsub("app, ", "ap p, ", 1)))))
		helpers.assert_eq({ world.status, world.reason }, { "failed", "a row could not be read" })
	end)
end)

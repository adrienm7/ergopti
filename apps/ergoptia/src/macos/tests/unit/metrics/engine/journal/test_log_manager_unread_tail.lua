--- tests/unit/metrics/engine/journal/test_log_manager_unread_tail.lua

--- ==============================================================================
--- MODULE: Regression - a journal tail with no usable row must not stop rotation
--- DESCRIPTION:
--- A day whose last journal bytes hold no usable row (only rows set aside under
--- a closed vault, or a line torn by a crash) is read to its end. The rotation
--- owner retires today.log only when the consumed offset equals its size, so the
--- manager must hand it an offset covering those bytes; otherwise the rotation
--- stays pending and every later row is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_manager = require("tests.unit.metrics.engine.journal.manager_fixture")

helpers.describe("day rotation over a tail without usable rows", function()
	helpers.it("counts the bytes it read as consumed", function()
		with_manager(function(manager, world)
			world.turns = { { {}, 30, "eof" }, { {}, 30, "eof" } }
			manager.ingest_once()
			manager.day_rollover()
			helpers.assert_eq(world.offset, 30)
		end)
	end)
end)

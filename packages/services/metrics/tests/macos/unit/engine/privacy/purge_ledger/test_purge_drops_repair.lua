--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_drops_repair.lua

--- ==============================================================================
--- MODULE: A Purge That Finds A Repair Of The Same File
--- DESCRIPTION:
--- Both write data.sql again. A repair that went on beside a purge could put back
--- a copy made before it, with the text the user asked to erase.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.metrics.purge_ledger_ports")

local REPAIR = "metrics.engine.journal.id_repair"

helpers.describe("a purge that starts while the history file is repaired", function()
	helpers.it("drops the repair before anything is cleaned", function()
		helpers.with_stub_scope({ REPAIR }, function()
			Ports.with(function(ledger, world)
				package.loaded[REPAIR] = { cancel = function() world.acts[#world.acts + 1] = "drop the repair" end }
				helpers.assert_eq(ledger.advance(world.writer), "running")
				helpers.assert_eq({ world.count("drop the repair"), world.acts[2], world.acts[3] },
					{ 1, "drop the repair", "clean" })
			end)
		end)
	end)
end)

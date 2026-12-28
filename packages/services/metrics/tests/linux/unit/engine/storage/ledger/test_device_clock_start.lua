--- tests/unit/metrics/engine/storage/ledger/test_device_clock_start.lua

--- ==============================================================================
--- MODULE: The Other Devices' Ledgers On A Clock That Has Just Started
--- DESCRIPTION:
--- "At once" means this very tick, also when the monotonic clock still reads
--- zero: the first scan, the next slice while behind, and the scan a vault that
--- opened asks for.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.mutation.device_world")

--- A device ledger started and exported at the clock's first instant.
local function at_zero(body)
	World.with(nil, function(Ledger, world)
		world.now = 0
		Ledger.reset(world.store, world.on_purge)
		Ledger.start({ device_id = "linux-zero", name = "zero" }, "/metrics")
		Ledger.pump()
		body(Ledger, world)
	end)
end

helpers.describe("device ledger: a clock that has just started", function()
	helpers.it("reads the other devices in the tick after the export, then the next slice in the one after", function()
		at_zero(function(Ledger, world)
			world.import_status = "more"
			Ledger.pump()
			helpers.assert_eq(world.imports, 1)
			Ledger.pump()
			helpers.assert_eq(world.imports, 2)
		end)
	end)

	helpers.it("reads them again in the very tick that follows an opened vault", function()
		at_zero(function(Ledger, world)
			Ledger.pump()
			Ledger.pump()
			helpers.assert_eq(world.imports, 1, "caught up: the next scan waits its interval")
			Ledger.vault_opened()
			Ledger.pump()
			helpers.assert_eq(world.imports, 2)
		end)
	end)
end)

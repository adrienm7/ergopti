--- tests/unit/metrics/engine/storage/test_ledger_import_waiting.lua

--- ==============================================================================
--- MODULE: A First Batch Still Being Written
--- DESCRIPTION:
--- A sync tool may deliver a ledger before its first batch is committed. The
--- importer is ticked by the daemon's loop, which also reads the keyboard, so
--- waiting for the rest must not start its proof over at every tick.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.storage.import_world")
if not World.available then return end

local Digest = require("core.network.engine.openssl_digest")

helpers.describe("A ledger without a complete batch", function()
	it("keeps the one digest it began with while it waits", function()
		local streams = 0
		local world = World.new({ digest_stream = function()
			streams = streams + 1
			return Digest.stream()
		end })
		world.disk.add_device(World.OTHER)
		world.disk.ledger(World.OTHER, World.HEADER)
		for _ = 1, 3 do world.step() end
		helpers.assert_eq(streams, 1)
	end)
end)

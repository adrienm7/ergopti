--- tests/unit/ai/engine/local_servers/test_owner_late_retirement_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Late Retirement
--- DESCRIPTION:
--- A cancellation that found an owner unsettled at its own check reports so,
--- even when that owner retires later in the same call; the retry succeeds.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.discovery_world")





-- =====================================
-- =====================================
-- ======= 1/ Late retirement ==========
-- =====================================
-- =====================================

--- Gives every later request the cancel method `cancel(operation)`; the owner
--- captures it at acquisition.
local function on_cancel(world, cancel)
	world.during_get = function(call)
		call.operation.cancel = cancel
		return call.operation
	end
end

--- Asks a rescan that retires every settled scan and is then refused.
local function retire_settled_scans(Servers)
	local asked = 0
	helpers.assert_eq(Servers.rescan(function() asked = asked + 1; return asked == 1 end), false)
end

--- The first call reports the debt it saw; the retry finds none.
local function refused_then_settled(Servers)
	helpers.assert_eq(Servers.cancel(), false)
	helpers.assert_eq(Servers.cancel(), true)
end

helpers.describe("local server owners that retire after their check", function()
	helpers.it("still count a completed scan", function()
		World.run(function(Servers, world)
			on_cancel(world, function(operation)
				world.scans[1].operation.settled = true
				retire_settled_scans(Servers)
				operation.settled = true
			end)
			World.probe(Servers, world)
			world.scans[1].operation.settled = false
			refused_then_settled(Servers)
		end)
	end)

	helpers.it("still count a scan that had not delivered", function()
		World.run(function(Servers, world)
			on_cancel(world, function(operation)
				world.scanned()
				operation.settled = true
			end)
			World.probe(Servers, world)
			helpers.assert_eq(Servers.rescan(World.yes), true)
			world.scans[2].operation.settled = true
			-- Joins the undelivered scan and retires its settled process
			helpers.assert_eq(Servers.rescan(World.yes), true)
			helpers.assert_eq(#world.scans, 2)
			refused_then_settled(Servers)
		end)
	end)

	helpers.it("still count a request settled by a later cancellation", function()
		World.run(function(Servers, world)
			local first
			on_cancel(world, function(operation)
				-- Whichever request is cancelled second closes both
				if not first then first = operation; return end
				first.settled = true
				first.observer()
				operation.settled = true
			end)
			helpers.assert_eq(Servers.rescan(World.yes), true)
			world.scanned()
			world.pump()
			helpers.assert_eq(#world.calls, 2)
			refused_then_settled(Servers)
		end)
	end)
end)

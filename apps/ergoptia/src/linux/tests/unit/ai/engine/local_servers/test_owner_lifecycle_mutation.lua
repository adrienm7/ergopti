--- tests/unit/ai/engine/local_servers/test_owner_lifecycle_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Owner Lifecycle
--- DESCRIPTION:
--- Cancellation and shutdown met in the middle of a scan, a sweep or a native
--- settlement: nothing retired is consulted again and nothing new is started.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.discovery_world")
local Steps = require("tests.support.ai.local_owner_steps")

local ALPHA_ONLY = { beta = { running = false } }





-- =====================================
-- =====================================
-- ======= 1/ Retired requests =========
-- =====================================
-- =====================================

--- Counts the settlement reads of the next probe's native owner.
local function counted_probe(world)
	local reads = { count = 0 }
	world.during_get = function(call)
		function call.operation:is_settled() reads.count = reads.count + 1; return self.settled end
		reads.operation = call.operation
		return call.operation
	end
	return reads
end

helpers.describe("local server retired requests", function()
	helpers.it("ignore a repeated settlement notification", function()
		World.run(function(Servers, world)
			local reads = counted_probe(world)
			local call = World.probe(Servers, world)
			call.finish(World.models("m"))
			local before = reads.count
			call.operation.observer()
			helpers.assert_eq(reads.count, before)
		end)
	end)

	helpers.it("never consult a settlement method that was replaced", function()
		World.run(function(Servers, world)
			local reads = counted_probe(world)
			World.probe(Servers, world)
			local before = reads.count
			reads.operation.is_settled = function() return true end
			helpers.assert_eq(Servers.cancel(), false)
			helpers.assert_eq(reads.count, before)
		end)
	end)

	for _, step in ipairs({ { "cancel", "Local server cancellation raised an error" },
		{ "pause", "Local server pause cancellation raised an error" } }) do
		helpers.it("report a native owner that breaks during " .. step[1], function()
			World.run(function(Servers, world)
				local call = World.probe(Servers, world)
				local operation = call.operation
				operation.is_settled = nil
				setmetatable(operation, { __index = function() error("handle lost") end })
				helpers.assert_eq(Servers[step[1]](), false)
				helpers.assert_eq(world.logged("error", step[2]), 1)
				helpers.assert_eq(Servers[step[1]](), false)
				helpers.assert_eq(world.logged("error", step[2]), 2, "the owner stays usable")
			end)
		end)
	end

	helpers.it("report a native owner that breaks in its settlement callback", function()
		World.run(function(Servers, world)
			local operation = World.probe(Servers, world).operation
			operation.is_settled = nil
			setmetatable(operation, { __index = function() error("handle lost") end })
			operation.observer()
			helpers.assert_eq(world.logged("error", "Local discovery settlement callback raised an error."), 1)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Scans ====================
-- =====================================
-- =====================================

helpers.describe("local server cancelled scans", function()
	helpers.it("never probe for a scan that settled before delivering", function()
		World.run(function(Servers, world)
			local answers = {}
			local function done(changed) answers[#answers + 1] = changed end
			helpers.assert_eq(Servers.rescan(World.yes, done), true)
			world.scans[1].operation.settled = true
			helpers.assert_eq(Servers.rescan(World.yes, done), true)
			helpers.assert_eq(#world.scans, 1, "the second rescan joins the first")
			helpers.assert_eq(Servers.cancel(), false)
			world.scanned()
			world.pump()
			helpers.assert_eq(#world.calls, 0)
			helpers.assert_eq(answers, { false, false })
		end)
	end)

	helpers.it("cancel the owner of a scan cancelled by its own answer", function()
		World.run(function(Servers, world)
			local scan_owner
			world.during_scan = function(scan)
				world.scanned(Steps.STOPPED)
				scan.operation.settled = false
				scan_owner = scan.operation
				return scan.operation
			end
			Servers.rescan(World.yes, function() Servers.cancel() end)
			helpers.assert_eq(scan_owner.cancels, 1)
		end)
	end)

	helpers.it("cancel no owner that retired during the cancellation", function()
		World.run(function(Servers, world)
			local operations, cancels = {}, 0
			-- The owner captures the cancel method at construction
			world.during_scan = function(scan)
				local operation = scan.operation
				operations[#operations + 1] = operation
				local index = #operations
				function operation:cancel()
					cancels = cancels + 1
					operations[3 - index].settled = true
					-- A rescan retires the settled scans, then is refused
					local asked = 0
					Servers.rescan(function() asked = asked + 1; return asked == 1 end)
					return false
				end
				return operation
			end
			helpers.assert_eq(Servers.rescan(World.yes), true)
			world.scanned()
			operations[1].settled = false
			helpers.assert_eq(Servers.rescan(World.yes), true)
			helpers.assert_eq(#operations, 2)
			Servers.cancel()
			helpers.assert_eq(cancels, 1)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Shutdown =================
-- =====================================
-- =====================================

--- Runs `inside` while a cancellation is cancelling the request in flight.
local function during_cancellation(Servers, world, inside)
	-- The owner captures the cancel method at acquisition
	world.during_get = function(call)
		function call.operation:cancel() inside(); return false end
		return call.operation
	end
	World.probe(Servers, world)
	helpers.assert_eq(Servers.cancel(), false)
end

helpers.describe("local server shutdown", function()
	helpers.it("asks no admission once closed", function()
		World.run(function(Servers)
			helpers.assert_eq(Servers.shutdown(), true)
			local asked = 0
			helpers.assert_eq(Servers.rescan(function() asked = asked + 1; return true end), false)
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("sweeps nothing for a scan it could not cancel", function()
		World.run(function(Servers, world)
			local answers = {}
			during_cancellation(Servers, world, function()
				Servers.rescan(World.yes, function(changed) answers[#answers + 1] = changed end)
				helpers.assert_eq(Servers.shutdown(), false)
			end)
			world.scanned(ALPHA_ONLY)
			helpers.assert_eq(#world.deferred, 0, "no work reaches the loop after shutdown")
			helpers.assert_eq(answers, { false })
		end)
	end)

	helpers.it("refuses the rescan it arrived in the middle of", function()
		World.run(function(Servers, world)
			local accepted
			during_cancellation(Servers, world, function()
				world.during_scan = function(scan)
					Servers.shutdown()
					return scan.operation
				end
				accepted = Servers.rescan(World.yes)
			end)
			helpers.assert_eq(accepted, false)
		end)
	end)

	helpers.it("sweeps around a configured row removed during the sweep", function()
		World.run(function(Servers, world)
			world.entries = { Steps.configured() }
			helpers.assert_eq(Servers.rescan(World.yes), true)
			local reads = 0
			world.during_capture = function()
				reads = reads + 1
				-- The third read is the first target's, after the view was built
				if reads == 3 then world.entries = {} end
			end
			world.scanned()
			world.during_capture = nil
			world.pump()
			helpers.assert_eq(#world.calls, 2)
			helpers.assert_eq(Servers.order(), { "alpha", "beta" })
		end)
	end)
end)

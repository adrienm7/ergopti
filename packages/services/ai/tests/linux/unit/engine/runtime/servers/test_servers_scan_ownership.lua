--- tests/unit/ai/engine/runtime/servers/test_servers_scan_ownership.lua

--- ==============================================================================
--- MODULE: Local Server Scan Ownership Tests
--- DESCRIPTION:
--- Proves when a port scan counts, answers its callers, stays owned or is
--- acknowledged as closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.discovery_world")
local run = World.run
local yes = World.yes

helpers.describe("Local server scan ownership", function()
	helpers.it("a missing owned scanner refuses the rescan", function()
		run(function(Servers, world)
			world.ports.scan_owned = nil
			helpers.assert_eq(Servers.rescan(yes), false)
			helpers.assert_eq(world.logged("error", "port scanning is unavailable"), 1)
			helpers.assert_eq(Servers.is_sweeping(), false)
		end)
	end)

	helpers.it("an uncertain scan is refused and blocks every later acknowledgement", function()
		local builds = { function() error("constructor") end, function() return nil end,
			function(scan) scan.operation.cancel = nil; return scan.operation end,
			function(scan) scan.operation.is_settled = nil; return scan.operation end }
		for index, build in ipairs(builds) do
			run(function(Servers, world)
				world.during_scan = build
				helpers.assert_eq(Servers.rescan(yes), false, "case " .. index)
				helpers.assert_eq(world.logged("error", "port scan could not start"), 1)
				world.during_scan = nil
				helpers.assert_eq(Servers.rescan(yes), false, "nobody waits for a scan that may never answer")
				helpers.assert_eq(Servers.cancel(), false)
				helpers.assert_eq(Servers.rescan(yes), false, "case " .. index)
				helpers.assert_eq(#world.scans, 1)
			end)
		end
	end)

	helpers.it("a scan that failed cleanly answers its callers and lets the next one run", function()
		run(function(Servers, world)
			local done = {}
			world.during_scan = function(scan) scan.operation.failed, scan.operation.settled = true, true; return scan.operation end
			helpers.assert_eq(Servers.rescan(yes, function(changed) done[#done + 1] = changed end), false)
			helpers.assert_eq(done, { false })
			helpers.assert_eq(world.scans[1].admission(), false, "a failed scan reads nothing more")
			helpers.assert_eq(world.logged("error", "port scan could not start"), 1)
			helpers.assert_eq(Servers.is_sweeping(), false)
			world.during_scan = nil
			helpers.assert_eq(Servers.rescan(yes), true)
			helpers.assert_eq(#world.scans, 2)
			world.scans[2].operation.failed = true
			helpers.assert_eq(Servers.rescan(yes), false, "its failure is known but its children still close")
			world.scans[2].operation.settled = true
			helpers.assert_eq(Servers.rescan(yes), true)
			helpers.assert_eq(#world.scans, 3)
		end)
	end)
end)

helpers.describe("Local server scan ownership (2)", function()
	helpers.it("a cancelled scan is asked to stop, answers false and publishes nothing", function()
		run(function(Servers, world)
			local done = {}
			Servers.rescan(yes, function(changed) done[#done + 1] = changed end)
			local scan = world.scans[1]
			helpers.assert_eq(Servers.cancel(), false)
			helpers.assert_eq(scan.operation.cancels, 1)
			helpers.assert_eq(scan.admission(), false)
			helpers.assert_eq(done, {})
			helpers.assert_eq(Servers.rescan(yes), false, "the cancelled scan still closes")
			scan.on_done({ alpha = { running = true } })
			helpers.assert_eq(done, { false })
			helpers.assert_nil(Servers.port_scan("alpha"), "its reading is dropped")
			scan.on_done({ alpha = { running = true } })
			helpers.assert_eq(done, { false }, "one answer")
			scan.operation.settled = true
			helpers.assert_eq(Servers.cancel(), true)
			helpers.assert_eq(done, { false })
			helpers.assert_eq(Servers.rescan(yes), true)
		end)
		run(function(Servers, world)
			local done = {}
			Servers.rescan(yes, function(changed) done[#done + 1] = changed end)
			world.scans[1].operation.settled = true
			helpers.assert_eq(Servers.cancel(), true, "a scan already closed is retired at once")
			helpers.assert_eq(done, { false })
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("a cancel inside the scan's constructor stops the scan it returns", function()
		run(function(Servers, world)
			local during
			world.during_scan = function(scan) during = Servers.cancel(); return scan.operation end
			helpers.assert_eq(Servers.rescan(yes), false)
			helpers.assert_eq(during, false)
			helpers.assert_eq(world.scans[1].operation.cancels, 1)
			world.scans[1].operation.settled = true
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)

	helpers.it("probes queued by a caller the cancellation answered keep it unacknowledged", function()
		run(function(Servers, world)
			local again
			Servers.rescan(yes, function()
				world.during_scan = function(scan) world.scanned(); return scan.operation end
				again = Servers.rescan(yes)
			end)
			world.scans[1].operation.settled = true
			helpers.assert_eq(Servers.cancel(), false)
			helpers.assert_eq(again, true)
			helpers.assert_eq(#world.deferred, 2)
			helpers.assert_eq(Servers.cancel(), true)
			world.pump()
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("a scan whose close raises or answers no boolean stays owned", function()
		for _, observe in ipairs({ function() error("lost") end, function() return 1 end }) do
			run(function(Servers, world)
				world.during_scan = function(scan) scan.operation.is_settled = observe; return scan.operation end
				Servers.rescan(yes)
				world.scans[1].on_done({ alpha = { running = false }, beta = { running = false } })
				helpers.assert_eq(Servers.is_sweeping(), false)
				helpers.assert_eq(Servers.cancel(), false)
			end)
		end
	end)
end)

helpers.describe("Local server scan ownership (3)", function()
	helpers.it("a source lost during the scan probes nothing and answers its callers", function()
		run(function(Servers, world)
			local done = {}
			Servers.rescan(yes, function(changed) done[#done + 1] = changed end)
			world.source = nil
			world.scanned()
			world.pump()
			helpers.assert_eq(#world.calls, 0)
			helpers.assert_eq(done, { false })
			helpers.assert_eq(world.logged("warn", "not admitted after its port scan"), 1)
		end)
	end)

	helpers.it("a raising caller is reported and the others are still told", function()
		run(function(Servers, world)
			local told = 0
			Servers.rescan(yes, function() error("page closed") end)
			Servers.rescan(yes, function() told = told + 1 end)
			world.scanned({ alpha = { running = false }, beta = { running = false } })
			helpers.assert_eq(told, 1)
			helpers.assert_eq(world.logged("error", "rescan callback raised"), 1)
			helpers.assert_eq(Servers.cancel(), true)
		end)
	end)

	helpers.it("a second cancel or a pause inside a cancellation is refused", function()
		run(function(Servers, world)
			local nested = {}
			world.during_scan = function(scan)
				scan.operation.cancel = function()
					nested[#nested + 1] = Servers.cancel()
					nested[#nested + 1] = Servers.pause()
					return true
				end
				return scan.operation
			end
			Servers.rescan(yes)
			Servers.cancel()
			helpers.assert_eq(nested, { false, false })
			helpers.assert_eq(Servers.is_paused(), false)
			nested = {}
			world.scans[1].operation.cancel = nil
			Servers.pause()
			helpers.assert_eq(nested, { false, false })
			helpers.assert_eq(Servers.is_paused(), true)
		end)
	end)
end)

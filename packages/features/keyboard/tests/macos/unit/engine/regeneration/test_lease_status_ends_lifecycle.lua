--- tests/unit/keyboard/engine/regeneration/test_lease_status_ends_lifecycle.lua

--- ==============================================================================
--- MODULE: A Lease Status Query That Ends The Lifecycle
--- DESCRIPTION:
--- A regeneration and a settled layout both read the lease status after they proved
--- the lifecycle. When the bridge ends inside that query, what they do next must
--- not find a layout change, an event or a guardian wait of the ended lifecycle.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")

--- Answers a stop as the controller does when no lease is left: at once, and
--- without announcing a phase that did not change.
local function stop_without_lease(_, on_done)
	if on_done then on_done(true, "stopped") end
	return true
end
--- Loads a bridge that has not started yet.
local function fresh_bridge()
	package.loaded["keyboard.engine"] = nil
	return require("keyboard.engine")
end

--- Starts a bridge.
--- @return boolean started
local function start(remap) return remap.init({ expand_path = function(path) return path end }) end

--- Runs one action inside the next lease status query only.
--- @param ports table Doubles of the scenario.
--- @param action function Runs once, before the status is read.
local function during_next_status(ports, action)
	local healthy = ports.lease.status
	ports.lease.status = function(...)
		ports.lease.status = healthy
		action()
		return healthy(...)
	end
end

helpers.describe("a regeneration whose status query ends the bridge", function()
	for _, case in ipairs({
		{ "a quit", function(remap) return remap.revoke("quit") end },
		{ "a teardown", function(remap) return remap.teardown_local() end },
	}) do
		local label, finish = case[1], case[2]
		helpers.it("finds no layout change to wait for after " .. label, function()
			Fixture.with_remap({ initial_phase = "idle" }, function(remap, calls, ports)
				ports.lease.stop = stop_without_lease
				calls.change_layout("layout-b")
				during_next_status(ports, function() helpers.assert_eq(finish(remap), true) end)
				local on_done, answers = Fixture.recorder()
				helpers.assert_eq(remap.regenerate(on_done), false)
				Fixture.assert_answered(answers, false, "layout-refresh-exhausted")
			end)
		end)
	end

	helpers.it("counts no layout event for a wake that quit", function()
		Fixture.with_remap({ initial_phase = "idle" }, function(_, _, ports)
			local remap = fresh_bridge()
			local caffeinate, on_event = package.loaded["hs.caffeinate.watcher"], nil
			caffeinate.new = function(callback)
				on_event = callback
				return { start = function(self) return self end, stop = function() return true end }
			end
			helpers.assert_eq(start(remap), true)
			ports.lease.refresh_liveness = function() return remap.revoke("quit") end
			during_next_status(ports, function() on_event(caffeinate.systemDidWake) end)
			local on_done, answers = Fixture.recorder()
			helpers.assert_eq(remap.regenerate(on_done), false)
			Fixture.assert_answered(answers, false, "shutdown-in-progress")
		end)
	end)
end)

helpers.describe("a settled layout whose status query ends the bridge", function()
	helpers.it("is not announced as waiting for the lease", function()
		Fixture.with_remap({ defer_disable_stop = true }, function(remap, calls, ports)
			calls.change_layout("layout-b")
			during_next_status(ports, function() helpers.assert_eq(remap.revoke("quit"), true) end)
			helpers.assert_eq(Fixture.layout_timers(calls)[1]:fire(), true)
			helpers.assert_eq(calls.phase, "stopping")
			helpers.assert_eq(calls.log_count("info", "layout refresh until the exact lease settles"), 0)
		end)
	end)
end)

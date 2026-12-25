--- tests/unit/platform/focus/atspi/watch/test_worker_refresh.lua

--- ==============================================================================
--- MODULE: Resident Focus Worker Refresh Tests
--- DESCRIPTION:
--- When the worker reads the field again: a heartbeat that comes before the
--- pending read, a read asked for inside another, a role that changed without an
--- event, a caret of another object, and the faults that must end the loop.
--- ==============================================================================

local helpers = require("tests.helpers")
local Process = require("tests.support.platform.atspi_watch.worker")
local Timings = require("core.timing.engine.timings")

local INTERVAL_MS = Timings.ms("tooltip", "caret_follow_min_interval_ms")
local LEASE_MS = Timings.ms("privacy", "atspi_probe_timeout_ms")
local BEAT = Process.HEARTBEAT_MS
local START = 1000
local FOCUSED, NAMED, MOVED = "object:state-changed:focused", "object:property-change:accessible-name",
	"object:text-caret-moved"

--- Runs a script in a started worker whose first caret was read.
--- @param completed boolean What the run must answer.
--- @param script function fn(world, frames_before)
local function during_run(completed, script)
	local world = Process.new()
	helpers.assert_eq(world.run(function()
		world.advance(0)
		script(world, #world.frames)
		helpers.assert_eq(world.loop.quits, completed and 0 or 1)
	end), completed)
	helpers.assert_eq(world.owed(), {})
end

--- Lets the clock pass the next heartbeat with the loop still busy.
local function busy_until_heartbeat(world)
	world.now = START + BEAT
end

helpers.describe("resident focus worker: a read that waits", function()
	helpers.it("answers at the heartbeat a change that is still waiting then", function()
		during_run(true, function(world, before)
			world.event(FOCUSED, world.desktop.field)
			busy_until_heartbeat(world)
			world.advance(0)
			helpers.assert_eq(world.kinds(before), { "unknown", "snapshot", "snapshot", "caret" },
				"the heartbeat answers, then the read it had asked for")
			world.advance(BEAT)
			helpers.assert_eq(world.last().kind, "heartbeat", "nothing waits any more")
		end)
	end)

	helpers.it("waits for the next heartbeat with a read that fell due inside another", function()
		during_run(true, function(world, before)
			world.during_check = function()
				world.event(NAMED, world.desktop.window)
				world.advance(0)
			end
			world.request("R1\n")
			world.advance(BEAT)
			helpers.assert_eq(world.kinds(before), { "title", "snapshot", "snapshot" }, "asked again at the heartbeat")
			world.advance(BEAT)
			helpers.assert_eq(world.last().kind, "heartbeat")
		end)
	end)

	helpers.it("looks for the new field when a heartbeat's read finds the old one gone", function()
		during_run(true, function(world, before)
			world.during_check = function()
				world.event(NAMED, world.desktop.window)
				world.advance(0)
			end
			world.request("R1\n")
			world.desktop.focused = { role = 40, path = "/field/two" }
			world.advance(BEAT)
			helpers.assert_eq(world.kinds(before), { "title", "snapshot", "unknown", "snapshot" })
			helpers.assert_eq(world.last().path, "/field/two")
		end)
	end)

	helpers.it("counts the lease of a field from the scan that found it", function()
		during_run(true, function(world)
			world.advance(LEASE_MS - 10)
			world.desktop.focused = nil
			world.event(FOCUSED, world.desktop.field)
			world.event(MOVED, world.desktop.field)
			world.advance(2)
			world.desktop.focused = { role = 40, path = "/field/two" }
			world.event(FOCUSED, world.desktop.focused)
			world.advance(8)
			helpers.assert_eq({ world.last().kind, world.now }, { "heartbeat", START + LEASE_MS })
			helpers.assert_eq(#world.role_reads, 1, "a role read eight milliseconds ago is not asked again")
		end)
	end)

	helpers.it("withdraws the field when the window's new name cannot be read", function()
		during_run(true, function(world, before)
			world.desktop.window.name = nil
			world.event(NAMED, world.desktop.window)
			world.advance(0)
			helpers.assert_eq(world.kinds(before)[1], "unknown")
			helpers.assert_eq(world.kinds(before)[2], "snapshot")
		end)
	end)
end)

helpers.describe("resident focus worker: a caret move", function()
	helpers.it("answers the changed role before the caret of its field", function()
		during_run(true, function(world, before)
			world.advance(INTERVAL_MS)
			world.desktop.field.role = 40
			world.event(MOVED, world.desktop.field)
			world.advance(INTERVAL_MS)
			helpers.assert_eq(world.kinds(before), { "unknown", "snapshot", "caret" })
			helpers.assert_eq(world.frames[before + 2].role, 40)
		end)
	end)

	helpers.it("reads the caret again when a focus event and a changed role came together", function()
		during_run(true, function(world, before)
			world.advance(INTERVAL_MS)
			world.desktop.field.role = 40
			world.event(MOVED, world.desktop.field)
			world.event(FOCUSED, world.desktop.field)
			world.advance(INTERVAL_MS)
			helpers.assert_eq(world.kinds(before), { "unknown", "unknown", "snapshot", "caret" })
		end)
	end)

	helpers.it("waits the last millisecond of the interval", function()
		during_run(true, function(world)
			world.advance(INTERVAL_MS - 1)
			world.event(MOVED, world.desktop.field)
			world.advance(0)
			helpers.assert_eq(#world.caret_reads, 1)
			world.advance(1)
			helpers.assert_eq(world.caret_reads[2], START + INTERVAL_MS)
		end)
	end)

	helpers.it("reads nothing for a move in another object", function()
		during_run(true, function(world, before)
			world.event(MOVED, { role = 61, path = "/field/other" })
			world.advance(INTERVAL_MS * 2)
			helpers.assert_eq(#world.caret_reads, 1)
			helpers.assert_eq(world.kinds(before), {})
		end)
	end)
end)

helpers.describe("resident focus worker: a fault while it runs", function()
	helpers.it("ends the loop when a read fails", function()
		during_run(false, function(world)
			world.desktop.focused = nil
			world.scan_error = "injected scan failure"
			world.event(FOCUSED, world.desktop.field)
			world.advance(0)
		end)
	end)

	helpers.it("ends the loop when a read cannot be scheduled", function()
		during_run(false, function(world)
			world.answers.g_idle_add = 0
			world.event(FOCUSED, world.desktop.field)
		end)
	end)

	helpers.it("ends the loop on an empty request, not on a request pipe nobody writes to", function()
		during_run(true, function(world, before)
			world.request("")
			helpers.assert_eq(world.kinds(before), {})
		end)
		during_run(false, function(world) world.request("\n") end)
	end)
end)

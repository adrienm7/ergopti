--- tests/unit/platform/focus/atspi/watch/test_worker_caret.lua

--- ==============================================================================
--- MODULE: Resident Focus Worker Caret Tests
--- DESCRIPTION:
--- When the worker reads the focused field's caret: once with a new receipt, once
--- per interval while it moves, and always the last move of a burst.
--- ==============================================================================

local helpers = require("tests.helpers")
local Process = require("tests.support.platform.atspi_watch.worker")
local INTERVAL_MS = require("core.timing.engine.timings").ms("tooltip", "caret_follow_min_interval_ms")

local MOVED, FOCUSED = "object:text-caret-moved", "object:state-changed:focused"
local START = 1000

--- Runs a script in a started worker whose first caret was read.
local function during_run(script)
	local world = Process.new()
	helpers.assert_eq(world.run(function()
		world.advance(0)
		script(world, #world.frames)
		helpers.assert_eq(world.loop.quits, 0)
	end), true)
	helpers.assert_eq(world.owed(), {})
	return world
end

--- Moves the focused field's caret after a delay.
local function move_after(world, elapsed)
	world.advance(elapsed)
	world.event(MOVED, world.desktop.focused)
end

helpers.describe("resident focus worker: the caret", function()
	helpers.it("sends the caret of the field it just found, without waiting for a key", function()
		local world = Process.new()
		world.run()
		helpers.assert_eq(world.caret_reads, {}, "never read inside the first answer itself")
		world = during_run(function() end)
		helpers.assert_eq(world.kinds(), { "unknown", "ready", "snapshot", "caret" })
		local caret = world.last()
		helpers.assert_eq({ caret.x, caret.y, caret.w, caret.h }, { 10, 20, 0, 14 })
		helpers.assert_nil(caret.role, "a caret frame carries geometry only")
		helpers.assert_nil(caret.path)
	end)

	helpers.it("sends nothing for a field without a readable caret", function()
		during_run(function(world, before)
			world.desktop.field.caret = nil
			move_after(world, INTERVAL_MS)
			world.advance(0)
			helpers.assert_eq(#world.caret_reads, 2)
			helpers.assert_eq(world.kinds(before), {})
		end)
	end)

	helpers.it("reads a first move at once and a burst once per interval, last move included", function()
		during_run(function(world)
			world.caret_reads = {}
			move_after(world, INTERVAL_MS)
			world.advance(0)
			helpers.assert_eq(world.caret_reads, { START + INTERVAL_MS }, "an interval after the last read: read now")
			for _ = 1, 3 do move_after(world, 1) end
			world.advance(INTERVAL_MS - 4)
			helpers.assert_eq(#world.caret_reads, 1, "the burst waits for the interval")
			world.advance(1)
			helpers.assert_eq(world.caret_reads[2], START + INTERVAL_MS * 2, "read once, when the interval ends")
			move_after(world, 1)
			world.advance(INTERVAL_MS * 3)
			helpers.assert_eq(world.caret_reads, { START + INTERVAL_MS, START + INTERVAL_MS * 2, START + INTERVAL_MS * 3 },
				"the interval counts from the delayed read, and a still caret is not read again")
		end)
	end)

	helpers.it("waits whole milliseconds on a clock that has fractions", function()
		during_run(function(world)
			world.caret_reads = {}
			move_after(world, 0.5)
			world.advance(INTERVAL_MS - 0.5)
			helpers.assert_eq(world.caret_reads, {}, "never sooner than the interval")
			world.advance(0.5)
			helpers.assert_eq(#world.caret_reads, 1)
		end)
	end)
end)

helpers.describe("resident focus worker: the caret of the right field", function()
	helpers.it("answers the focus before the caret of a move that came with it", function()
		during_run(function(world, before)
			world.advance(INTERVAL_MS)
			world.event(FOCUSED, world.desktop.field)
			world.event(MOVED, world.desktop.field)
			world.advance(0)
			helpers.assert_eq(world.kinds(before), { "unknown", "snapshot", "caret" },
				"a caret before its field's answer belongs to no field")
		end)
	end)

	helpers.it("reads the caret again with each new receipt, not with a mere confirmation", function()
		during_run(function(world)
			world.request("R1\n")
			world.advance(INTERVAL_MS * 2)
			helpers.assert_eq(#world.caret_reads, 1, "the same field confirmed: its caret did not move")
			world.event(FOCUSED, world.desktop.field)
			world.advance(INTERVAL_MS * 2)
			helpers.assert_eq(#world.caret_reads, 2, "the daemon dropped the caret with the focus event")
			world.desktop.focused = { role = 61, path = "/field/two", caret = { x = 1, y = 2, w = 0, h = 3 } }
			world.request("R2\n")
			world.advance(INTERVAL_MS * 2)
			helpers.assert_eq(#world.caret_reads, 3, "another field found without an event")
			helpers.assert_eq(world.last().x, 1)
		end)
	end)

	helpers.it("reads no caret of a field that is gone when its turn comes", function()
		during_run(function(world)
			world.caret_reads = {}
			world.event(MOVED, world.desktop.field)
			world.desktop.focused = nil
			world.event("window:activate", {})
			world.advance(INTERVAL_MS * 2)
			helpers.assert_eq(world.caret_reads, {})
		end)
	end)

	helpers.it("reads no caret while an answer is being made", function()
		during_run(function(world)
			world.caret_reads = {}
			world.advance(INTERVAL_MS)
			world.during_check = function()
				world.event(MOVED, world.desktop.field)
				world.advance(0)
				helpers.assert_eq({ #world.caret_reads, #world.role_reads }, { 0, 1 })
			end
			world.request("R1\n")
			helpers.assert_true(world.during_check == nil, "the check ran")
		end)
	end)

	helpers.it("ends the loop when the caret cannot be told or asked for", function()
		for name, fault in pairs({
			write = function(world) world.write_result = 0 end,
			timer = function(world) world.answers.g_timeout_add = 0 end,
			idle = function(world) world.answers.g_idle_add = 0; world.advance(INTERVAL_MS) end,
		}) do
			local world = Process.new()
			helpers.assert_eq(world.run(function()
				world.advance(0)
				fault(world)
				world.event(MOVED, world.desktop.field)
				world.advance(INTERVAL_MS)
				helpers.assert_eq(world.loop.quits, 1, name)
			end), false, name)
			helpers.assert_eq(world.owed(), {}, name)
		end
	end)
end)

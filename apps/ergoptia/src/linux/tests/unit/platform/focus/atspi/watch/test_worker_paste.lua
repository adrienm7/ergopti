--- tests/unit/platform/focus/atspi/watch/test_worker_paste.lua

--- ==============================================================================
--- MODULE: Resident Focus Worker Paste Tests
--- DESCRIPTION:
--- How the worker hears of a paste and tells that the field took it, beside the
--- focus requests that come by the same pipe.
--- ==============================================================================

local helpers = require("tests.helpers")
local Process = require("tests.support.platform.atspi_watch.worker")

local MOVED, FOCUSED = "object:text-caret-moved", "object:state-changed:focused"

--- Runs a script in a started worker whose field has its caret at an offset.
local function during_run(offset, script)
	local world = Process.new()
	world.desktop.field.offset = offset
	helpers.assert_eq(world.run(function()
		world.advance(0)
		script(world, #world.frames)
		helpers.assert_eq(world.loop.quits, 0)
	end), true)
	helpers.assert_eq(world.owed(), {})
end

--- The numbers of the pastes reported since a frame.
local function reported(world, before)
	local numbers = {}
	for index = before + 1, #world.frames do
		if world.frames[index].kind == "pasted" then numbers[#numbers + 1] = world.frames[index].paste end
	end
	return numbers
end

helpers.describe("resident focus worker: a paste", function()
	helpers.it("is reported by its number once the caret passed it, and asks nothing of the focus", function()
		during_run(10, function(world, before)
			world.request("P12:30\n")
			world.advance(0)
			helpers.assert_eq({ world.kinds(before), world.checks, world.offset_reads }, { {}, 0, 1 })
			world.event(MOVED, world.desktop.field, 39)
			helpers.assert_eq(reported(world, before), {})
			world.event(MOVED, world.desktop.field, 40)
			helpers.assert_eq(reported(world, before), { 12 })
			helpers.assert_eq(world.last().request, 0, "it answers no request")
		end)
	end)

	helpers.it("is not taken by another object's caret", function()
		during_run(10, function(world, before)
			world.request("P1:3\n")
			world.event(MOVED, { role = 61, path = "/field/other" }, 90)
			helpers.assert_eq(reported(world, before), {})
		end)
	end)

	helpers.it("counts from the caret the field has when the focus comes back", function()
		during_run(10, function(world, before)
			world.request("P1:3\n")
			world.desktop.field.offset = 20
			world.event(FOCUSED, world.desktop.field)
			world.advance(0)
			helpers.assert_eq(world.offset_reads, 2)
			world.event(MOVED, world.desktop.field, 22)
			helpers.assert_eq(reported(world, before), {}, "the offset of before the change no longer counts")
			world.event(MOVED, world.desktop.field, 23)
			helpers.assert_eq(reported(world, before), { 1 })
		end)
	end)

	helpers.it("comes between two requests without disturbing them", function()
		during_run(10, function(world, before)
			world.request("R1\nP1:3\nS2\n")
			helpers.assert_eq(world.last().request, 2)
			helpers.assert_eq(world.kinds(before), { "snapshot" })
			helpers.assert_eq(world.selection_reads, 1)
			world.event(MOVED, world.desktop.field, 13)
			helpers.assert_eq(reported(world, before), { 1 })
		end)
	end)

	helpers.it("announced in another shape ends the worker", function()
		for _, line in ipairs({ "P1\n", "P1:\n", "P:3\n", "P1:3 \n", " P1:3\n", "P1:-3\n" }) do
			local world = Process.new()
			helpers.assert_eq(world.run(function()
				world.advance(0)
				world.request(line)
				helpers.assert_eq(world.loop.quits, 1, line)
			end), false, line)
		end
	end)
end)

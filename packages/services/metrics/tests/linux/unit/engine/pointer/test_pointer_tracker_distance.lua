--- tests/unit/metrics/engine/pointer/test_pointer_tracker_distance.lua

--- ==============================================================================
--- MODULE: Pointer Distance Bookkeeping
--- DESCRIPTION:
--- The distance is the cursor's travel between reads, at most one read per 60 Hz
--- frame. A refused read, a focus change and a pause never draw a line across
--- what was not watched, and a remainder never moves to another database.
--- ==============================================================================

local helpers = require("tests.helpers")
local InputEvent = require("platform.input.event")
local PointerMetrics = require("metrics.engine.pointer_metrics")

--- A tracker over a cursor and a clock the case moves.
local function tracked()
	local world = { x = 0, y = 0, now = 1000, reads = 0 }
	local tracker = PointerMetrics.new()
	tracker.bind_position(function()
		world.reads = world.reads + 1
		return world.x, world.y
	end, function() return world.now end)
	--- One movement report on an axis, then the frame closing it.
	function world.frame(value, code)
		tracker.observe("motion", code or InputEvent.REL_X, value or 1)
		return tracker.observe("frame", InputEvent.SYN_REPORT, 0)
	end
	--- Moves the cursor to x a while later and reports it.
	function world.to(x, y)
		world.now, world.x, world.y = world.now + 100, x, y or 0
		return world.frame()
	end
	return tracker, world
end

helpers.describe("pointer distance: the reads", function()
	helpers.it("pointer-reads: the first read only seeds, then each travel counts to the pixel", function()
		local _, world = tracked()
		helpers.assert_nil(world.to(10))
		helpers.assert_eq(world.to(11), { clicks = 0, scrolls = 0, distance = 1 })
		helpers.assert_eq(world.to(14, 4).distance, 5)
	end)

	helpers.it("pointer-reads: at most one read per 16 ms of movement", function()
		local _, world = tracked()
		world.to(10)
		world.x, world.now = 20, world.now + 15
		helpers.assert_nil(world.frame())
		helpers.assert_eq(world.reads, 1)
		world.now = world.now + 1
		helpers.assert_eq(world.frame().distance, 10)
		world.x = 30
		helpers.assert_nil(world.frame(), "a read starts the next 16 ms")
	end)

	helpers.it("pointer-reads: a refused read draws no line across the gap", function()
		local _, world = tracked()
		world.to(10)
		helpers.assert_nil(world.to(nil))
		helpers.assert_nil(world.to(500), "seeds again")
		world.to(510, "not a number")
		helpers.assert_nil(world.to(900))
	end)

	helpers.it("pointer-reads: travel made while collection was closed is never credited", function()
		local tracker, world = tracked()
		world.to(10)
		tracker.forget_position()
		helpers.assert_nil(world.to(500))
	end)

	helpers.it("pointer-reads: a focus change starts the path where it gets the pointer", function()
		local tracker, world = tracked()
		world.to(10)
		world.x, world.now = 100, world.now + 100
		tracker.reseed()
		helpers.assert_nil((function() world.now = world.now + 15; return world.frame() end)())
		helpers.assert_eq(world.to(103).distance, 3)
		world.y = "refused"
		tracker.reseed()
		world.y = 0
		helpers.assert_nil(world.to(400))
		tracker.bind_position(nil, nil)
		tracker.reseed()
	end)
end)

helpers.describe("pointer distance: the frames", function()
	helpers.it("pointer-frames: a report without movement reads no cursor", function()
		local _, world = tracked()
		world.to(10)
		world.x, world.now = 50, world.now + 100
		helpers.assert_nil(world.frame(0))
		helpers.assert_nil(world.frame(0, InputEvent.REL_Y))
		helpers.assert_nil(world.frame(5, 9), "another relative axis is no movement")
		helpers.assert_eq(world.reads, 1)
	end)

	helpers.it("pointer-frames: opposite axes are still a movement, and a frame is used once", function()
		local tracker, world = tracked()
		world.to(10)
		world.x, world.now = 13, world.now + 100
		tracker.observe("motion", InputEvent.REL_X, 5)
		tracker.observe("motion", InputEvent.REL_Y, -5)
		helpers.assert_eq(tracker.observe("frame", InputEvent.SYN_REPORT, 0).distance, 3)
		world.x, world.now = 20, world.now + 100
		helpers.assert_nil(tracker.observe("frame", InputEvent.SYN_REPORT, 0))
		tracker.observe("motion", InputEvent.REL_X, 5)
		tracker.discard_frames()
		helpers.assert_nil(tracker.observe("frame", InputEvent.SYN_REPORT, 0))
	end)

	helpers.it("pointer-frames: a remainder stays with its database and device", function()
		local tracker = PointerMetrics.new()
		local kept = { day = { app = 0.5 } }
		for _, case in ipairs({ { "other", "pc", nil }, { "db", "other", nil }, { "db", "pc", kept } }) do
			tracker.bind_fractions("db", "pc")
			tracker.commit_fractions({ day = { app = 0.5 } })
			tracker.bind_fractions(case[1], case[2])
			helpers.assert_eq(tracker.snapshot_fractions(), case[3] or {})
			tracker.bind_fractions("db", "pc")
			helpers.assert_eq(tracker.snapshot_fractions(), case[3] or {}, "the new owner is remembered")
		end
	end)

	helpers.it("pointer-frames: a report the hook cannot send is refused by name", function()
		local tracker = PointerMetrics.new()
		local cases = {
			{ function() tracker.observe("swipe", 0, 0) end, "unknown pointer event kind" },
			{ function() tracker.observe("contact", 0, 0) end, "privacy context" },
			{ function() tracker.observe("motion", InputEvent.REL_X) end, "needs its evdev value" },
			{ function() tracker.bind_position(function() end) end, "needs its clock" },
			{ function() tracker.bind_position({}, function() end) end, "needs its clock" },
			{ function() tracker.bind_touchpads(function() end) end, "setting reader and a clock" },
			{ function() tracker.bind_touchpads(function() end, function() end) end, "setting reader and a clock" },
			{ function() tracker.bind_touchpads({}, function() end, function() end) end, "setting reader and a clock" },
		}
		for _, case in ipairs(cases) do
			local ok, reason = pcall(case[1])
			helpers.assert_eq(ok, false, case[2])
			helpers.assert_contains(tostring(reason), case[2])
		end
		tracker.bind_touchpads(nil)
		tracker.refresh_tap_settings()
	end)
end)

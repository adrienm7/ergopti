--- tests/unit/metrics/engine/pointer/test_pointer_tap_reports.lua

--- ==============================================================================
--- MODULE: What The Tap Count Tells And When It Asks Again
--- DESCRIPTION:
--- Each touchpad's tap setting is logged when it changes, a source that cannot
--- be counted is reported once with its cause, and the setting is read again
--- only for a pad in use.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local TapTrace = require("tests.support.metrics.tap_trace")
local InputEvent = require("platform.input.event")

local MODULE = "metrics.engine.pointer_metrics"
local PAD = TapTrace.PAD

--- The first recorded tap alone, then everything after it.
local function split()
	local first, rest = {}, {}
	for _, event in ipairs(TapTrace.events()) do
		local into = event.timestamp_us < 1700000 and first or rest
		into[#into + 1] = event
	end
	return first, rest
end

--- A tracker whose one touchpad answers `world.setting`.
--- @param body function body(tracker, world, lines)
local function with_pad(body)
	World.with({}, { MODULE }, function(lines)
		local tracker = require(MODULE).new()
		local world = { now = 0, reads = 0, described = 0,
			setting = { known = true, enabled = true, map = "lrm", source = "gsettings" } }
		function world.bind()
			tracker.bind_touchpads(function()
				world.described = world.described + 1
				if world.refusal ~= nil then return nil, world.refusal or nil end
				return { path = "/dev/input/event7", name = "pad", units_x = 12, units_y = 12 }
			end, function()
				world.reads = world.reads + 1
				return world.setting
			end, function() return world.now end)
		end
		function world.tap()
			return TapTrace.replay(tracker.observe, (split()), PAD)
		end
		--- One tick of the daemon; answers whether the setting was read.
		function world.tick(at)
			local before = world.reads
			world.now = at
			tracker.refresh_tap_settings()
			return world.reads > before
		end
		world.bind()
		body(tracker, world, lines)
	end)
end

helpers.describe("tap-to-click: what is logged", function()
	helpers.it("tap-log: the setting is told when it changes, on, off and unreadable", function()
		with_pad(function(_, world, lines)
			world.tap()
			helpers.assert_contains(World.said(lines, "info"), "on, lrm map (gsettings)")
			world.tick(5000)
			helpers.assert_eq(select(2, World.said(lines, "info"):gsub("Tap%-to%-click", "")), 1, "told once")
			world.setting = { known = true, enabled = false, map = "lmr", source = "kde" }
			world.tick(10000)
			helpers.assert_contains(World.said(lines, "info"), "off, lmr map (kde)")
			world.setting = { known = false, detail = "no schema" }
			world.tick(15000)
			helpers.assert_contains(World.said(lines, "warn"), "unknown: no schema")
			world.tick(20000)
			world.setting = { known = true, enabled = false, map = "lrm", source = "kde" }
			world.tick(25000)
			world.tick(30000)
			helpers.assert_eq(select(2, World.said(lines, "info"):gsub("off, lrm", "")), 1, "off is told once")
			helpers.assert_eq(select(2, World.said(lines, "warn"):gsub("no schema", "")), 1)
			World.assert_tag(lines, "keystats.pointer_metrics")
		end)
	end)

	for label, case in pairs({ ["with its cause"] = { "no such device", "no such device" },
		["without one"] = { false, "the source is not described" } }) do
		helpers.it("tap-log: a source that cannot be described is reported once, " .. label, function()
			with_pad(function(_, world, lines)
				world.refusal = case[1]
				helpers.assert_eq(world.tap(), 0)
				helpers.assert_eq(world.described, 1)
				helpers.assert_contains(World.said(lines, "warn"), case[2])
				helpers.assert_eq(select(2, World.said(lines, "warn"):gsub("cannot count", "")), 1)
			end)
		end)
	end

	helpers.it("tap-log: frames without a kernel time are an error, a first microsecond is a time", function()
		with_pad(function(tracker, _, lines)
			tracker.observe("contact", 0x35, 1, PAD, nil, "context")
			tracker.observe("frame", InputEvent.SYN_REPORT, 0, PAD, 1)
			helpers.assert_eq(World.said(lines, "error"), "")
			tracker.observe("frame", InputEvent.SYN_REPORT, 0, PAD, 0)
			tracker.observe("frame", InputEvent.SYN_REPORT, 0, PAD, 0)
			local errors = World.said(lines, "error")
			helpers.assert_contains(errors, "without a kernel time")
			helpers.assert_eq(select(2, errors:gsub("kernel time", "")), 1, "told once")
		end)
	end)

	helpers.it("tap-log: a tap alone moves nothing", function()
		with_pad(function(tracker, _)
			local tapped
			TapTrace.replay(function(...)
				local delta = tracker.observe(...)
				if delta and delta.clicks > 0 then tapped = delta end
				return delta
			end, (split()), PAD)
			helpers.assert_eq({ tapped.clicks, tapped.scrolls, tapped.distance }, { 1, 0, 0 })
		end)
	end)

	helpers.it("tap-log: a setting answer that does not say whether it is known is refused", function()
		with_pad(function(_, world)
			for _, answer in ipairs({ { enabled = true }, "on" }) do
				world.setting = answer
				world.bind()
				local ok, reason = pcall(world.tap)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(reason), "says whether it is known")
			end
		end)
	end)
end)

helpers.describe("tap-to-click: when the setting is read again", function()
	helpers.it("tap-due: five seconds after the last read, while used within a minute", function()
		with_pad(function(_, world)
			world.now = 100000
			world.tap()
			helpers.assert_eq(world.tick(100001), false)
			helpers.assert_eq(world.tick(104999), false)
			helpers.assert_eq(world.tick(105000), true)
			helpers.assert_eq(world.tick(160000), true, "a minute after the last contact is still in use")
			helpers.assert_eq(world.tick(170000), false)
		end)
	end)

	helpers.it("tap-due: a pad left alone for more than a minute costs nothing", function()
		with_pad(function(_, world)
			world.now = 100000
			world.tap()
			helpers.assert_eq(world.tick(160001), false)
		end)
	end)

	helpers.it("tap-due: a frame without a contact does not keep a pad in use", function()
		with_pad(function(tracker, world)
			world.tap()
			world.now = 200000
			tracker.observe("frame", InputEvent.SYN_REPORT, 0, PAD, 9000000)
			helpers.assert_eq(world.tick(200000), false)
		end)
	end)

	helpers.it("tap-due: moving the pointer or pressing no button does not keep a pad in use, a button does", function()
		for _, case in ipairs({ { "motion", InputEvent.REL_X, false }, { "press", InputEvent.BTN_TOUCH, false },
			{ "press", InputEvent.POINTER_BUTTON_FIRST, true } }) do
			with_pad(function(tracker, world)
				world.tap()
				world.now = 200000
				tracker.observe(case[1], case[2], 1, PAD)
				helpers.assert_eq(world.tick(200000), case[3], case[1] .. " " .. case[2])
			end)
		end
	end)

	helpers.it("tap-due: a button code reported as a contact is no axis of a pad that lost its slot", function()
		with_pad(function(tracker, world)
			local ABS_MT_SLOT = 0x2f
			tracker.observe("contact", ABS_MT_SLOT, nil, PAD, nil, "context")
			tracker.observe("contact", InputEvent.POINTER_BUTTON_FIRST, 1, PAD, nil, "context")
			tracker.observe("contact", ABS_MT_SLOT, 0, PAD, nil, "context")
			helpers.assert_eq(world.tap(), 1, "the next tap still counts")
		end)
	end)

	helpers.it("tap-due: another binding forgets the pads it described", function()
		with_pad(function(_, world)
			world.tap()
			world.bind()
			world.tap()
			helpers.assert_eq(world.described, 2)
		end)
	end)

	helpers.it("tap-due: a touch cut by lost events is no tap", function()
		with_pad(function(tracker, world)
			local events, frames, clicks = split(), 0, 0
			clicks = TapTrace.replay(function(kind, ...)
				local delta = tracker.observe(kind, ...)
				if kind == "frame" then
					frames = frames + 1
					if frames == 1 then
						tracker.observe("dropped", nil, nil, PAD)
					end
				end
				return delta
			end, events, PAD)
			helpers.assert_eq(clicks, 0)
			helpers.assert_eq(world.reads, 0)
		end)
	end)
end)

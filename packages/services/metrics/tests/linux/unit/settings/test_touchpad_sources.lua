--- tests/unit/metrics/settings/test_touchpad_sources.lua

--- ==============================================================================
--- MODULE: Touchpad Sources For Tap Counting (Linux)
--- DESCRIPTION:
--- What the statistics learn about the device a tap-to-click came from: its
--- node, its name, its scale, or why it cannot be counted.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local SYSFS = "/sys/class/input/"

local function setting_reader() end

--- The sources over fake readers and a sysfs of `names` (node → first line).
local function with_sources(spec, body)
	local reads = { closed = 0 }
	local doubles = {
		["platform.input.evdev_reader"] = { device_path = function(source)
			reads.source = source
			return spec.path
		end },
		["gestures.adapters.touchpad_finder"] = { read_axes = function(path)
			reads.axes = path
			return spec.axes
		end },
		["gestures.engine.tap_detector"] = { units_per_mm = function(axes)
			if axes then return axes.x, axes.y end
		end },
		["platform.system.tap_to_click_setting"] = { read = setting_reader },
	}
	World.with(doubles, { "metrics.engine.tap_click_sources" }, function()
		local open = io.open
		io.open = function(path, mode)
			if path:sub(1, #SYSFS) ~= SYSFS then return open(path, mode) end
			-- The C library refuses a mode that opens nothing.
			if not mode or not mode:match("^r") then return nil, "invalid argument" end
			local content = spec.names and spec.names[path]
			if not content then return nil end
			return { read = function(_, format)
				H.assert_eq(format, "*l")
				return content
			end, close = function() reads.closed = reads.closed + 1 end }
		end
		local ok, failure = pcall(body, require("metrics.engine.tap_click_sources"), reads)
		io.open = open
		if not ok then error(failure, 0) end
	end)
end

H.describe("touchpad sources for tap counting", function()
	H.it("describes a source by its node, name and scale (tap-describe)", function()
		with_sources({ path = "/dev/input/event12", axes = { x = 31, y = 32 },
			names = { [SYSFS .. "event12/device/name"] = "Pad" } }, function(Sources, reads)
			local device, reason = Sources.describe("slot-2")
			H.assert_nil(reason)
			H.assert_eq(device, { path = "/dev/input/event12", name = "Pad", units_x = 31, units_y = 32 })
			H.assert_eq(reads.source, "slot-2")
			H.assert_eq(reads.axes, "/dev/input/event12")
			H.assert_eq(reads.closed, 1)
		end)
	end)

	H.it("a node without a readable name is still counted (tap-nameless)", function()
		for _, path in ipairs({ "/dev/input/event3", "/dev/input/mouse0", "/dev/input/event3-old" }) do
			with_sources({ path = path, axes = { x = 1, y = 2 } }, function(Sources)
				local device = Sources.describe("s")
				H.assert_eq(device.path, path)
				H.assert_nil(device.name, path)
			end)
		end
	end)

	H.it("says why a source cannot be counted (tap-unknown)", function()
		with_sources({}, function(Sources)
			local device, reason = Sources.describe("s")
			H.assert_nil(device)
			H.assert_eq(reason, "the reader knows no device node for it")
		end)
		with_sources({ path = "/dev/input/event4" }, function(Sources)
			local device, reason = Sources.describe("s")
			H.assert_nil(device)
			H.assert_eq(reason, "/dev/input/event4 reports no multitouch axis range")
		end)
	end)

	H.it("hands the statistics its describer, the tap setting and the clock (tap-bind)", function()
		with_sources({}, function(Sources)
			local bound
			local function now() return 1 end
			Sources.bind({ bind_touchpads = function(...) bound = { ... } end }, now)
			H.assert_true(rawequal(bound[1], Sources.describe))
			H.assert_true(rawequal(bound[2], setting_reader))
			H.assert_true(rawequal(bound[3], now))
			for _, bad in ipairs({ false, {}, { bind_touchpads = 1 } }) do
				local ok, why = pcall(Sources.bind, bad or nil, now)
				H.assert_eq(ok, false)
				H.assert_contains(tostring(why), "keystats must take touchpads")
			end
		end)
	end)
end)

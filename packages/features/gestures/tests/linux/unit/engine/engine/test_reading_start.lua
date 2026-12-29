--- tests/unit/gestures/engine/engine/test_reading_start.lua

--- ==============================================================================
--- MODULE: Starting, Draining and Stopping the Touchpad Reader
--- DESCRIPTION:
--- A missing module, device or permission answers with a reason in the log, a
--- started reader says what it cannot do on this pad, a reader that does not
--- acknowledge its close is recorded and never doubled, and a lost pad is
--- looked for at its interval.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local FINDER = "gestures.adapters.touchpad_finder"
local READER = "platform.input.evdev_reader"
local DECODER = "gestures.engine.mt_decoder"
local DETECTOR = "gestures.engine.tap_detector"
local RESCAN_SEC = require("core.timing.engine.timings").sec("gestures", "touchpad_rescan_ms")

--- A touchpad, a reader and a decoder that record what the manager asks.
--- @param overrides table Fields replacing the model's defaults.
--- @return table model, table modules
local function model(overrides)
	local state = { opens = 0, closes = 0, opened = true, finds = 0, decoders = {},
		pad = { path = "/dev/input/event9", name = "Pad", max_fingers = 5 },
		resolution = { 12, 14 }, queue = {}, status = "ok" }
	for name, value in pairs(overrides or {}) do state[name] = value end
	local finder = {
		find = function()
			state.finds = state.finds + 1
			if not state.pad then return nil, "nothing listed" end
			return state.pad
		end,
		list = function() return state.listed or {} end,
		read_resolution = function() return state.resolution[1], state.resolution[2] end,
		read_axes = function() return "axes" end,
	}
	local reader = {
		TOUCHPAD = "touchpad",
		open = function(path) state.opens, state.path = state.opens + 1, path; return state.opened end,
		close = function()
			state.closes = state.closes + 1
			if state.close_answer then return state.close_answer() end
			return true
		end,
		drain = function(callback)
			for _, event in ipairs(state.queue) do callback(event) end
			local count = #state.queue
			state.queue = {}
			return state.drained == nil and count or nil, state.status
		end,
		abs_info = state.abs_info, mt_slot_values = state.mt_slot_values,
	}
	local decoder = {
		ABS_MT_SLOT = 47, ABS_MT_TRACKING_ID = 57, ABS_MT_POSITION_X = 53,
		ABS_MT_POSITION_Y = 54, ABS_MT_TOUCH_MAJOR = 48,
		new = function(options)
			local instance = { options = options }
			function instance:resync(snapshot)
				self.snapshot = snapshot
				if state.resync_refusal then return false, state.resync_refusal end
				return true
			end
			function instance:feed() return nil end
			state.decoders[#state.decoders + 1] = instance
			return instance
		end,
	}
	local detector = { units_per_mm = function(axes)
		state.axes_asked = axes
		return state.fallback and state.fallback[1], state.fallback and state.fallback[2]
	end }
	return state, { [FINDER] = finder, [READER] = reader, [DECODER] = decoder, [DETECTOR] = detector }
end

--- Runs a case over the model, with the clock under the case's hand.
local function with_pad(overrides, body, options)
	local state, modules = model(overrides)
	state.clock = 100
	options = options or {}
	options.late = modules
	options.init = options.init or {}
	options.init.now_sec = function() return state.clock end
	World.run(options, function(world) body(world, state) end)
end

helpers.describe("reading: starting", function()
	helpers.it("opens the found pad once, decodes in its millimeters and says what it reads", function()
		with_pad(nil, function(world, state)
			helpers.assert_true(world.M.start_reading())
			helpers.assert_true(world.M.is_reading())
			helpers.assert_eq(world.M.touchpad(), state.pad)
			helpers.assert_eq(state.path, "/dev/input/event9")
			helpers.assert_eq(state.decoders[1].options.units_per_mm, { x = 12, y = 14 })
			helpers.assert_eq(World.count(world, "info", "12 x 14 units per mm"), 1)
			helpers.assert_eq(World.count(world, "success", "Reading /dev/input/event9 (Pad), up to 5 finger(s)."), 1)
			helpers.assert_true(world.M.start_reading())
			helpers.assert_eq(state.opens, 1, "a second start never doubles the reader")
		end)
	end)

	helpers.it("names a semi-MT pad in the success line", function()
		with_pad({ pad = { path = "/p", name = "Old", max_fingers = 2, semi_mt = true } }, function(world)
			world.M.start_reading()
			helpers.assert_eq(World.count(world, "success", "up to 2 finger(s), semi-MT."), 1)
		end)
	end)

	helpers.it("answers no_touchpad on a machine without one", function()
		with_pad({ pad = false }, function(world, state)
			local started, reason = world.M.start_reading()
			helpers.assert_eq({ started, reason }, { false, "no_touchpad" })
			helpers.assert_eq(state.opens, 0)
			helpers.assert_eq(World.count(world, "info", "No touchpad found (nothing listed)"), 1)
			helpers.assert_eq(world.M.is_reading(), false)
		end)
	end)

	helpers.it("refuses a pad it cannot open, naming the permission", function()
		with_pad({ opened = false }, function(world)
			local started, reason = world.M.start_reading()
			helpers.assert_eq({ started, reason }, { false })
			helpers.assert_eq(World.count(world, "error",
				"Could not open /dev/input/event9 for reading — check membership of the 'input' group."), 1)
			helpers.assert_eq(world.M.is_reading(), false)
		end)
	end)

	for _, missing in ipairs({ FINDER, READER, DECODER }) do
		helpers.it("says so when " .. missing .. " cannot load", function()
			with_pad(nil, function(world)
				local real = package.preload[missing]
				package.loaded[missing] = nil
				package.preload[missing] = function() error("not installed") end
				local started = world.M.start_reading()
				package.preload[missing] = real
				helpers.assert_eq(started, false)
				helpers.assert_eq(World.count(world, "error", "Gesture reading needs touchpad_finder"), 1)
			end)
		end)
	end

	helpers.it("sizes a pad with no resolution from its axes, and fires incremental swipes once", function()
		with_pad({ resolution = {}, fallback = { 30, 31 } }, function(world, state)
			helpers.assert_true(world.M.start_reading())
			helpers.assert_eq(state.axes_asked, "axes")
			helpers.assert_eq(state.decoders[1].options.units_per_mm, { x = 30, y = 31 })
			helpers.assert_eq(World.count(world, "warn", "reports no resolution"), 1)
			helpers.assert_eq(World.count(world, "warn", "reports no MT axes"), 0)
		end)
	end)

	helpers.it("says a pad with neither cannot judge a resting thumb", function()
		with_pad({ resolution = {} }, function(world, state)
			helpers.assert_true(world.M.start_reading())
			helpers.assert_eq(state.decoders[1].options.units_per_mm, nil)
			helpers.assert_eq(World.count(world, "warn", "/dev/input/event9 reports no MT axes"), 1)
		end)
	end)
end)

--- Register ports answering five slots, slot 2 selected.
local function registers(refused)
	return {
		abs_info = function(_, code)
			if refused == "info" then return nil, "ioctl failed" end
			assert(code == 47, "the selected slot is asked")
			return { maximum = 4, value = 2 }
		end,
		mt_slot_values = function(_, code, count)
			if refused == "values" then return nil, "EIO" end
			local values = {}
			for index = 0, count - 1 do values[index] = code * 100 + index end
			return values
		end,
	}
end

helpers.describe("reading: the registers read at open", function()
	helpers.it("seeds the decoder with every slot and the selected one", function()
		with_pad(registers(), function(world, state)
			helpers.assert_true(world.M.start_reading())
			local snapshot = state.decoders[1].snapshot
			helpers.assert_eq(snapshot.current_slot, 2)
			helpers.assert_eq(snapshot.slots[0], { id = 5700, x = 5300, y = 5400, major = 4800 })
			helpers.assert_eq(snapshot.slots[4], { id = 5704, x = 5304, y = 5404, major = 4804 })
			helpers.assert_eq(snapshot.slots[5], nil)
			helpers.assert_eq(World.count(world, "debug", "multitouch registers read at open, slot 2 selected."), 1)
			helpers.assert_eq(state.decoders[1].options.query_registers().current_slot, 2,
				"the decoder reads them again after a dropped frame")
		end)
	end)

	for _, case in ipairs({
		{ "a reader without the query", nil, "the reader cannot query multitouch registers" },
		{ "a selected-slot refusal", "info", "ABS_MT_SLOT: ioctl failed" },
		{ "a values refusal", "values", ": EIO" },
	}) do
		helpers.it("warns about " .. case[1] .. " and still reads", function()
			with_pad(case[2] and registers(case[2]) or {}, function(world)
				helpers.assert_true(world.M.start_reading())
				helpers.assert_eq(World.count(world, "warn", "multitouch registers unreadable at open"), 1)
				helpers.assert_eq(World.count(world, "warn", case[3]), 1)
			end)
		end)
	end

	helpers.it("warns when the decoder refuses the snapshot", function()
		local overrides = registers()
		overrides.resync_refusal = "slot out of range"
		with_pad(overrides, function(world)
			helpers.assert_true(world.M.start_reading())
			helpers.assert_eq(World.count(world, "warn", "unreadable at open (slot out of range)"), 1)
		end)
	end)
end)

helpers.describe("reading: what this pad cannot fire", function()
	helpers.it("names unreachable and two-finger slots once per start", function()
		with_pad({ pad = { path = "/p", name = "Small", max_fingers = 3 } }, function(world)
			world.M.set_action("swipe_4_up", "enter")
			world.M.set_action("swipe_2_up", "enter")
			world.M.start_reading()
			helpers.assert_eq(World.count(world, "info", "counts up to 3 finger(s)"), 1)
			helpers.assert_eq(World.count(world, "warn", "Gesture swipe_4_up is bound, but"), 1)
			helpers.assert_eq(World.count(world, "info", "Two-finger gesture(s) bound: swipe_2_up."), 1)
		end)
	end)

	helpers.it("says nothing when every bound gesture can fire", function()
		with_pad(nil, function(world)
			world.M.set_action("swipe_3_up", "enter")
			world.M.start_reading()
			helpers.assert_eq(World.count(world, "info", "can never fire"), 0)
			helpers.assert_eq(World.count(world, "info", "Two-finger gesture"), 0)
			helpers.assert_eq(World.count(world, "warn", "is bound, but"), 0)
		end)
	end)
end)

helpers.describe("reading: stopping and losing the pad", function()
	for _, case in ipairs({
		{ "refuses", function() return false, "errno=5" end, "errno=5" },
		{ "is silent", function() return nil end, "reader did not acknowledge close" },
		{ "raises", function() error("native gone", 0) end, "native gone" },
	}) do
		helpers.it("records a close that " .. case[1] .. " and never starts a second reader", function()
			with_pad({ close_answer = case[2] }, function(world, state)
				world.M.start_reading()
				helpers.assert_eq(world.M.stop_reading(), false)
				helpers.assert_eq(World.count(world, "error", "Touchpad stop is not acknowledged: " .. case[3] .. "."), 1)
				helpers.assert_eq(world.M.start_reading(), false)
				helpers.assert_eq(state.opens, 1)
			end)
		end)
	end

	helpers.it("stops, forgetting the pad, and says so", function()
		with_pad(nil, function(world, state)
			world.M.start_reading()
			helpers.assert_true(world.M.stop_reading())
			helpers.assert_eq(world.M.touchpad(), nil)
			helpers.assert_eq(state.closes, 1)
			helpers.assert_eq(World.count(world, "info", "Touchpad reader stopped."), 1)
			helpers.assert_true(world.M.start_reading())
			helpers.assert_eq(state.opens, 2)
		end)
	end)

	for _, status in ipairs({ "fatal", "closed" }) do
		helpers.it("looks for the pad again after a " .. status .. " drain", function()
			with_pad({ queue = { { type = 3 } }, status = status }, function(world, state)
				helpers.assert_true(world.M.enable())
				helpers.assert_eq(world.M.pump(), 1, "the drained events are counted")
				helpers.assert_eq(world.M.is_reading(), false)
				helpers.assert_eq(World.count(world, "warn", "Touchpad /dev/input/event9 lost (drain " .. status
					.. "): looking for a touchpad every " .. math.floor(RESCAN_SEC * 1000 + 0.5) .. " ms."), 1)
				helpers.assert_true(world.M.scope_available(), "a lost pad keeps the settings editable")
				state.listed, state.status = { state.pad }, "ok"
				state.clock = state.clock + RESCAN_SEC - 0.001
				world.M.pump()
				helpers.assert_eq(state.opens, 1, "not before the interval")
				state.clock = state.clock + 0.001
				world.M.pump()
				helpers.assert_eq(state.opens, 2, "at the interval")
			end)
		end)
	end

	helpers.it("answers zero events when a drain answers none", function()
		with_pad({ drained = false }, function(world)
			world.M.start_reading()
			helpers.assert_eq(world.M.pump(), 0)
		end)
	end)

	helpers.it("keeps gestures off when a lost pad's reader does not stop", function()
		with_pad({ status = "closed", close_answer = function() return false, "busy" end }, function(world, state)
			helpers.assert_true(world.M.enable())
			state.listed = { state.pad }
			world.M.pump()
			helpers.assert_eq(World.count(world, "error", "Touchpad drain closed and its reader did not stop"), 1)
			state.clock = state.clock + RESCAN_SEC * 3
			world.M.pump()
			helpers.assert_eq(state.opens, 1, "no second reader over an unclosed one")
		end)
	end)
end)

--- tests/unit/gestures/engine/engine/test_recognizer_natives.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Unusual Natives
--- DESCRIPTION:
--- Events delivered as userdata or unreadable, a missing hook, a stop with
--- nothing to release and a tap that lost a method.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand = Rig.hand
local eq = helpers.assert_eq

local function at(r, time, dx) r.frame(time, hand(3, dx)) end

helpers.describe("gestures recognizer: unusual natives", function()

	--- Runs `scenario` with a userdata scroll event, as macOS delivers it.
	local function with_userdata_event(scroll, momentum, scenario)
		local handle = assert(io.tmpfile())
		local original = debug.getmetatable(handle)
		debug.setmetatable(handle, { __index = { getProperty = function(_, property)
			local names = _G.hs.eventtap.event.properties
			if property == names.scrollWheelEventScrollPhase then return scroll end
			if property == names.scrollWheelEventMomentumPhase then return momentum end
			return 0
		end } })
		local ok, err = xpcall(scenario, debug.traceback, handle)
		debug.setmetatable(handle, original)
		handle:close()
		if not ok then error(err, 0) end
	end

	helpers.it("reads the scroll phases of a userdata event, swallowed or not", function()
		Rig.with({ ga = { tap_3 = "three" } }, function(r)
			with_userdata_event(1, 0, function(event)
				at(r, 10, 0)
				eq(r.tap.callback(event), true)
				r.lift(10.015625)
			end)
			with_userdata_event(0, 1, function(event)
				r.now = 10.03125
				r.tap.callback(event)
				at(r, 10.0625, 0)
				r.lift(10.078125)
				eq(#r.fired, 2, "momentum of a swallowed scroll arms nothing")
				r.engine.stop()
				r.engine.init(r.state, r.actions)
				r.now = 11
				r.tap.callback(event)
				at(r, 11.0625, 0)
				r.lift(11.078125)
				eq(#r.fired, 2, "native momentum arms the guard")
			end)
		end)
	end)

	helpers.it("swallows a scroll whose event cannot be read", function()
		Rig.with({}, function(r)
			at(r, 10, 0)
			eq(r.tap.callback(7), true)
		end)
	end)

	helpers.it("runs without a hook and logs no error", function()
		Rig.with({}, function(r)
			at(r, 10, 0)
			r.lift(10.015625)
			eq(r.logged("error", ""), 0)
		end)
	end)

	helpers.it("stops when there is nothing to release", function()
		Rig.with({ no_init = true }, function(r)
			eq(r.engine.stop(), true)
			eq(r.engine.init(r.state, r.actions), true)
			eq(r.engine.stop(), true)
			eq(r.engine.stop(), true)
		end)
	end)

	helpers.it("names a tap that lost its state probe", function()
		Rig.with({}, function(r)
			r.tap.isEnabled = false
			eq(r.engine.stop(), false)
			eq(r.logged("error", "eventtap isEnabled is unavailable"), 1)
		end)
	end)

end)

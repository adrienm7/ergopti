--- tests/unit/gestures/engine/engine/test_review_recognizer_reentrancy.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Calls Made Inside A Callback
--- DESCRIPTION:
--- An action dispatcher or a native tap method may call back into the engine
--- before it returns. These tests pin what the outer call still owns afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand = Rig.hand
local eq = helpers.assert_eq

--- A native tap double whose start() runs `on_start` and returns its result.
local function tap_double(on_start)
	local tap = { enabled = false }
	function tap:start()
		self.enabled = true
		if on_start then return on_start(self) end
		return self
	end
	function tap:stop()
		self.enabled = false
		return self
	end
	function tap:isEnabled() return self.enabled end
	return tap
end

--- Runs an init whose tap constructor completes another init before returning,
--- so the outer call reaches its own start with the engine already owned.
--- @param on_start function Runs in the outer tap's start(): (rig, tap).
--- @param verify function Receives the rig and the outer init's verdict.
local function init_over_nested_init(on_start, verify)
	local rig
	local built = 0
	local function factory()
		built = built + 1
		if built > 1 then return tap_double() end
		eq(rig.engine.init(rig.state, rig.actions), true)
		return tap_double(function(tap) return on_start(rig, tap) end)
	end
	Rig.with({ no_init = true, tap_factory = factory }, function(r)
		rig = r
		verify(r, r.engine.init(r.state, r.actions))
	end)
end

helpers.describe("gestures recognizer: re-entered", function()

	helpers.it("runs no axis action once the dispatcher has stopped the engine", function()
		local rig
		local function stop_and_refuse()
			rig.engine.stop()
			return false
		end
		Rig.with({ ga = { swipe_3_right = "a" }, single = stop_and_refuse }, function(r)
			rig = r
			r.frame(10, hand(3))
			r.frame(10.015625, hand(3, 10))
			r.lift(10.03125)
			eq(#r.fired, 1)
			eq(r.logged("error", "Gesture action dispatcher 'execute_axis' is unavailable."), 1)
		end)
	end)

	helpers.it("keeps the tap published while the previous one was stopping", function()
		Rig.with({}, function(r)
			local first = r.tap
			local stop = first.stop
			first.stop = function(self)
				first.stop = stop
				eq(r.engine.stop(), true)
				eq(r.engine.init(r.state, r.actions), true)
				return stop(self)
			end
			eq(r.engine.stop(), true)
			eq(r.taps[2].enabled, true)
			eq(r.engine.stop(), true)
			eq(r.taps[2].enabled, false, "the next stop releases it")
		end)
	end)

	helpers.it("does not report its own unstarted tap as committed", function()
		local nested
		init_over_nested_init(function(r, tap)
			nested = r.engine.init(r.state, r.actions)
			return tap
		end, function(_, verdict)
			eq(verdict, true)
			eq(nested, false)
		end)
	end)

	helpers.it("releases the scroll block when its own start fails", function()
		init_over_nested_init(function(r)
			r.frame(10, hand(3))
			eq(r.engine.is_blocking_scroll(), true)
			return false
		end, function(r, verdict)
			eq(verdict, false)
			eq(r.engine.is_blocking_scroll(), false)
		end)
	end)

end)

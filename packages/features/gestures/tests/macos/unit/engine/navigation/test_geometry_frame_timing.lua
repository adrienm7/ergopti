--- tests/unit/gestures/engine/navigation/test_geometry_frame_timing.lua

--- ==============================================================================
--- MODULE: Gesture Frame Timing
--- DESCRIPTION:
--- The limits of the frame clock (re-anchoring, monotonic time, reset) and the
--- session counts of stamped frames and their mean spacing.
--- ==============================================================================

local helpers = require("tests.helpers")
local FrameClock = require("gestures.engine.frame_clock")
local eq = helpers.assert_eq

helpers.describe("gesture frame clock limits", function()
	helpers.it("names a delivery time it cannot use", function()
		for _, bad in ipairs({ 0 / 0, math.huge, -math.huge, "1" }) do
			local ok, err = pcall(FrameClock.new().capture, 1, bad)
			eq(ok, false)
			helpers.assert_true(tostring(err):find("the delivery time must be a finite number", 1, true) ~= nil,
				tostring(err))
		end
	end)

	helpers.it("times an unusable stamp at delivery and re-anchors the next one", function()
		for _, bad in ipairs({ "x", 0 / 0, math.huge, -math.huge }) do
			local clock = FrameClock.new()
			clock.capture(10, 1000)
			eq({ clock.capture(bad, 1001) }, { 1001, false })
			eq({ clock.capture(20, 1002) }, { 1002, false })
		end
	end)

	helpers.it("keeps capture spacing while the delay stays within ten seconds", function()
		eq(FrameClock.MAX_LAG_SEC, 10)
		local clock = FrameClock.new()
		eq({ clock.capture(10, 1000) }, { 1000, false })
		eq({ clock.capture(10, 1010) }, { 1000, true }, "a lag of exactly ten seconds is kept")
		eq({ clock.capture(10.25, 1010.2) }, { 1000.25, true })
		eq({ clock.capture(10.25, 1010.2) }, { 1000.25, true }, "a repeated stamp is not a restart")
		eq({ clock.capture(10.25, 1010.5) }, { 1010.5, false }, "beyond it the stamp is not trusted")
	end)

	helpers.it("follows a shorter delay and a restarted device", function()
		local clock = FrameClock.new()
		clock.capture(10, 1000)
		eq({ clock.capture(11, 1000.5) }, { 1000.5, true })
		eq({ clock.capture(11.25, 1002) }, { 1000.75, true }, "the smallest delay stays the anchor")
		eq({ clock.capture(3, 1003) }, { 1003, false })
		eq({ clock.capture(2.5, 1004) }, { 1004, false }, "any step back of the stamp is a restart")
	end)

	helpers.it("never moves time backward", function()
		local clock = FrameClock.new()
		clock.capture(10, 1000)
		eq((clock.capture(11, 999)), 1000)
		eq((clock.capture(12, 1001)), 1000)
		eq((clock.capture(11.5, 998)), 1000, "a restart cannot precede the frames already timed")
		eq((clock.capture("x", 998)), 998)
		eq((clock.capture(20, 997)), 998, "an unstamped frame counts as timed too")
	end)

	helpers.it("forgets its anchor and its last time on reset", function()
		local clock = FrameClock.new()
		clock.capture(10, 1000)
		clock.reset()
		eq({ clock.capture(11, 500) }, { 500, false })
		eq({ clock.capture(12, 502) }, { 501, true })
	end)
end)

--- Loads a fresh evidence module, so its initial counts are observable.
local function fresh_evidence(body)
	helpers.with_fresh_modules({ "gestures.engine.frame_evidence" }, function()
		body(require("gestures.engine.frame_evidence"))
	end)
end

helpers.describe("gesture frame evidence", function()
	helpers.it("starts empty, with no mean before two stamps", function()
		fresh_evidence(function(Evidence)
			eq(Evidence.counts(), { stamped = 0, unstamped = 0 })
			Evidence.note(nil)
			Evidence.note(1)
			eq(Evidence.counts(), { stamped = 1, unstamped = 1 })
		end)
	end)

	helpers.it("averages the spacings above zero up to one tenth of a second", function()
		fresh_evidence(function(Evidence)
			eq(Evidence.MAX_SPACING_SEC, 0.1)
			Evidence.note(0)
			Evidence.note(0.1)
			eq(Evidence.counts().mean_spacing_ms, 100)
			Evidence.note(0.1)
			eq(Evidence.counts().mean_spacing_ms, 100, "a repeated stamp is no interval")
			Evidence.note(0.05)
			eq(Evidence.counts().mean_spacing_ms, 100, "a step back is no interval")
			Evidence.note(5)
			eq(Evidence.counts().mean_spacing_ms, 100, "a pause is no interval")
			Evidence.note(5.05)
			local counts = Evidence.counts()
			helpers.assert_true(math.abs(counts.mean_spacing_ms - 75) < 1e-9, tostring(counts.mean_spacing_ms))
			eq(counts.stamped, 6)
			eq(counts.unstamped, 0)
		end)
	end)

	helpers.it("clears every count and the previous stamp on reset", function()
		fresh_evidence(function(Evidence)
			Evidence.note(1)
			Evidence.note(1.05)
			Evidence.note(nil)
			Evidence.reset()
			eq(Evidence.counts(), { stamped = 0, unstamped = 0 })
			Evidence.note(1.06)
			eq(Evidence.counts(), { stamped = 1, unstamped = 0 }, "no spacing with the frame before")
			Evidence.note(1.08)
			helpers.assert_true(math.abs(Evidence.counts().mean_spacing_ms - 20) < 1e-9)
		end)
	end)
end)

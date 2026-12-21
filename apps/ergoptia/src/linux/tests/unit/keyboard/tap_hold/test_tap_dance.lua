--- tests/unit/keyboard/tap_hold/test_tap_dance.lua

--- ==============================================================================
--- MODULE: Tap Dance
--- DESCRIPTION:
--- The shared tap-dance machine's own rules (tap_hold/engine/tap_dance.lua),
--- then the Linux engine running it: a key that types one thing on a tap,
--- others on two to four taps, and holds after zero to three taps. The step
--- by step decisions are the cross-driver corpus's
--- (tests/meta/corpus/test_corpus_tap_dance.lua); this file holds what the
--- corpus cannot say: refused shapes, the tap plan, and what the desktop
--- receives from the engine.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapDance = require("tap_hold.engine.tap_dance")

local function spec(overrides)
	local base = { taps = { [1] = "tap" }, holds = {}, term_ms = 200, interrupt = "hold" }
	for key, value in pairs(overrides or {}) do base[key] = value end
	return base
end

helpers.describe("tap dance: the shared machine", function()
	helpers.it("refuses a count past four, a missing term and an unknown policy", function()
		helpers.assert_throws(function() TapDance.new(spec({ taps = { [5] = "x" } })) end)
		helpers.assert_throws(function() TapDance.new(spec({ taps = { [0] = "x" } })) end)
		helpers.assert_throws(function() TapDance.new({ taps = { [1] = "tap" }, interrupt = "hold" }) end)
		helpers.assert_throws(function() TapDance.new(spec({ term_ms = 12.5 })) end)
		helpers.assert_throws(function() TapDance.new(spec({ interrupt = "permissive" })) end)
	end)

	helpers.it("is no dance with only the single tap and the hold", function()
		helpers.assert_eq(TapDance.is_dance(TapDance.shape(spec({ holds = { [1] = "ctrl" } }))), false)
		helpers.assert_eq(TapDance.is_dance(TapDance.shape(spec({ holds = { [2] = "ctrl" } }))), true)
	end)

	helpers.it("types the single tap N times for a count without its own tap", function()
		local shape = TapDance.shape(spec({ taps = { [1] = "tap", [3] = "triple" } }))
		local slot, times = TapDance.tap_plan(shape, 2)
		helpers.assert_eq({ slot, times }, { 1, 2 })
		slot, times = TapDance.tap_plan(shape, 3)
		helpers.assert_eq({ slot, times }, { 3, 1 })
		slot, times = TapDance.tap_plan(shape, 1)
		helpers.assert_eq({ slot, times }, { 1, 1 })
	end)

	helpers.it("(tap-dance-perf) runs a hundred thousand double taps well under a frame each", function()
		-- A coarse bound against a pathological regression (a table built per
		-- event, a scan per tick), not a benchmark: one double tap here costs a
		-- few hundred nanoseconds on the CI runners.
		local machine = TapDance.new(spec({ taps = { [1] = "tap", [2] = "double" }, holds = { [1] = "ctrl" } }))
		local started = os.clock()
		local at = 0
		for _ = 1, 100000 do
			machine:down(at); machine:tick(at + 10); machine:up(at + 20)
			machine:down(at + 40); machine:up(at + 60)
			at = at + 1000
		end
		local elapsed = os.clock() - started
		helpers.assert_true(elapsed < 2, string.format("100000 double taps took %.3f s", elapsed))
	end)
end)

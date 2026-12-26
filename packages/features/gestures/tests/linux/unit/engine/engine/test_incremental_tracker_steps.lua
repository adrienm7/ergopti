--- tests/unit/gestures/engine/engine/test_incremental_tracker_steps.lua

--- ==============================================================================
--- MODULE: Incremental Swipe Tracker, Step by Step
--- DESCRIPTION:
--- What an incremental slot fires while the fingers move: one action per step,
--- a reversal measured from the last action, a turn that starts counting again,
--- an implausible jump refused, and the answer of `finish` that keeps the
--- completed swipe from firing once more.
--- ==============================================================================

local helpers = require("tests.helpers")

local Tracker = helpers.load_module("gestures.engine.incremental_tracker")

local UNITS_X, UNITS_Y = 10, 20

--- A tracker whose fired actions are recorded.
--- @param overrides table|nil Options replacing the defaults.
--- @return table rig { tracker, fired, at(fingers, x_mm, y_mm), finish() }
local function rig(overrides)
	local fired = {}
	local opts = {
		units_x = UNITS_X,
		units_y = UNITS_Y,
		mode_of = function() return "incremental" end,
		step_of = function() return 20 end,
		slot_of = function(slot, _, direction) return slot, direction end,
		fire = function(slot, fingers, direction, count)
			fired[#fired + 1] = { slot = slot, fingers = fingers, direction = direction, count = count }
			return count
		end,
	}
	for key, value in pairs(overrides or {}) do opts[key] = value end
	local tracker = Tracker.new(opts)
	return {
		tracker = tracker,
		fired = fired,
		at = function(fingers, x, y)
			tracker:update({ fingers = fingers, dx = x * opts.units_x, dy = y * opts.units_y })
		end,
		finish = function() return tracker:finish() end,
	}
end

--- The fired actions as "slot*count" words.
--- @param r table
--- @return string
local function words(r)
	local out = {}
	for _, one in ipairs(r.fired) do out[#out + 1] = one.slot .. "*" .. one.count end
	return table.concat(out, " ")
end




-- =================================================================
-- =================================================================
-- ======= 1/ Options ==============================================
-- =================================================================
-- =================================================================

--- A complete set of options, to break one at a time.
--- @return table
local function options()
	local nothing = function() end
	return { units_x = 10, units_y = 10, mode_of = nothing, step_of = nothing, slot_of = nothing, fire = nothing }
end

--- The message of a refused construction.
--- @param opts any
--- @return string
local function refusal(opts)
	local ok, detail = pcall(Tracker.new, opts)
	helpers.assert_eq(ok, false, "these options must be refused")
	return tostring(detail)
end

helpers.describe("incremental tracker: its options", function()
	helpers.it("refuses a missing options table", function()
		helpers.assert_contains(refusal(nil), "incremental tracker needs its options")
	end)

	helpers.it("refuses a resolution that is not a positive number on either axis", function()
		for _, field in ipairs({ "units_x", "units_y" }) do
			for _, value in ipairs({ 0, -1, "10", false }) do
				local opts = options()
				opts[field] = value
				helpers.assert_contains(refusal(opts),
					"incremental tracker needs the touchpad resolution in units per millimeter")
			end
		end
	end)

	helpers.it("accepts a coarse pad below one unit per millimeter", function()
		local opts = options()
		opts.units_x, opts.units_y = 0.5, 0.5
		helpers.assert_true(Tracker.new(opts) ~= nil)
	end)

	helpers.it("names the missing function", function()
		for _, name in ipairs({ "mode_of", "step_of", "slot_of", "fire" }) do
			local opts = options()
			opts[name] = nil
			helpers.assert_contains(refusal(opts), "incremental tracker needs " .. name)
		end
	end)

	helpers.it("refuses a slot answer that names no direction", function()
		local r = rig({ slot_of = function(slot) return slot end })
		local ok, detail = pcall(r.at, 3, 30, 0)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(detail), "slot_of must name the direction that answers")
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 2/ Steps and the end of a touch =========================
-- =================================================================
-- =================================================================

helpers.describe("incremental tracker: one action per step", function()
	helpers.it("fires once per step while a swipe travels on", function()
		local r = rig()
		r.at(3, -3, 0)
		r.at(3, -10, 0)
		r.at(3, -22, 0)
		helpers.assert_eq(words(r), "swipe_3_left*1 swipe_3_left*1")
	end)

	helpers.it("ignores a frame that carries no travel", function()
		local r = rig()
		r.tracker:update(nil)
		helpers.assert_eq(#r.fired, 0)
		helpers.assert_eq(r.finish(), false)
	end)

	helpers.it("names six fingers with the five-finger slot", function()
		local r = rig()
		r.at(6, 30, 0)
		helpers.assert_eq(words(r), "swipe_5_right*2")
	end)

	helpers.it("remembers it fired when the finger count changes afterwards", function()
		local r = rig()
		r.at(3, 3, 0)
		r.at(4, 0, 0)
		helpers.assert_eq(r.finish(), true)
	end)

	helpers.it("forgets the whole swipe once the touch ends", function()
		local r = rig()
		r.at(3, 3, 0)
		helpers.assert_eq(r.finish(), true)
		helpers.assert_eq(r.finish(), false, "the next touch fired nothing")
		r.at(3, 3, 0)
		helpers.assert_eq(#r.fired, 2, "and counts from its own start")
	end)

	helpers.it("does not count an action the caller did not run", function()
		for _, answer in ipairs({ 0, -1, "1", false }) do
			local asked = 0
			local r = rig({ fire = function()
				asked = asked + 1
				return answer or nil
			end })
			r.at(3, 3, 0)
			r.at(3, 4, 0)
			helpers.assert_eq(asked, 2, "the refused action is asked again")
			helpers.assert_eq(r.finish(), false, "the completed swipe still fires")
		end
	end)

	helpers.it("asks for nothing while the next step is not reached", function()
		local r = rig()
		r.at(3, 3, 0)
		r.at(3, 10, 0)
		r.at(3, 8, 0)
		helpers.assert_eq(words(r), "swipe_3_right*1")
	end)

	helpers.it("runs up to the frame bound and refuses a jump beyond it for the rest of the touch", function()
		local at_bound = rig({ step_of = function() return 1 end })
		at_bound.at(3, 100, 0)
		helpers.assert_eq(words(at_bound), "swipe_3_right*100")
		local beyond = rig({ step_of = function() return 1 end })
		beyond.at(3, 101, 0)
		beyond.at(3, 5, 0)
		helpers.assert_eq(#beyond.fired, 0)
		helpers.assert_eq(beyond.finish(), false)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 3/ Reversal, turn and fallback ==========================
-- =================================================================
-- =================================================================

helpers.describe("incremental tracker: coming back and turning", function()
	helpers.it("reverses at exactly half a step back and counts the other way from there", function()
		local r = rig()
		r.at(3, 30, 0)
		r.at(3, 20, 0)
		r.at(3, 16, 0)
		helpers.assert_eq(words(r), "swipe_3_right*2 swipe_3_left*1")
	end)

	helpers.it("reverses a vertical swipe the same way", function()
		local r = rig()
		r.at(3, 0, 30)
		r.at(3, 0, 20)
		r.at(3, 0, 16)
		helpers.assert_eq(words(r), "swipe_3_down*2 swipe_3_up*1")
	end)

	helpers.it("keeps its direction when it comes back less than half a step", function()
		local r = rig()
		r.at(3, 30, 0)
		r.at(3, 21, 0)
		r.at(3, 18, 0)
		helpers.assert_eq(words(r), "swipe_3_right*2")
	end)

	helpers.it("reverses a leftward swipe at the reversal floor of one millimeter", function()
		local r = rig({ step_of = function() return 2 end })
		r.at(3, -3, 0)
		r.at(3, -2, 0)
		r.at(3, 0, 0)
		helpers.assert_eq(words(r), "swipe_3_left*1 swipe_3_right*1")
	end)

	helpers.it("starts counting afresh when the swipe turns without coming back", function()
		local r = rig()
		r.at(3, 3, 0)
		r.at(3, 10, 80)
		helpers.assert_eq(words(r), "swipe_3_right*1", "the frame of the turn fires nothing")
		r.at(3, 10, 110)
		helpers.assert_eq(words(r), "swipe_3_right*1 swipe_3_down*2")
	end)

	helpers.it("fires the straight slot an unbound diagonal falls back to", function()
		local r = rig({ slot_of = function(_, fingers)
			return "swipe_" .. fingers .. "_right", "right"
		end })
		r.at(3, 30, 30)
		helpers.assert_eq(words(r), "swipe_3_right*2")
		helpers.assert_eq(r.fired[1].direction, "right")
	end)

	helpers.it("keeps the five-finger name on the fallback of six fingers", function()
		local r = rig({ slot_of = function(slot) return slot, "right" end })
		r.at(6, 30, 30)
		helpers.assert_eq(words(r), "swipe_5_right*2")
	end)
end)

return true

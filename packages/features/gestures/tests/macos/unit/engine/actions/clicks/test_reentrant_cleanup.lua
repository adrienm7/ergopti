--- tests/unit/gestures/engine/actions/clicks/test_reentrant_cleanup.lua

--- ==============================================================================
--- MODULE: Clicks Asked For While A Pause Stops The Taps
--- DESCRIPTION:
--- Asks for clicks from inside the stop of a tap, where some taps then refuse to
--- stop. A pause never says it is settled after a refusal it met itself, nor while
--- a tap taken meanwhile is alive, and a stuck tap is owed by the right feature.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local OWNER = "shortcut_bindings"
local SIBLING = "gestures"

--- Asks for a click whose key watcher does not start and whose taps do not stop.
--- @return string, string The stop boundaries of these two taps.
local function leave_two_stuck_taps(Click, desk)
	local key, drag = #desk.taps + 1, #desk.taps + 2
	desk.on["start:" .. key] = Desk.refusal("false")
	desk.on["stop:" .. key], desk.on["stop:" .. drag] = Desk.refusal("false"), Desk.refusal("false")
	helpers.assert_eq(Click.toggle_left_click(OWNER), false)
	return "stop:" .. key, "stop:" .. drag
end

--- Holds a click, then runs `inside` once, while its key watcher is being stopped.
local function hold_and_interrupt_stop(Click, desk, inside)
	helpers.assert_eq(Click.toggle_left_click(OWNER), true)
	desk.on["stop:1"] = function()
		desk.on["stop:1"] = nil
		inside()
	end
end

helpers.describe("a pause whose taps ask for another click", function()
	helpers.it("says that it met a refusal, though a nested pause settled it", function()
		Desk.run(function(Click, desk)
			hold_and_interrupt_stop(Click, desk, function()
				local first, second = leave_two_stuck_taps(Click, desk)
				local refused = false
				local function stop()
					if not refused then
						refused = true
						return { false }
					end
					desk.on[first], desk.on[second] = nil, nil
					Click.force_cleanup(OWNER)
				end
				desk.on[first], desk.on[second] = stop, stop
			end)
			helpers.assert_eq(Click.force_cleanup(OWNER), false)
			Desk.assert_released(desk, "the nested pause")
			helpers.assert_eq(Click.force_cleanup(OWNER), true)
		end)
	end)

	helpers.it("is not settled while a tap taken during its last pass is alive", function()
		Desk.run(function(Click, desk)
			hold_and_interrupt_stop(Click, desk, function()
				local first, second = leave_two_stuck_taps(Click, desk)
				local function stop()
					desk.on[first], desk.on[second] = nil, nil
					leave_two_stuck_taps(Click, desk)
				end
				desk.on[first], desk.on[second] = stop, stop
			end)
			helpers.assert_eq(Click.force_cleanup(OWNER), false)
			helpers.assert_eq(desk.running(), { 5 }, "the last key watcher refused to stop")
			desk.on = {}
			helpers.assert_eq(Click.force_cleanup(OWNER), true)
			Desk.assert_released(desk, "the next pause")
		end)
	end)
end)

helpers.describe("a key watcher stuck by a click taken inside a release", function()
	helpers.it("is owed by the feature that asked for it", function()
		Desk.run(function(Click, desk)
			Click.toggle_left_click(OWNER)
			desk.on["stop:2"] = function()
				desk.on["stop:2"] = nil
				Click.toggle_left_click(OWNER)
			end
			Click.toggle_left_click(OWNER)
			desk.on["stop:1"] = Desk.refusal("false")
			desk.press_key()
			helpers.assert_eq(desk.down.left, false)
			helpers.assert_eq(Click.force_cleanup(SIBLING), true, "the other feature owes nothing")
			helpers.assert_eq(Click.force_cleanup(OWNER), false)
		end)
	end)
end)

helpers.describe("a key watcher stuck by a release inside a finger lift", function()
	helpers.it("stays owed by the feature that asked for it", function()
		Desk.run(function(Click, desk)
			Click.toggle_left_click(OWNER)
			desk.on["stop:1"] = Desk.refusal("false")
			desk.now = desk.now + 10
			desk.taps[2].callback({ getType = function()
				Click.toggle_left_click(OWNER)
				return Desk.TYPES.leftMouseUp
			end })
			helpers.assert_eq(desk.held().left, false)
			helpers.assert_eq(Click.force_cleanup(SIBLING), true, "the other feature owes nothing")
			helpers.assert_eq(Click.force_cleanup(OWNER), false)
		end)
	end)
end)

helpers.describe("a constructor that answers something else than a tap", function()
	helpers.it("is refused, and never taken for a tap that stopped", function()
		for index = 1, 2 do
			Desk.run(function(Click, desk)
				desk.on["construct:" .. index] = function() return { true } end
				helpers.assert_eq(Click.toggle_left_click(OWNER), false)
				helpers.assert_contains(desk.lines("error")[1], "rollback remains pending")
				helpers.assert_eq(Click.force_cleanup(OWNER), false)
				helpers.assert_eq(desk.down, { left = false, right = false })
			end)
		end
	end)
end)

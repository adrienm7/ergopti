--- tests/unit/gestures/engine/actions/clicks/test_drag_and_finger_lift.lua

--- ==============================================================================
--- MODULE: Dragging And Lifting While A Click Is Held
--- DESCRIPTION:
--- Moves the pointer and lifts the finger while a click is held. A move drags
--- with the held button, the lift that ends the gesture itself is ignored, and a
--- later one releases that side alone. A drag or a stop macOS refuses is told in
--- the log, after the callback, and never leaves a button down.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local TYPES = Desk.TYPES
local PARENT = "shortcut_bindings"
local SIDES = {
	{ name = "left", other = "right", dragged = TYPES.leftMouseDragged, up = TYPES.leftMouseUp },
	{ name = "right", other = "left", dragged = TYPES.rightMouseDragged, up = TYPES.rightMouseUp },
}

--- Holds one side and forgets the log and the events of doing so.
--- @return table tap The drag tap of that side.
local function hold(Click, desk, side)
	helpers.assert_eq(Click["toggle_" .. side.name .. "_click"](PARENT), true)
	desk.clear_log()
	desk.received = {}
	return desk.tap_for(side.up)
end

--- Lifts the button for real, once the gesture's own lift is long past.
local function lift(desk, tap, side)
	desk.now = desk.now + 10
	local swallowed = desk.mouse_event(tap, side.up)
	if not swallowed then desk.down[side.name] = false end
	return swallowed
end

helpers.describe("moving the pointer drags with the held button", function()
	for _, side in ipairs(SIDES) do
		helpers.it("the " .. side.name .. " button", function()
			Desk.run(function(Click, desk)
				local tap = hold(Click, desk, side)
				helpers.assert_eq(tap.types, { TYPES.mouseMoved, side.up }, "a move and its own release are watched")
				helpers.assert_eq(desk.mouse_event(tap, TYPES.mouseMoved), false, "the pointer itself still moves")
				local drag = desk.events[#desk.events]
				helpers.assert_eq(desk.received, { side.dragged })
				helpers.assert_eq(drag.position, { x = 7, y = 9 }, "dragged where the pointer goes")
				helpers.assert_eq({ drag.owner, drag.phase }, { PARENT, "drag" })
				helpers.assert_eq(desk.held()[side.name], true)
				helpers.assert_eq(desk.flush(), 0, "a drag that worked has nothing to tell")
				helpers.assert_eq(desk.log, {})
			end)
		end)

		helpers.it("another event leaves the " .. side.name .. " hold alone", function()
			Desk.run(function(Click, desk)
				local tap = hold(Click, desk, side)
				desk.now = desk.now + 10
				helpers.assert_eq(desk.mouse_event(tap, TYPES.keyDown), false)
				helpers.assert_eq(desk.received, {})
				helpers.assert_eq(desk.flush(), 0)
				helpers.assert_eq(desk.held()[side.name], true)
			end)
		end)
	end

	local broken_location = function() error("no location", 0) end
	local refusals = {
		{ at = "prepare:drag", mode = "nil", detail = "drag refused" },
		{ at = "prepare:drag", mode = "throw", detail = "drag raised" },
		{ at = "post:drag", mode = "false", detail = "post refused" },
		{ at = "post:drag", mode = "nil", detail = "post empty" },
		{ at = "post:drag", mode = "throw", detail = "post raised" },
		{ at = "none", mode = "nil", detail = "no location", location = broken_location },
	}
	for _, side in ipairs(SIDES) do
		for _, case in ipairs(refusals) do
			helpers.it("tells a " .. side.name .. " drag that failed: " .. case.detail, function()
				Desk.run(function(Click, desk)
					local tap = hold(Click, desk, side)
					desk.on[case.at] = Desk.refusal(case.mode, case.detail)
					helpers.assert_eq(desk.mouse_event(tap, TYPES.mouseMoved, case.location), false)
					helpers.assert_eq(desk.log, {}, "nothing is written inside the callback")
					desk.flush()
					Desk.assert_one_line(desk, "error", { side.name .. "-click drag post failed", case.detail }, "drag")
					helpers.assert_eq(desk.received, {})
					helpers.assert_eq(desk.held()[side.name], true, "a lost drag does not lose the hold")
				end)
			end)
		end
	end
end)

helpers.describe("lifting the finger", function()
	for _, side in ipairs(SIDES) do
		helpers.it("ignores the lift that ends the gesture itself, " .. side.name, function()
			Desk.run(function(Click, desk)
				local tap = hold(Click, desk, side)
				desk.now = desk.now + Desk.COOLDOWN_SEC / 2
				helpers.assert_eq(desk.mouse_event(tap, side.up), true, "that lift never reaches the application")
				helpers.assert_eq(desk.held()[side.name], true)
				helpers.assert_eq(#desk.running(), 2)
				helpers.assert_eq(desk.flush(), 0)
				desk.now = desk.now + Desk.COOLDOWN_SEC / 2
				helpers.assert_eq(desk.mouse_event(tap, side.up), false, "from the delay on, a lift is a release")
				helpers.assert_eq(desk.held()[side.name], false)
			end)
		end)

		helpers.it("releases only the " .. side.name .. " button, then every tap with the last one", function()
			Desk.run(function(Click, desk)
				local other = side.name == "left" and SIDES[2] or SIDES[1]
				local other_tap = hold(Click, desk, other)
				local tap = hold(Click, desk, side)
				local watcher = desk.tap_for(TYPES.keyDown)
				helpers.assert_eq(lift(desk, tap, side), false)
				helpers.assert_eq(desk.log, {}, "nothing is written inside the callback")
				helpers.assert_eq(desk.held(), { [side.name] = false, [other.name] = true })
				helpers.assert_eq(desk.running(), { watcher.index, other_tap.index }, "the other hold keeps its taps")
				desk.flush()
				Desk.assert_one_line(desk, "info", { "RELEASED by physical mouseUp",
					side.name == "left" and "Left-Click" or "Right-Click" }, "lift")
				helpers.assert_eq(desk.lines("error"), {})
				helpers.assert_eq(lift(desk, other_tap, other), false)
				Desk.assert_released(desk, "the last lift")
			end)
		end)

		helpers.it("a " .. side.name .. " tap that was replaced touches nothing", function()
			Desk.run(function(Click, desk)
				local old = hold(Click, desk, side)
				lift(desk, old, side)
				desk.flush()
				hold(Click, desk, side)
				helpers.assert_eq(lift(desk, old, side), false)
				helpers.assert_eq(desk.mouse_event(old, TYPES.mouseMoved), false)
				helpers.assert_eq(desk.received, {}, "it drags nothing")
				helpers.assert_eq(desk.held()[side.name], true, "the newer hold is not its own")
				helpers.assert_eq(desk.flush(), 0)
			end)
		end)

		helpers.it("a " .. side.name .. " tap macOS refused to stop touches nothing more", function()
			Desk.run(function(Click, desk)
				local tap = hold(Click, desk, side)
				desk.on["stop:" .. tap.index] = Desk.refusal("false")
				lift(desk, tap, side)
				desk.flush()
				desk.clear_log()
				helpers.assert_eq(lift(desk, tap, side), false)
				helpers.assert_eq(desk.mouse_event(tap, TYPES.mouseMoved), false)
				helpers.assert_eq(desk.received, {})
				helpers.assert_eq(desk.flush(), 0, "a finished hold has nothing more to tell")
			end)
		end)
	end
end)

helpers.describe("a tap that refuses to stop at the lift", function()
	for _, side in ipairs(SIDES) do
		for _, case in ipairs({
			{ index = 1, words = { "key watcher cleanup remains pending", "tap 1 stuck" } },
			{ index = 2, words = { side.name .. " click-hold drag tap cleanup remains pending", "tap 2 stuck" } },
		}) do
			helpers.it("is told and stopped later: " .. side.name .. ", tap " .. case.index, function()
				Desk.run(function(Click, desk)
					local tap = hold(Click, desk, side)
					desk.on["stop:" .. case.index] = Desk.refusal("throw", "tap " .. case.index .. " stuck")
					helpers.assert_eq(lift(desk, tap, side), false, "the lift reaches the application all the same")
					helpers.assert_eq(desk.held(), { left = false, right = false })
					desk.flush()
					Desk.assert_one_line(desk, "error", case.words, "stuck tap")
					helpers.assert_eq(#desk.lines("info"), 1)
					helpers.assert_eq(Click.force_cleanup("gestures"), true, "another feature has no part in it")
					helpers.assert_eq(desk.running(), { case.index })
					helpers.assert_eq(Click.force_cleanup(PARENT), false)
					desk.on["stop:" .. case.index] = nil
					helpers.assert_eq(Click.force_cleanup(PARENT), true)
					Desk.assert_released(desk, "cleanup")
				end)
			end)
		end
	end
end)

--- tests/unit/gestures/engine/actions/clicks/test_stuck_taps.lua

--- ==============================================================================
--- MODULE: A Tap That Will Not Stop Is Kept And Tried Again
--- DESCRIPTION:
--- Releases a held click while macOS refuses to stop one of its taps, in every way
--- it can refuse. The button goes up all the same, the refusal is told with its
--- reason, no click is held over the stuck tap, and the first cleanup that can stop
--- it does. Only the feature that owns the tap answers for it.
---
--- ROOT CAUSE ENCODED:
--- 1. A key watcher left stuck by one feature was taken over, still switched off,
---    by the next click another feature held: no key released that click.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local OWNER = "shortcut_bindings"
local SIBLING = "gestures"

--- Each way a tap refuses to stop, and what the log says of it.
local REFUSALS = {
	{ at = "stop", mode = "nil", detail = "nil" },
	{ at = "stop", mode = "false", detail = "false" },
	{ at = "stop", mode = "throw", detail = "stop raised" },
	{ at = "enabled", mode = "nil", detail = "tap remained enabled" },
	{ at = "enabled", value = true, detail = "tap remained enabled" },
	{ at = "enabled", mode = "throw", detail = "state raised" },
	{ without = "stop", detail = "stop method unavailable" },
	{ without = "stop", raised = "stop unreadable", detail = "stop unreadable" },
	{ without = "isEnabled", detail = "isEnabled method unavailable" },
	{ without = "isEnabled", raised = "state unreadable", detail = "state unreadable" },
}

--- Makes one live tap refuse to stop.
--- @return function restore Lets macOS stop it again.
local function make_stuck(desk, index, refusal)
	local handle = desk.taps[index].handle
	if refusal.without then
		local method = handle[refusal.without]
		Desk.without(refusal.without, refusal.raised)(handle)
		return function() handle[refusal.without] = method end
	end
	local boundary = refusal.at .. ":" .. index
	desk.on[boundary] = refusal.value and function() return { refusal.value } end
		or Desk.refusal(refusal.mode, refusal.detail)
	return function() desk.on[boundary] = nil end
end

helpers.describe("a tap that refuses to stop", function()
	for _, side in ipairs({ "left", "right" }) do
		for index, label in ipairs({ "Click-hold key watcher", side .. " click-hold drag tap" }) do
			for number, refusal in ipairs(REFUSALS) do
				helpers.it(side .. " " .. label .. ", refusal " .. number .. ": " .. refusal.detail, function()
					Desk.run(function(Click, desk)
						local toggle = Click["toggle_" .. side .. "_click"]
						helpers.assert_eq(toggle(OWNER), true)
						local restore = make_stuck(desk, index, refusal)
						desk.clear_log()
						helpers.assert_eq(Click.force_cleanup(OWNER), false)
						helpers.assert_eq(desk.down[side], false, "the button is up all the same")
						helpers.assert_eq(desk.held()[side], false)
						local lines = desk.lines("error")
						helpers.assert_eq(#lines, 2, table.concat(lines, " | "))
						helpers.assert_contains(lines[1], "Click released, but tap cleanup remains retryable")
						helpers.assert_contains(lines[2], label .. " cleanup remains pending")
						helpers.assert_contains(lines[2], refusal.detail)

						desk.clear_log()
						helpers.assert_eq(toggle(OWNER), false, "no click is held over a stuck tap")
						helpers.assert_contains(desk.lines("error")[2], "tap cleanup remains pending")
						helpers.assert_eq(#desk.taps, 2)
						helpers.assert_eq(desk.down[side], false)

						restore()
						helpers.assert_eq(Click.force_cleanup(OWNER), true)
						Desk.assert_released(desk, "the cleanup that can")
						local stops = desk.taps[index].stops
						helpers.assert_eq(Click.force_cleanup(OWNER), true)
						helpers.assert_eq(desk.taps[index].stops, stops, "a stopped tap is let go")
						helpers.assert_eq(toggle(OWNER), true)
						desk.press_key()
						Desk.assert_released(desk, "a new hold")
					end)
				end)
			end
		end
	end

	helpers.it("says so to the toggle that released the click", function()
		for index = 1, 2 do
			Desk.run(function(Click, desk)
				Click.toggle_right_click(OWNER)
				desk.on["stop:" .. index] = Desk.refusal("false")
				desk.clear_log()
				helpers.assert_eq(Click.toggle_right_click(OWNER), false)
				Desk.assert_one_line(desk, "info", { "Right-Click RELEASED" }, "release")
				Desk.assert_one_line(desk, "error", { "Right-Click released, but tap cleanup remains retryable" }, "release")
				helpers.assert_eq(desk.down.right, false)
			end)
		end
	end)
end)

helpers.describe("a stuck tap belongs to one feature", function()
	for index, reason in ipairs({ "stale key watcher cleanup refused", "stale side tap cleanup refused" }) do
		for _, side in ipairs({ "left", "right" }) do
			helpers.it("another feature neither hides it nor holds " .. side .. " over it: tap " .. index, function()
				Desk.run(function(Click, desk)
					local toggle = Click["toggle_" .. side .. "_click"]
					toggle(OWNER)
					desk.on["stop:" .. index] = Desk.refusal("throw", "stuck")
					Click.force_cleanup(OWNER)
					local stops = desk.taps[index].stops
					helpers.assert_eq(Click.force_cleanup(SIBLING), true, "it owes nothing")
					helpers.assert_eq(desk.taps[index].stops, stops, "and touches nothing")

					desk.clear_log()
					helpers.assert_eq(toggle(SIBLING), false)
					local lines = desk.lines("error")
					helpers.assert_contains(lines[1], "cleanup remains pending: stuck")
					helpers.assert_contains(lines[2], reason)
					helpers.assert_eq(#desk.taps, 2, "no tap is built beside the stuck one")
					helpers.assert_eq(desk.down[side], false)

					desk.on = {}
					helpers.assert_eq(toggle(SIBLING), true)
					desk.press_key()
					Desk.assert_released(desk, "a key releases the other feature's click")
				end)
			end)
		end
	end
end)

helpers.describe("a tap left stuck stays with the feature it served", function()
	helpers.it("a refused start leaves its stuck taps to the feature that asked", function()
		for index, label in ipairs({ "Click-hold key watcher", "left click-hold drag tap" }) do
			for _, owner in ipairs({ OWNER, SIBLING }) do
				Desk.run(function(Click, desk)
					local sibling = owner == OWNER and SIBLING or OWNER
					desk.on["start:2"] = Desk.refusal("false")
					desk.on["stop:" .. index] = Desk.refusal("throw", "stuck")
					helpers.assert_eq(Click.toggle_left_click(owner), false)
					local lines = desk.lines("error")
					helpers.assert_eq(#lines, 2)
					helpers.assert_contains(lines[1], label .. " rollback remains pending: stuck")
					helpers.assert_eq(desk.running(), { index }, "the other tap was stopped")
					helpers.assert_eq(Click.force_cleanup(sibling), true)
					desk.clear_log()
					helpers.assert_eq(Click.force_cleanup(owner), false)
					helpers.assert_contains(desk.lines("error")[1], label .. " cleanup remains pending: stuck")
					desk.on = {}
					helpers.assert_eq(Click.force_cleanup(owner), true)
					Desk.assert_released(desk, "cleanup")
				end)
			end
		end
	end)

	helpers.it("after a key, each tap stays with the feature that held its button", function()
		-- Left is the shortcuts', right the gestures'; the watcher follows the left one.
		for index, owner in ipairs({ OWNER, OWNER, SIBLING }) do
			Desk.run(function(Click, desk)
				Click.toggle_left_click(OWNER)
				Click.toggle_right_click(SIBLING)
				desk.on["stop:" .. index] = Desk.refusal("false")
				desk.press_key()
				helpers.assert_eq(desk.running(), { index })
				helpers.assert_eq(Click.force_cleanup(owner == OWNER and SIBLING or OWNER), true)
				helpers.assert_eq(Click.force_cleanup(owner), false)
				desk.on = {}
				helpers.assert_eq(Click.force_cleanup(owner), true)
				Desk.assert_released(desk, "cleanup")
			end)
		end
	end)

	helpers.it("a watcher released with the right click alone stays with the right click's feature", function()
		Desk.run(function(Click, desk)
			Click.toggle_right_click(OWNER)
			desk.on["stop:1"] = Desk.refusal("false")
			desk.press_key()
			helpers.assert_eq(Click.force_cleanup(SIBLING), true)
			helpers.assert_eq(Click.force_cleanup(OWNER), false)
		end)
	end)
end)

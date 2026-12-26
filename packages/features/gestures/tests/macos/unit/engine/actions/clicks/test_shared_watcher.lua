--- tests/unit/gestures/engine/actions/clicks/test_shared_watcher.lua

--- ==============================================================================
--- MODULE: Two Features, One Key Watcher
--- DESCRIPTION:
--- Holds one button for the gestures and the other for the shortcuts, which share
--- the watcher that releases a click on a key. It lives as long as a click needs
--- it, stops with the last one whoever asked for it, and a tap one feature left
--- stuck is stopped before the other feature holds a click over it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local TYPES = Desk.TYPES
local OWNER = "shortcut_bindings"
local SIBLING = "gestures"
local OTHER = { left = "right", right = "left" }

--- Holds one side.
local function hold(Click, side, owner, binding)
	helpers.assert_eq(Click["toggle_" .. side .. "_click"](owner, binding), true)
end

--- Each way a held side ends without its toggle.
local WAYS = {
	{ name = "a key", release = function(desk) desk.press_key() end },
	{ name = "the finger", release = function(desk, side)
		desk.now = desk.now + 10
		helpers.assert_eq(desk.mouse_event(desk.tap_for(TYPES[side .. "MouseUp"]), TYPES[side .. "MouseUp"]), false)
		desk.down[side] = false
	end },
}

--- Presses a button but loses the press and its release, with a pause inside: the
--- click stays owned and both its taps are stopped. `interrupt` replaces the pause.
local function hold_without_taps(Click, desk, side, owner, interrupt)
	desk.on["post:down"] = interrupt or function() Click.force_cleanup(owner) end
	desk.on["post:up"] = Desk.refusal("false", "no release")
	helpers.assert_eq(Click["toggle_" .. side .. "_click"](owner, "tap_3"), false)
	helpers.assert_eq(desk.held()[side], true, "the button is down, so it stays owned")
	desk.on = {}
end

helpers.describe("the shared key watcher", function()
	for _, first in ipairs({ "left", "right" }) do
		local last = OTHER[first]
		for _, way in ipairs(WAYS) do
			helpers.it("asked for with the " .. first .. " click, stops when " .. way.name .. " ends the " .. last, function()
				Desk.run(function(Click, desk)
					hold(Click, first, OWNER)
					hold(Click, last, SIBLING)
					hold(Click, first, OWNER)
					helpers.assert_eq(desk.running(), { 1, 3 })
					way.release(desk, last)
					Desk.assert_released(desk, way.name)
				end)
			end)
		end

		helpers.it("outlives a pause of the feature that asked for it with the " .. first .. " click", function()
			Desk.run(function(Click, desk)
				hold(Click, first, OWNER)
				hold(Click, last, SIBLING)
				helpers.assert_eq(Click.force_cleanup(OWNER), true)
				helpers.assert_eq(desk.down[last], true)
				desk.press_key()
				Desk.assert_released(desk, "a key still releases the other click")
			end)
		end)
	end

	helpers.it("is started once for two clicks", function()
		Desk.run(function(Click, desk)
			hold(Click, "left", OWNER)
			hold(Click, "right", OWNER)
			local starts = 0
			for _, boundary in ipairs(desk.crossed) do starts = starts + (boundary == "start:1" and 1 or 0) end
			helpers.assert_eq(starts, 1)
		end)
	end)

	helpers.it("stuck after a key, is owed by the feature whose click it released", function()
		for _, case in ipairs({
			{ first = "right", last = "left", keep = true },
			{ first = "left", last = "right", keep = false },
		}) do
			Desk.run(function(Click, desk)
				hold(Click, case.first, OWNER)
				hold(Click, case.last, SIBLING)
				if not case.keep then hold(Click, case.first, OWNER) end
				desk.on["stop:1"] = Desk.refusal("false")
				desk.press_key()
				helpers.assert_eq(Click.force_cleanup(SIBLING), false, "though the other one asked for it")
			end)
		end
	end)
end)

helpers.describe("a tap one feature left stuck", function()
	local routes = { WAYS[1], WAYS[2],
		{ name = "a pause", release = function(_, _, Click) Click.force_cleanup(OWNER) end },
		{ name = "a lost press", lost = true } }
	for _, side in ipairs({ "left", "right" }) do
		for index, label in ipairs({ "Click-hold key watcher", side .. " click-hold drag tap" }) do
			for _, route in ipairs(routes) do
				helpers.it(label .. " after " .. route.name .. " refuses the other feature, then lets it: " .. side, function()
					Desk.run(function(Click, desk)
						local toggle, stop = Click["toggle_" .. side .. "_click"], "stop:" .. index
						desk.on[stop] = Desk.refusal("throw", "stuck")
						if route.lost then
							desk.on["post:down"] = Desk.refusal("false")
							helpers.assert_eq(toggle(OWNER), false)
						else
							hold(Click, side, OWNER)
							route.release(desk, side, Click)
						end
						desk.flush()
						desk.clear_log()
						helpers.assert_eq(toggle(SIBLING), false)
						helpers.assert_contains(desk.lines("error")[1], label .. " cleanup remains pending: stuck")
						helpers.assert_eq(desk.held()[side], false)
						helpers.assert_eq(#desk.taps, 2)
					end)
				end)
			end

			helpers.it("a stopped " .. label .. " at last lets the other feature in at once: " .. side, function()
				Desk.run(function(Click, desk)
					hold(Click, side, OWNER)
					desk.on["stop:" .. index] = Desk.refusal("false")
					Click.force_cleanup(OWNER)
					desk.on = {}
					hold(Click, side, SIBLING)
					desk.press_key()
					Desk.assert_released(desk, "a key")
				end)
			end)
		end

		helpers.it("is named for what it is after a key: " .. side, function()
			Desk.run(function(Click, desk)
				hold(Click, side, OWNER)
				desk.on["stop:2"] = Desk.refusal("throw", "stuck")
				desk.press_key()
				desk.flush()
				desk.clear_log()
				Click.force_cleanup(OWNER)
				helpers.assert_contains(desk.lines("error")[1], side .. " click-hold drag tap cleanup remains pending: stuck")
			end)
		end)

		helpers.it("is not tried again by a key that releases the other button: " .. side, function()
			Desk.run(function(Click, desk)
				hold(Click, side, OWNER)
				desk.on["stop:2"] = Desk.refusal("false")
				Click.force_cleanup(OWNER)
				hold(Click, OTHER[side], SIBLING)
				local stops = desk.taps[2].stops
				desk.press_key()
				helpers.assert_eq(desk.taps[2].stops, stops)
				desk.flush()
				helpers.assert_eq(#desk.lines("info"), 4, "two holds, two releases, no other")
			end)
		end)

		helpers.it("stopped, is never stopped again by the next click: " .. side, function()
			Desk.run(function(Click, desk)
				hold(Click, side, OWNER)
				hold(Click, side, OWNER)
				hold(Click, side, OWNER)
				helpers.assert_eq({ desk.taps[1].stops, desk.taps[2].stops }, { 1, 1 })
			end)
		end)
	end
end)

helpers.describe("two taps left stuck", function()
	helpers.it("freeing the drag tap does not forget the key watcher", function()
		Desk.run(function(Click, desk)
			hold(Click, "left", OWNER)
			desk.on["stop:1"], desk.on["stop:2"] = Desk.refusal("false"), Desk.refusal("false")
			Click.force_cleanup(OWNER)
			desk.on["stop:2"] = nil
			helpers.assert_eq(Click.force_cleanup(OWNER), false)
			helpers.assert_eq(desk.running(), { 1 })
			helpers.assert_eq(Click.toggle_right_click(SIBLING), false, "no click without a working watcher")
		end)
	end)
end)

helpers.describe("a click still owned after its taps stopped", function()
	for _, side in ipairs({ "left", "right" }) do
		helpers.it("is released by a key once the other button is held too: " .. side, function()
			Desk.run(function(Click, desk)
				hold_without_taps(Click, desk, side, OWNER)
				hold(Click, OTHER[side], OWNER)
				desk.clear_log()
				desk.press_key()
				Desk.assert_released(desk, "a key")
				desk.flush()
				helpers.assert_eq(#desk.lines("info"), 2)
				helpers.assert_eq(desk.lines("error"), {}, "a tap already gone is no failure")
			end)
		end)

		helpers.it("lost to a changed binding, it leaves no dead watcher to the next click: " .. side, function()
			Desk.run(function(Click, desk)
				hold_without_taps(Click, desk, side, OWNER, function()
					Click.retire_binding(Click.capture_binding(OWNER, "tap_3", side .. "_click_toggle"))
				end)
				helpers.assert_eq(desk.running(), {})
				hold(Click, OTHER[side], OWNER)
				desk.press_key()
				Desk.assert_released(desk, "a key")
			end)
		end)

		helpers.it("its old drag tap neither drags nor releases: " .. side, function()
			Desk.run(function(Click, desk)
				hold_without_taps(Click, desk, side, OWNER)
				local received = #desk.received
				desk.now = desk.now + 10
				desk.mouse_event(desk.taps[2], TYPES.mouseMoved)
				desk.mouse_event(desk.taps[2], TYPES[side .. "MouseUp"])
				helpers.assert_eq(#desk.received, received)
				helpers.assert_eq(desk.held()[side], true)
			end)
		end)

		helpers.it("is released by a pause that interrupts the other button: " .. side, function()
			Desk.run(function(Click, desk)
				hold_without_taps(Click, desk, side, OWNER)
				desk.on["prepare:down:" .. OTHER[side]] = function() Click.force_cleanup(OWNER) end
				helpers.assert_eq(Click["toggle_" .. OTHER[side] .. "_click"](OWNER), false)
				Desk.assert_released(desk, "a pause")
			end)
		end)
	end
end)

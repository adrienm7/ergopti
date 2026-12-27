--- tests/unit/gestures/engine/actions/clicks/test_reused_taps.lua

--- ==============================================================================
--- MODULE: A Callback That Outlived Its Click
--- DESCRIPTION:
--- Calls the callback of an earlier click while a later one is held, its tap being
--- another one or the very same handle given again by macOS. Only the callback of
--- the click under way may drag or release it, else a key or a move the user made
--- for the earlier click would end the later one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local TYPES = Desk.TYPES
local OWNER = "shortcut_bindings"
local OTHER = { left = "right", right = "left" }

--- Makes one construction answer the handle of an earlier tap.
local function reuse(desk, construction, index)
	desk.on["construct:" .. construction] = function() return { desk.taps[index].handle } end
end

--- Asserts that the callbacks of one earlier tap leave the held click alone.
local function assert_inert(desk, index, side, message)
	local received = #desk.received
	local swallowed, returned = desk.press_key(desk.taps[index])
	helpers.assert_eq(swallowed, false, message)
	helpers.assert_nil(returned, message)
	helpers.assert_eq(#desk.received, received, message .. ": Quartz receives nothing")
	helpers.assert_eq({ desk.down[side], desk.held()[side] }, { true, true }, message .. ": the click is still held")
end

--- Asserts that a move seen by one earlier drag tap drags nothing.
local function assert_no_drag(desk, index, side, message)
	local received = #desk.received
	helpers.assert_eq(desk.mouse_event(desk.taps[index], TYPES.mouseMoved), false, message)
	helpers.assert_eq(#desk.received, received, message .. ": nothing is dragged")
	helpers.assert_eq(desk.held()[side], true, message)
end

for _, side in ipairs({ "left", "right" }) do
	local toggle = "toggle_" .. side .. "_click"

	helpers.describe("a callback of an earlier " .. side .. " click", function()
		helpers.it("whose key watcher never started releases nothing", function()
			Desk.run(function(Click, desk)
				desk.on["start:1"] = Desk.refusal("false")
				helpers.assert_eq(Click[toggle](OWNER), false)
				helpers.assert_eq(Click[toggle](OWNER), true)
				assert_inert(desk, 1, side, "the watcher rolled back")
				desk.press_key()
				Desk.assert_released(desk, "the watcher of this click")
			end)
		end)

		helpers.it("releases nothing though its key watcher is used again", function()
			Desk.run(function(Click, desk)
				Click[toggle](OWNER)
				Click[toggle](OWNER)
				reuse(desk, 3, 1)
				helpers.assert_eq(Click[toggle](OWNER), true)
				assert_inert(desk, 1, side, "the watcher of a released click")
			end)
		end)

		helpers.it("releases nothing when a pause came between two uses of its watcher", function()
			Desk.run(function(Click, desk)
				desk.on["start:1"] = Desk.refusal("false")
				helpers.assert_eq(Click[toggle](OWNER), false)
				desk.on = {}
				helpers.assert_eq(Click.force_cleanup(OWNER), true)
				reuse(desk, 3, 1)
				helpers.assert_eq(Click[toggle](OWNER), true)
				assert_inert(desk, 1, side, "the watcher given back before the pause")
			end)
		end)

		helpers.it("releases neither button when its watcher serves the other one", function()
			Desk.run(function(Click, desk)
				-- The binding changes inside a press whose release is then lost.
				desk.on["post:down"] = function()
					Click.retire_binding(Click.capture_binding(OWNER, "tap_3", side .. "_click_toggle"))
				end
				desk.on["post:up"] = Desk.refusal("false")
				helpers.assert_eq(Click[toggle](OWNER, "tap_3"), false)
				desk.on = {}
				reuse(desk, 3, 1)
				helpers.assert_eq(Click["toggle_" .. OTHER[side] .. "_click"](OWNER), true)
				assert_inert(desk, 1, OTHER[side], "the watcher of a press given up")
				helpers.assert_eq(desk.held()[side], true)
			end)
		end)

		helpers.it("drags nothing though its drag tap is used again", function()
			Desk.run(function(Click, desk)
				Click[toggle](OWNER)
				Click[toggle](OWNER)
				reuse(desk, 4, 2)
				helpers.assert_eq(Click[toggle](OWNER), true)
				assert_no_drag(desk, 2, side, "the drag tap of a released click")
			end)
		end)

		helpers.it("drags nothing when a key released the click meanwhile", function()
			Desk.run(function(Click, desk)
				Click[toggle](OWNER)
				-- While the key is read, the click is released and a next one refused.
				desk.on.pointer = function()
					desk.on.pointer = nil
					Click[toggle](OWNER)
					desk.on["start:4"] = Desk.refusal("false")
					helpers.assert_eq(Click[toggle](OWNER), false)
				end
				desk.press_key()
				Desk.assert_released(desk, "the key")
				desk.on = {}
				reuse(desk, 6, 4)
				helpers.assert_eq(Click[toggle](OWNER), true)
				assert_no_drag(desk, 4, side, "the drag tap of the refused click")
			end)
		end)
	end)

	helpers.describe("a move of the mouse inside the " .. side .. " press", function()
		helpers.it("drags nothing before the button is held", function()
			Desk.run(function(Click, desk)
				desk.on["post:down"] = function()
					helpers.assert_eq(desk.mouse_event(desk.taps[2], TYPES.mouseMoved), false)
				end
				helpers.assert_eq(Click[toggle](OWNER), true)
				helpers.assert_eq(desk.received, { TYPES[side .. "MouseDown"] })
			end)
		end)
	end)
end

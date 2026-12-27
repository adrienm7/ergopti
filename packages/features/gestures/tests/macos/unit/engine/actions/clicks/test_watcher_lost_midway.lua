--- tests/unit/gestures/engine/actions/clicks/test_watcher_lost_midway.lua

--- ==============================================================================
--- MODULE: The Shared Key Watcher Stops While A Second Click Is Taken
--- DESCRIPTION:
--- Holds one button, then releases it from inside the taking of the other one: the
--- key watcher both relied on stops with it. The second click is refused and gives
--- back all it took, for held without a watcher no key would ever release it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local TYPES = Desk.TYPES
local OWNER = "shortcut_bindings"
local SIBLING = "gestures"
local OTHER = { left = "right", right = "left" }

--- Every way the first click ends.
local WAYS = {
	["a key"] = function(_, desk) desk.press_key(desk.taps[1]) end,
	["the finger"] = function(_, desk, side)
		desk.now = desk.now + 10
		desk.mouse_event(desk.taps[2], TYPES[side .. "MouseUp"])
		desk.down[side] = false
	end,
	["its toggle"] = function(Click, _, side) Click["toggle_" .. side .. "_click"](SIBLING) end,
	["a pause of its feature"] = function(Click) Click.force_cleanup(SIBLING) end,
}

--- Holds `first`, then takes the other side while `release` runs at one boundary.
--- @return boolean taken What the second toggle answers.
local function interrupt(Click, desk, first, at, release)
	helpers.assert_eq(Click["toggle_" .. first .. "_click"](SIBLING), true)
	desk.clear_log()
	desk.on[at] = function()
		desk.on[at] = nil
		release(Click, desk, first)
	end
	return Click["toggle_" .. OTHER[first] .. "_click"](OWNER)
end

for _, first in ipairs({ "left", "right" }) do
	local second = OTHER[first]

	helpers.describe("the " .. first .. " click released while the " .. second .. " one is taken", function()
		for name, release in pairs(WAYS) do
			helpers.it("by " .. name .. " refuses the " .. second .. " one, then accepts it", function()
				for _, at in ipairs({ "construct:3", "start:3", "enabled:3", "post:down" }) do
					Desk.run(function(Click, desk)
						helpers.assert_eq(interrupt(Click, desk, first, at, release), false, at)
						Desk.assert_released(desk, at)
						Desk.assert_one_line(desk, "error", { "watcher" }, at)
						local pressed = 0
						for _, received in ipairs(desk.received) do
							if received == TYPES[second .. "MouseDown"] then pressed = pressed + 1 end
						end
						helpers.assert_eq(pressed, at == "post:down" and 1 or 0, at .. ": no press without a watcher")
						helpers.assert_eq(Click["toggle_" .. second .. "_click"](OWNER), true, at)
						desk.press_key()
						Desk.assert_released(desk, "a key after " .. at)
					end)
				end
			end)
		end

		helpers.it("refuses the " .. second .. " one over a watcher that would not stop", function()
			for _, at in ipairs({ "start:3", "post:down" }) do
				Desk.run(function(Click, desk)
					desk.on["stop:1"] = Desk.refusal("false")
					helpers.assert_eq(interrupt(Click, desk, first, at, WAYS["a key"]), false, at)
					helpers.assert_eq(desk.down, { left = false, right = false }, at)
					helpers.assert_eq(desk.running(), { 1 }, at .. ": only the stuck watcher")
					desk.on = {}
					helpers.assert_eq(Click.force_cleanup(SIBLING), true, at)
					Desk.assert_released(desk, at)
				end)
			end
		end)

		helpers.it("before a watcher is chosen, lets the " .. second .. " one take its own", function()
			Desk.run(function(Click, desk)
				helpers.assert_eq(interrupt(Click, desk, first, "prepare:down:" .. second, WAYS["a key"]), true)
				desk.press_key()
				Desk.assert_released(desk, "a key")
			end)
		end)
	end)
end

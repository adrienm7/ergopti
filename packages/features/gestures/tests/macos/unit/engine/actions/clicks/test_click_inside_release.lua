--- tests/unit/gestures/engine/actions/clicks/test_click_inside_release.lua

--- ==============================================================================
--- MODULE: A Click Asked For Inside A Release
--- DESCRIPTION:
--- Asks for a click from inside the release of another one. Before the release has
--- reached Quartz it is refused, since that release would end it at once; after,
--- it is held for the feature that asked and any pause of it lets the button go.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local TYPES = Desk.TYPES
local OWNER = "shortcut_bindings"
local SIBLING = "gestures"
local OTHER = { left = "right", right = "left" }

--- Runs `work` the first time one boundary is crossed.
local function once(desk, boundary, work)
	desk.on[boundary] = function()
		desk.on[boundary] = nil
		work()
	end
end

--- The releases that post their mouseUp before they stop a tap.
local POSTED = {
	["its toggle"] = function(Click, side) return Click["toggle_" .. side .. "_click"](OWNER) end,
	["another action"] = function(Click) return Click.release_held_for_tap("copy", OWNER) end,
	["a pause"] = function(Click) return Click.force_cleanup(OWNER) end,
}

--- The releases whose mouseUp reaches Quartz once the callback has returned.
local RETURNED = {
	["a key"] = function(desk) desk.press_key(desk.taps[1]) end,
	["the finger"] = function(desk, side)
		desk.now = desk.now + 10
		helpers.assert_eq(desk.mouse_event(desk.taps[2], TYPES[side .. "MouseUp"]), false)
		desk.down[side] = false
	end,
}

for _, side in ipairs({ "left", "right" }) do
	local toggle = "toggle_" .. side .. "_click"

	helpers.describe("a " .. side .. " click asked for while its tap stops", function()
		for name, release in pairs(POSTED) do
			for _, stop in ipairs({ "stop:1", "stop:2" }) do
				for _, asked in ipairs({ OWNER, SIBLING }) do
					helpers.it("by " .. name .. " belongs to " .. asked .. " at " .. stop, function()
						Desk.run(function(Click, desk)
							Click[toggle](OWNER)
							local inner
							once(desk, stop, function() inner = Click[toggle](asked) end)
							local settled = release(Click, side)
							helpers.assert_eq(inner, true)
							helpers.assert_eq({ desk.down[side], desk.held()[side] }, { true, true })
							if name == "a pause" then
								helpers.assert_eq(settled, asked ~= OWNER, "a pause is not settled over a click of its own")
							end
							helpers.assert_eq(Click.force_cleanup(asked), true)
							Desk.assert_released(desk, "the pause of its owner")
						end)
					end)
				end
			end
		end

		for name, release in pairs(RETURNED) do
			for _, stop in ipairs({ "stop:1", "stop:2" }) do
				helpers.it("by " .. name .. " is refused at " .. stop .. ", then accepted", function()
					for _, asked in ipairs({ side, OTHER[side] }) do
						Desk.run(function(Click, desk)
							Click[toggle](OWNER)
							local inner
							once(desk, stop, function() inner = Click["toggle_" .. asked .. "_click"](OWNER) end)
							release(desk, side)
							helpers.assert_eq(inner, false)
							Desk.assert_released(desk, name)
							helpers.assert_eq(Click["toggle_" .. asked .. "_click"](OWNER), true)
						end)
					end
				end)
			end
		end
	end)

	helpers.describe("a click asked for before the " .. side .. " release is sent", function()
		for _, at in ipairs({ "pointer", "prepare:up:" .. side, "post:up" }) do
			helpers.it("is refused at " .. at, function()
				for _, asked in ipairs({ side, OTHER[side] }) do
					Desk.run(function(Click, desk)
						Click[toggle](OWNER)
						local inner
						once(desk, at, function()
							-- The nested release of the same button comes first.
							if asked == side then Click[toggle](OWNER) end
							inner = Click["toggle_" .. asked .. "_click"](OWNER)
						end)
						helpers.assert_eq(Click[toggle](OWNER), true)
						helpers.assert_eq(inner, false)
						Desk.assert_released(desk, at)
					end)
				end
			end)
		end

		helpers.it("is refused while a key is read", function()
			for _, at in ipairs({ "pointer", "prepare:up:" .. side, "handoff" }) do
				Desk.run(function(Click, desk)
					Click[toggle](OWNER)
					local inner
					once(desk, at, function() inner = Click["toggle_" .. OTHER[side] .. "_click"](SIBLING) end)
					desk.press_key()
					helpers.assert_eq(inner, false)
					Desk.assert_released(desk, at)
				end)
			end
		end)

		helpers.it("is accepted again after a callback that raised", function()
			Desk.run(function(Click, desk)
				Click[toggle](OWNER)
				desk.classify = function() error("unreadable event", 0) end
				local ok, err = pcall(desk.press_key)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err, "unreadable event", "what was raised comes out untouched")
				helpers.assert_eq(Click["toggle_" .. OTHER[side] .. "_click"](OWNER), true)
			end)
		end)
	end)
end

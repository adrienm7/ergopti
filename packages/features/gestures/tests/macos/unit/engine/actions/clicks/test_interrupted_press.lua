--- tests/unit/gestures/engine/actions/clicks/test_interrupted_press.lua

--- ==============================================================================
--- MODULE: What An Interruption Leaves To Others
--- DESCRIPTION:
--- Pauses one feature inside its press, or while a tap refuses to stop a single
--- time. The other feature's click keeps working, what is stopped is stopped once,
--- a pause that met a refusal says so, and a released click has no binding left.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local TYPES = Desk.TYPES
local OWNER = "shortcut_bindings"
local SIBLING = "gestures"
local OTHER = { left = "right", right = "left" }

--- Refuses to stop one tap a single time.
local function refuse_once(desk, index)
	local stop = "stop:" .. index
	desk.on[stop] = function()
		desk.on[stop] = nil
		return { false }
	end
end

helpers.describe("a pause inside the press of one button", function()
	for _, side in ipairs({ "left", "right" }) do
		local other = OTHER[side]
		for _, way in ipairs({ "a key", "the finger" }) do
			helpers.it("leaves the other feature's " .. other .. " click to " .. way, function()
				Desk.run(function(Click, desk)
					helpers.assert_eq(Click["toggle_" .. other .. "_click"](SIBLING), true)
					desk.on["post:down"] = function() Click.force_cleanup(OWNER) end
					helpers.assert_eq(Click["toggle_" .. side .. "_click"](OWNER), false)
					helpers.assert_eq(desk.held(), { [side] = false, [other] = true })
					helpers.assert_eq(desk.running(), { 1, 2 })
					if way == "a key" then
						desk.press_key()
					else
						desk.now = desk.now + 10
						desk.mouse_event(desk.taps[2], TYPES[other .. "MouseUp"])
						desk.down[other] = false
					end
					Desk.assert_released(desk, way)
				end)
			end)
		end

		helpers.it("leaves a stuck drag tap to its own feature: " .. side, function()
			Desk.run(function(Click, desk)
				desk.on["post:down"] = function() Click.force_cleanup(OWNER) end
				desk.on["stop:2"] = Desk.refusal("false")
				Click["toggle_" .. side .. "_click"](OWNER)
				helpers.assert_eq(desk.running(), { 2 })
				helpers.assert_eq(Click.force_cleanup(SIBLING), true)
				helpers.assert_eq(Click.force_cleanup(OWNER), false)
			end)
		end)

		helpers.it("is not settled while the lost press is being released: " .. side, function()
			for _, boundary in ipairs({ "prepare:up:" .. side, "post:up" }) do
				Desk.run(function(Click, desk)
					local settled, down
					desk.on["post:down"] = function()
						desk.down[side] = true
						return { false }
					end
					desk.on[boundary] = function()
						settled, down = Click.force_cleanup(OWNER), desk.down[side]
					end
					helpers.assert_eq(Click["toggle_" .. side .. "_click"](OWNER), false)
					helpers.assert_eq({ settled = settled, down = down }, { settled = false, down = true }, boundary)
					helpers.assert_eq(Click.force_cleanup(OWNER), true)
					Desk.assert_released(desk, "the next pause")
				end)
			end
		end)

		helpers.it("the compensating release keeps the ordinary event source: " .. side, function()
			Desk.run(function(Click, desk)
				desk.on["post:down"] = Desk.refusal("false")
				Click["toggle_" .. side .. "_click"](OWNER)
				local release = desk.events[#desk.events]
				helpers.assert_eq({ release.type, release.owner, release.phase }, { TYPES[side .. "MouseUp"], OWNER, "up" })
				helpers.assert_nil(release.source)
			end)
		end)
	end
end)

helpers.describe("a click asked for inside a press that a pause gave up", function()
	for _, side in ipairs({ "left", "right" }) do
		for _, asked in ipairs({ { side = side, owner = OWNER }, { side = side, owner = SIBLING },
			{ side = OTHER[side], owner = OWNER }, { side = OTHER[side], owner = SIBLING } }) do
			helpers.it("waits for that press to be released: " .. side .. ", then " .. asked.side .. " of " .. asked.owner,
				function()
					Desk.run(function(Click, desk)
						local again, inner = Click["toggle_" .. asked.side .. "_click"], nil
						desk.on["post:down"] = function()
							desk.on["post:down"] = nil
							Click.force_cleanup(OWNER)
							inner = again(asked.owner)
						end
						helpers.assert_eq(Click["toggle_" .. side .. "_click"](OWNER), false)
						helpers.assert_eq(inner, false)
						Desk.assert_released(desk, "the press given up")
						helpers.assert_eq(again(asked.owner), true, "the next one is held")
						desk.press_key()
						Desk.assert_released(desk, "a key")
					end)
				end)
		end
	end
end)

helpers.describe("what a pause gives back while a click is taken", function()
	helpers.it("is given back before the pause ends, and once", function()
		Desk.run(function(Click, desk)
			local state
			desk.on["start:1"] = function()
				Click.force_cleanup(OWNER)
				state = desk.events[1].state
			end
			helpers.assert_eq(Click.toggle_left_click(OWNER), false)
			helpers.assert_eq(state, "discarded", "the prepared press is dropped by the pause itself")
			helpers.assert_eq(desk.discards, 1)
			helpers.assert_eq({ desk.taps[1].stops, desk.taps[2].stops }, { 1, 1 })
		end)
	end)

	helpers.it("a tap that refused once makes the pause say so, though it stopped since", function()
		for index = 1, 2 do
			Desk.run(function(Click, desk)
				local settled
				refuse_once(desk, index)
				desk.on["enabled:2"] = function()
					desk.on["enabled:2"] = nil
					settled = Click.force_cleanup(OWNER)
				end
				helpers.assert_eq(Click.toggle_left_click(OWNER), false)
				helpers.assert_eq(settled, false)
				helpers.assert_eq(Click.force_cleanup(OWNER), true)
				Desk.assert_released(desk, "the next pause")
			end)
		end
	end)
end)

helpers.describe("a pause that meets one refusal", function()
	for _, side in ipairs({ "left", "right" }) do
		helpers.it("says so for a held " .. side .. " click, and the next one is settled", function()
			Desk.run(function(Click, desk)
				Click["toggle_" .. side .. "_click"](OWNER)
				refuse_once(desk, 2)
				helpers.assert_eq(Click.force_cleanup(OWNER), false)
				helpers.assert_eq(Click.force_cleanup(OWNER), true)
				Desk.assert_released(desk, "the next pause")
			end)
		end)

		helpers.it("says so for a tap already stuck: " .. side, function()
			Desk.run(function(Click, desk)
				Click["toggle_" .. side .. "_click"](OWNER)
				desk.on["stop:2"] = Desk.refusal("false")
				Click.force_cleanup(OWNER)
				refuse_once(desk, 2)
				helpers.assert_eq(Click.force_cleanup(OWNER), false)
				helpers.assert_eq(desk.running(), {}, "tried again before the pause ended")
				helpers.assert_eq(Click.force_cleanup(OWNER), true)
			end)
		end)
	end

	helpers.it("tries a stuck key watcher three times before it gives up", function()
		Desk.run(function(Click, desk)
			Click.toggle_left_click(OWNER)
			desk.on["stop:1"] = Desk.refusal("false")
			Click.force_cleanup(OWNER)
			local refusals = 2
			desk.on["stop:1"] = function()
				refusals = refusals - 1
				if refusals >= 0 then return { false } end
			end
			helpers.assert_eq(Click.force_cleanup(OWNER), false)
			helpers.assert_eq(desk.running(), {})
		end)
	end)

	helpers.it("says so for the key watcher it asked for, stuck by the other feature's key", function()
		Desk.run(function(Click, desk)
			Click.toggle_left_click(OWNER)
			Click.toggle_right_click(SIBLING)
			Click.toggle_left_click(OWNER)
			desk.on["stop:1"] = Desk.refusal("false")
			desk.press_key()
			refuse_once(desk, 1)
			helpers.assert_eq(Click.force_cleanup(OWNER), false)
			helpers.assert_eq(desk.running(), {})
			helpers.assert_eq(Click.force_cleanup(OWNER), true)
		end)
	end)

	helpers.it("is not settled while a click taken meanwhile is held", function()
		for _, side in ipairs({ "left", "right" }) do
			Desk.run(function(Click, desk)
				Click.toggle_right_click(OWNER)
				desk.on["post:up"] = function()
					desk.on["post:up"] = nil
					if side == "left" then Click.toggle_left_click(OWNER) end
				end
				helpers.assert_eq(Click.force_cleanup(OWNER), side == "right")
				helpers.assert_eq(desk.down, { left = side == "left", right = false })
			end)
		end
	end)
end)

helpers.describe("a released click has no binding left", function()
	local ways = {
		["a key"] = function(_, desk) desk.press_key() end,
		["its toggle"] = function(Click, _, side) Click["toggle_" .. side .. "_click"](OWNER) end,
		["another action"] = function(Click) Click.release_held_for_tap("copy", OWNER) end,
		["a pause"] = function(Click) Click.force_cleanup(OWNER) end,
	}
	for name, release in pairs(ways) do
		helpers.it("after " .. name, function()
			for _, side in ipairs({ "left", "right" }) do
				Desk.run(function(Click, desk)
					Click["toggle_" .. side .. "_click"](OWNER, "tap_3")
					release(Click, desk, side)
					Desk.assert_released(desk, name)
					helpers.assert_nil(Click.capture_binding(OWNER, "tap_3", side .. "_click_toggle"))
				end)
			end
		end)
	end
end)

helpers.describe("work put off until the callback has returned", function()
	helpers.it("is named for its button and its reason", function()
		for _, side in ipairs({ "left", "right" }) do
			Desk.run(function(Click, desk)
				Click["toggle_" .. side .. "_click"](OWNER)
				desk.on["post:drag"] = Desk.refusal("false")
				desk.mouse_event(desk.taps[2], TYPES.mouseMoved)
				desk.now = desk.now + 10
				desk.mouse_event(desk.taps[2], TYPES[side .. "MouseUp"])
				helpers.assert_contains(desk.deferred[1].label, side .. " click-hold drag")
				helpers.assert_contains(desk.deferred[2].label, side .. " click-hold physical release")
			end)
		end
	end)
end)

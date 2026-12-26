--- tests/unit/gestures/engine/actions/clicks/test_owners_and_bindings.lua

--- ==============================================================================
--- MODULE: Who May Release A Held Click
--- DESCRIPTION:
--- Holds clicks for the gestures and for the shortcuts, with and without a binding,
--- and asks each way out to release them: a pause, another action, a changed
--- binding. Each releases what its owner holds, nothing else, and says when macOS
--- refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local OWNER = "shortcut_bindings"
local SIBLING = "gestures"
local SIDES = { "left", "right" }

-- What a caller without an owner may hand over: the click is then the gestures'.
local NO_OWNER = { { name = "nothing" }, { name = "an empty name", value = "" },
	{ name = "a number", value = 42 }, { name = "a table", value = {} } }

helpers.describe("a click without a named owner is the gestures'", function()
	for _, case in ipairs(NO_OWNER) do
		for _, side in ipairs(SIDES) do
			helpers.it(side .. " held for " .. case.name, function()
				Desk.run(function(Click, desk)
					local toggle = Click["toggle_" .. side .. "_click"]
					helpers.assert_eq(toggle(case.value, "tap_3"), true)
					helpers.assert_eq(desk.events[1].owner, SIBLING)
					helpers.assert_true(Click.capture_binding(SIBLING, "tap_3", side .. "_click_toggle") ~= nil)
					helpers.assert_eq(Click.release_held_for_tap("copy", OWNER), true)
					helpers.assert_eq(desk.down[side], true)
					helpers.assert_eq(Click.release_held_for_tap("copy", case.value), true)
					Desk.assert_released(desk, "another action")

					helpers.assert_eq(toggle(SIBLING), true)
					helpers.assert_eq(Click.force_cleanup(case.value), true)
					Desk.assert_released(desk, "a pause")

					helpers.assert_eq(toggle(SIBLING), true)
					helpers.assert_eq(toggle(case.value), true, "the second toggle releases it")
					Desk.assert_released(desk, "toggled back")
				end)
			end)
		end
	end
end)

helpers.describe("each feature releases its own click", function()
	for _, side in ipairs(SIDES) do
		helpers.it("the other one may not toggle the " .. side .. " click off", function()
			Desk.run(function(Click, desk)
				local toggle = Click["toggle_" .. side .. "_click"]
				toggle(OWNER)
				desk.clear_log()
				helpers.assert_eq(toggle(SIBLING), false)
				Desk.assert_one_line(desk, "debug", { "refused", "'" .. OWNER .. "'" }, "sibling")
				helpers.assert_eq(desk.down[side], true)
				helpers.assert_eq(toggle(OWNER), true)
			end)
		end)
	end

	helpers.it("the key watcher they share ends with the last click", function()
		local ways = {
			toggle = function(Click, side, owner) Click["toggle_" .. side .. "_click"](owner) end,
			pause = function(Click, _, owner) Click.force_cleanup(owner) end,
			action = function(Click, _, owner) Click.release_held_for_tap("copy", owner) end,
		}
		for name, release in pairs(ways) do
			for _, order in ipairs({ { "left", "right" }, { "right", "left" } }) do
				Desk.run(function(Click, desk)
					local owners = { left = OWNER, right = SIBLING }
					Click.toggle_left_click(OWNER)
					Click.toggle_right_click(SIBLING)
					release(Click, order[1], owners[order[1]])
					helpers.assert_eq(desk.down, { left = order[2] == "left", right = order[2] == "right" }, name)
					helpers.assert_eq(desk.running(), { 1, order[2] == "left" and 2 or 3 }, name)
					release(Click, order[2], owners[order[2]])
					Desk.assert_released(desk, name)
				end)
			end
		end
	end)

	helpers.it("a pause releases both clicks and tells each", function()
		Desk.run(function(Click, desk)
			Click.toggle_left_click(OWNER)
			Click.toggle_right_click(OWNER)
			desk.clear_log()
			helpers.assert_eq(Click.force_cleanup(OWNER), true)
			Desk.assert_released(desk, "pause")
			helpers.assert_eq(desk.lines("info"), { "Synthetic Left-Click RELEASED forcefully.",
				"Synthetic Right-Click RELEASED forcefully." })
			Desk.assert_one_line(desk, "debug", { "releasing all held clicks" }, "pause")
			helpers.assert_eq(desk.lines("error"), {})
		end)
	end)

	helpers.it("another action releases both clicks and is named", function()
		Desk.run(function(Click, desk)
			Click.toggle_left_click(OWNER)
			Click.toggle_right_click(OWNER)
			desk.clear_log()
			helpers.assert_eq(Click.release_held_for_tap("copy", OWNER), true)
			Desk.assert_released(desk, "action")
			helpers.assert_eq(desk.lines("info"), { "Synthetic Left-Click RELEASED by tap action 'copy'.",
				"Synthetic Right-Click RELEASED by tap action 'copy'." })
			helpers.assert_eq(Click.release_held_for_tap("copy", OWNER), true, "nothing is held any more")
		end)
	end)
end)

--- Each way a release can be refused, and what the log says of it.
local REFUSED = {
	{ at = "pointer", mode = "throw", detail = "no pointer", says = "release construction failed" },
	{ at = "pointer", mode = "nil", detail = "mouse position unavailable", says = "release construction failed" },
	{ at = "prepare:up:%s", mode = "nil", detail = "release refused", says = "release construction failed" },
	{ at = "prepare:up:%s", mode = "throw", detail = "release raised", says = "release construction failed" },
	{ at = "post:up", mode = "false", detail = "post refused", says = "release post failed" },
	{ at = "post:up", mode = "nil", detail = "post empty", says = "release post failed" },
	{ at = "post:up", mode = "throw", detail = "post raised", says = "release post failed" },
}

helpers.describe("a release macOS refuses", function()
	local ways = {
		["the toggle"] = function(Click, side) return Click["toggle_" .. side .. "_click"](OWNER) end,
		["a pause"] = function(Click) return Click.force_cleanup(OWNER) end,
		["another action"] = function(Click) return Click.release_held_for_tap("copy", OWNER) end,
		["a changed binding"] = function(Click, side)
			return Click.retire_binding(Click.capture_binding(OWNER, "tap_3", side .. "_click_toggle"))
		end,
	}
	for name, release in pairs(ways) do
		for _, side in ipairs(SIDES) do
			for _, case in ipairs(REFUSED) do
				helpers.it(name .. " keeps the " .. side .. " hold to try again: " .. case.detail, function()
					Desk.run(function(Click, desk)
						Click["toggle_" .. side .. "_click"](OWNER, "tap_3")
						desk.clear_log()
						desk.on[case.at:format(side)] = Desk.refusal(case.mode, case.detail)
						helpers.assert_eq(release(Click, side), false)
						Desk.assert_one_line(desk, "error", { case.says, case.detail,
							side == "left" and "Left-Click" or "Right-Click" }, name)
						helpers.assert_eq(desk.lines("info"), {})
						helpers.assert_eq(desk.down[side], true)
						helpers.assert_eq(desk.held()[side], true)
						desk.on = {}
						helpers.assert_eq(release(Click, side), true)
						Desk.assert_released(desk, "the next try")
					end)
				end)
			end
		end
	end
end)

helpers.describe("a changed binding", function()
	for _, side in ipairs(SIDES) do
		local action = side .. "_click_toggle"
		helpers.it("releases the " .. side .. " click it made, and only that one", function()
			Desk.run(function(Click, desk)
				local toggle = Click["toggle_" .. side .. "_click"]
				toggle(OWNER, "tap_3")
				for _, other in ipairs({
					{ SIBLING, "tap_3", action }, { OWNER, "tap_4", action }, { OWNER, nil, action },
					{ OWNER, "tap_3", "copy" }, { OWNER, "tap_3", nil },
					{ OWNER, "tap_3", side == "left" and "right_click_toggle" or "left_click_toggle" },
				}) do
					helpers.assert_nil(Click.capture_binding(other[1], other[2], other[3]), "another binding holds nothing")
				end
				local receipt = Click.capture_binding(OWNER, "tap_3", action)
				desk.clear_log()
				helpers.assert_eq(Click.retire_binding(receipt), true)
				Desk.assert_released(desk, "changed binding")
				Desk.assert_one_line(desk, "info", { "RELEASED after binding change" }, "changed binding")
				helpers.assert_nil(Click.capture_binding(OWNER, "tap_3", action), "a released click has no binding")

				toggle(OWNER, "tap_3")
				helpers.assert_eq(Click.retire_binding(receipt), true, "an old receipt is spent")
				helpers.assert_eq(desk.down[side], true, "the newer click is not its own")
			end)
		end)

		helpers.it("gives up the " .. side .. " click it is still taking", function()
			Desk.run(function(Click, desk)
				local seen, foreign, settled
				desk.on["start:1"] = function()
					seen = Click.capture_binding(OWNER, "tap_3", action)
					foreign = Click.capture_binding(SIBLING, "tap_3", action)
					settled = Click.retire_binding(seen)
				end
				helpers.assert_eq(Click["toggle_" .. side .. "_click"](OWNER, "tap_3"), false)
				helpers.assert_true(seen ~= nil)
				helpers.assert_nil(foreign)
				helpers.assert_eq(settled, true)
				helpers.assert_eq(desk.received, {})
				Desk.assert_released(desk, "changed binding")
			end)
		end)
	end

	helpers.it("without a hold has nothing to retire", function()
		Desk.run(function(Click, desk)
			helpers.assert_nil(Click.capture_binding(OWNER, "tap_3", "left_click_toggle"))
			Click.toggle_left_click(OWNER)
			helpers.assert_nil(Click.capture_binding(OWNER, nil, "left_click_toggle"), "a click made without a binding")
			helpers.assert_eq(Click.retire_binding(nil), true)
			helpers.assert_eq(desk.down.left, true)
		end)
	end)
end)

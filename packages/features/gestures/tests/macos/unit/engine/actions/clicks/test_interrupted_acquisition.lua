--- tests/unit/gestures/engine/actions/clicks/test_interrupted_acquisition.lua

--- ==============================================================================
--- MODULE: A Click Interrupted While It Is Being Taken
--- DESCRIPTION:
--- Runs a pause, a second toggle or a changed binding from inside each native call
--- of a click being taken. The interrupted click is given up whole, a newer one
--- taken inside is left alone, and another feature's pause changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local OWNER = "shortcut_bindings"
local SIBLING = "gestures"

--- Every native call before the press, and what the log says of a pause there.
local BOUNDARIES = {
	{ at = "pointer", says = "superseded during mouseDown construction", taps = 0 },
	{ at = "prepare:down:%s", says = "superseded during mouseDown construction", taps = 0 },
	{ at = "construct:1", says = "superseded during key construction", taps = 1 },
	{ at = "construct:2", says = "superseded during drag construction", taps = 2 },
	{ at = "start:1", says = "key watcher start failed", taps = 2 },
	{ at = "enabled:1", says = "superseded during key start", taps = 2 },
	{ at = "start:2", says = "drag tap start failed", taps = 2 },
	{ at = "enabled:2", says = "superseded during drag start", taps = 2 },
}

--- Runs `action` once, inside one native call. A tap read as running just before
--- it was stopped still answers that it runs.
local function once(desk, boundary, action)
	desk.on[boundary] = function()
		desk.on[boundary] = nil
		action()
		return boundary:find("^enabled:") and { true } or nil
	end
end

helpers.describe("a pause inside the taking of a click", function()
	for _, side in ipairs({ "left", "right" }) do
		for _, owner in ipairs({ OWNER, SIBLING }) do
			for _, case in ipairs(BOUNDARIES) do
				local at = case.at:format(side)
				helpers.it(side .. " of " .. owner .. " gives it up at " .. at, function()
					Desk.run(function(Click, desk)
						local toggle, settled = Click["toggle_" .. side .. "_click"], nil
						once(desk, at, function() settled = Click.force_cleanup(owner) end)
						helpers.assert_eq(toggle(owner), false)
						helpers.assert_eq(settled, true, "the pause has nothing left to wait for")
						helpers.assert_eq(desk.received, {}, "the button never went down")
						helpers.assert_eq(#desk.taps, case.taps, "no tap is built after the pause")
						Desk.assert_released(desk, at)
						Desk.assert_one_line(desk, "error", { side .. "-click hold", case.says }, at)
						helpers.assert_eq(toggle(owner), true, "the next click is held")
						desk.press_key()
						Desk.assert_released(desk, "a key")
					end)
				end)

				helpers.it(side .. " of " .. owner .. " ignores the other feature's pause at " .. at, function()
					Desk.run(function(Click, desk)
						local sibling, settled = owner == OWNER and SIBLING or OWNER, nil
						once(desk, at, function() settled = Click.force_cleanup(sibling) end)
						helpers.assert_eq(Click["toggle_" .. side .. "_click"](owner), true)
						helpers.assert_eq(settled, true)
						helpers.assert_eq(desk.down[side], true)
						helpers.assert_eq(desk.running(), { 1, 2 })
						helpers.assert_eq(desk.lines("error"), {})
					end)
				end)
			end

			helpers.it(side .. " of " .. owner .. " is released when the pause comes inside the press", function()
				Desk.run(function(Click, desk)
					local toggle, settled = Click["toggle_" .. side .. "_click"], nil
					once(desk, "post:down", function() settled = Click.force_cleanup(owner) end)
					helpers.assert_eq(toggle(owner), false)
					helpers.assert_eq(settled, false, "a press under way is not settled")
					helpers.assert_eq(#desk.received, 2, "the press, then its release")
					Desk.assert_released(desk, "the press")
					helpers.assert_eq(toggle(owner), true)
					helpers.assert_eq(toggle(owner), true)
					Desk.assert_released(desk, "toggled twice")
				end)
			end)
		end
	end

	helpers.it("releases the other button already held with it", function()
		for _, case in ipairs({ { at = "construct:3", held = "left", asked = "right" },
			{ at = "start:3", held = "right", asked = "left" } }) do
			Desk.run(function(Click, desk)
				Click["toggle_" .. case.held .. "_click"](OWNER)
				once(desk, case.at, function() helpers.assert_eq(Click.force_cleanup(OWNER), true) end)
				desk.clear_log()
				helpers.assert_eq(Click["toggle_" .. case.asked .. "_click"](OWNER), false)
				Desk.assert_released(desk, case.at)
			end)
		end
	end)

	helpers.it("says it is not settled while a tap refuses to stop", function()
		for index = 1, 2 do
			Desk.run(function(Click, desk)
				local settled
				desk.on["stop:" .. index] = Desk.refusal("false")
				once(desk, "start:2", function() settled = Click.force_cleanup(OWNER) end)
				helpers.assert_eq(Click.toggle_left_click(OWNER), false)
				helpers.assert_eq(settled, false)
				helpers.assert_eq(desk.running(), { index })
			end)
		end
	end)
end)

helpers.describe("a click taken inside the taking of another", function()
	for _, case in ipairs(BOUNDARIES) do
		local at = case.at:format("left")
		helpers.it("after a pause at " .. at .. ", the newer one is left alone", function()
			Desk.run(function(Click, desk)
				local newer
				once(desk, at, function()
					Click.force_cleanup(OWNER)
					newer = Click.toggle_left_click(OWNER, "tap_4")
				end)
				helpers.assert_eq(Click.toggle_left_click(OWNER, "tap_3"), false)
				helpers.assert_eq(newer, true)
				helpers.assert_eq(desk.down.left, true, "the newer click is still held")
				helpers.assert_eq(desk.held().left, true)
				helpers.assert_eq(#desk.running(), 2)
				helpers.assert_nil(Click.capture_binding(OWNER, "tap_3", "left_click_toggle"))
				helpers.assert_true(Click.capture_binding(OWNER, "tap_4", "left_click_toggle") ~= nil)
				desk.press_key()
				Desk.assert_released(desk, "a key")
			end)
		end)

		for _, asked in ipairs({ OWNER, SIBLING }) do
			helpers.it("without a pause at " .. at .. ", it is refused to " .. asked, function()
				Desk.run(function(Click, desk)
					local inner
					once(desk, at, function() inner = Click.toggle_right_click(asked) end)
					helpers.assert_eq(Click.toggle_left_click(OWNER), true)
					helpers.assert_eq(inner, false)
					helpers.assert_eq(desk.down, { left = true, right = false })
					Desk.assert_one_line(desk, "error", { "right-click hold refused during another acquisition" }, at)
				end)
			end)
		end
	end
end)

helpers.describe("a pause inside the retry of a stuck tap", function()
	-- The tap a first click left stuck; who asks next; what the log then says.
	local cases = {
		{ index = 1, asked = OWNER, says = "acquisition superseded during cleanup" },
		{ index = 2, asked = OWNER, says = "acquisition superseded during cleanup" },
		{ index = 1, asked = SIBLING, says = "acquisition superseded by key cleanup" },
		{ index = 2, asked = SIBLING, says = "acquisition superseded by side cleanup" },
	}
	for _, side in ipairs({ "left", "right" }) do
		for _, case in ipairs(cases) do
			helpers.it("gives the " .. side .. " click up: tap " .. case.index .. ", " .. case.asked, function()
				Desk.run(function(Click, desk)
					local toggle, stop = Click["toggle_" .. side .. "_click"], "stop:" .. case.index
					toggle(OWNER)
					desk.on[stop] = Desk.refusal("false")
					Click.force_cleanup(OWNER)
					desk.received = {}
					desk.clear_log()
					once(desk, stop, function() Click.force_cleanup(case.asked) end)
					helpers.assert_eq(toggle(case.asked), false)
					Desk.assert_one_line(desk, "error", { case.says }, "pause")
					helpers.assert_eq(desk.received, {})
					Desk.assert_released(desk, "pause")
					helpers.assert_eq(toggle(case.asked), true)
				end)
			end)
		end
	end
end)

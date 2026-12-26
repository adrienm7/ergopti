--- tests/unit/gestures/engine/actions/clicks/test_refused_acquisition.lua

--- ==============================================================================
--- MODULE: A Click That Cannot Be Held Leaves Nothing Behind
--- DESCRIPTION:
--- Refuses each native step of taking a held click, one at a time and in every way
--- macOS can refuse it. The button never goes down, or goes back up when the press
--- may have reached macOS, every tap is stopped, the log names the step and the
--- reason, and the very next attempt holds the click.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.gestures.click_desk")

local TYPES = Desk.TYPES
local PARENT = "shortcut_bindings"

--- Each native step before the press: where it is refused, how, and what the
--- log says about it. `tap` counts the taps built before the refusal.
local STEPS = {
	{ at = "pointer", mode = "throw", detail = "no pointer", says = "mouseDown construction failed", taps = 0 },
	{ at = "pointer", mode = "nil", says = "mouse position unavailable", taps = 0 },
	{ at = "pointer", mode = "false", says = "mouse position unavailable", taps = 0 },
	{ at = "prepare:down:%s", mode = "nil", detail = "press refused", says = "mouseDown construction failed", taps = 0 },
	{ at = "prepare:down:%s", mode = "throw", detail = "press raised", says = "mouseDown construction failed", taps = 0 },
	{ at = "construct:1", mode = "nil", detail = "nil", says = "key watcher construction failed", taps = 0 },
	{ at = "construct:1", mode = "false", detail = "false", says = "key watcher construction failed", taps = 0 },
	{ at = "construct:1", mode = "throw", detail = "key build", says = "key watcher construction failed", taps = 0 },
	{ at = "construct:2", mode = "nil", detail = "nil", says = "%s drag tap construction failed", taps = 1 },
	{ at = "construct:2", mode = "false", detail = "false", says = "%s drag tap construction failed", taps = 1 },
	{ at = "construct:2", mode = "throw", detail = "drag build", says = "%s drag tap construction failed", taps = 1 },
}
for index, name in ipairs({ "key watcher", "%s drag tap" }) do
	for _, method in ipairs({ "start", "enabled" }) do
		for _, mode in ipairs({ "nil", "false", "throw" }) do
			STEPS[#STEPS + 1] = {
				at = method .. ":" .. index, mode = mode, says = name .. " start failed", taps = 2,
				detail = mode == "throw" and method .. " raised" or mode,
				-- A tap whose state cannot be read is not known to have stopped.
				unread = method == "enabled" and mode ~= "false",
			}
		end
	end
	for _, method in ipairs({ "start", "isEnabled" }) do
		local unread = method == "isEnabled"
		STEPS[#STEPS + 1] = { shape = index, method = method, says = name .. " start failed", taps = 2,
			detail = method .. " method unavailable", unread = unread }
		STEPS[#STEPS + 1] = { shape = index, method = method, says = name .. " start failed", taps = 2,
			raised = method .. " unreadable", detail = method .. " unreadable", unread = unread }
	end
end

--- Puts one refusal in place for a side.
local function refuse(desk, step, side)
	if step.shape then
		desk.shape[step.shape] = Desk.without(step.method, step.raised)
	else
		desk.on[step.at:format(side)] = Desk.refusal(step.mode, step.detail)
	end
end

helpers.describe("a step refused before the press", function()
	for _, side in ipairs({ "left", "right" }) do
		for _, step in ipairs(STEPS) do
			local name = (step.at or step.method .. " of tap " .. step.shape):format(side)
				.. " " .. (step.mode or step.raised or "missing")
			helpers.it(side .. ": " .. name, function()
				Desk.run(function(Click, desk)
					refuse(desk, step, side)
					local toggle = Click["toggle_" .. side .. "_click"]
					helpers.assert_eq(toggle(PARENT, "tap_3"), false)
					local lines = desk.lines("error")
					helpers.assert_eq(#lines, step.unread and 2 or 1, table.concat(lines, " | "))
					for _, word in ipairs({ side .. "-click hold acquisition failed", step.says:format(side),
						step.detail or "" }) do
						helpers.assert_contains(lines[#lines], word)
					end
					if step.unread then helpers.assert_contains(lines[1], "rollback remains pending") end
					helpers.assert_eq(desk.received, {}, "the button never went down")
					helpers.assert_eq(#desk.taps, step.taps)
					helpers.assert_nil(Click.capture_binding(PARENT, "tap_3", side .. "_click_toggle"))
					Desk.assert_released(desk, name)

					desk.on = {}
					local tried, holds = #desk.taps, not (step.shape and step.unread)
					helpers.assert_eq(toggle(PARENT, "tap_3"), holds, "the next attempt")
					helpers.assert_eq(desk.down[side], holds)
					if holds then
						helpers.assert_eq(desk.running(), { tried + 1, tried + 2 })
						helpers.assert_eq(toggle(PARENT, "tap_3"), true)
						Desk.assert_released(desk, "the second toggle")
					end
				end)
			end)
		end
	end
end)

helpers.describe("a click held", function()
	for _, side in ipairs({ "left", "right" }) do
		helpers.it("presses the " .. side .. " button at the pointer, once both taps run", function()
			Desk.run(function(Click, desk)
				desk.on["post:down"] = function(event)
					helpers.assert_eq(desk.running(), { 1, 2 }, "what releases the click runs before the press")
					helpers.assert_eq(event.position, { x = 120, y = 80 })
					helpers.assert_eq({ event.owner, event.phase, event.source }, { PARENT, "down", 1 })
				end
				helpers.assert_eq(Click["toggle_" .. side .. "_click"](PARENT), true)
				helpers.assert_eq(desk.received, { TYPES[side .. "MouseDown"] })
				helpers.assert_eq(desk.taps[1].types, { TYPES.keyDown, TYPES.flagsChanged })
				helpers.assert_eq(desk.held(), { left = side == "left", right = side == "right" })
				Desk.assert_one_line(desk, "info", { "Click HELD", side == "left" and "Left" or "Right" }, "hold")
				Desk.assert_one_line(desk, "debug", { "Enabling " .. side .. "-click" }, "hold")

				desk.clear_log()
				helpers.assert_eq(Click["toggle_" .. side .. "_click"](PARENT), true)
				local release = desk.events[#desk.events]
				helpers.assert_eq({ release.owner, release.phase, release.type }, { PARENT, "up", TYPES[side .. "MouseUp"] })
				helpers.assert_nil(release.source, "a release keeps the ordinary event source")
				Desk.assert_released(desk, "the second toggle")
				Desk.assert_one_line(desk, "info", { "Click RELEASED.", side == "left" and "Left" or "Right" }, "release")
				helpers.assert_eq(desk.lines("error"), {})
			end)
		end)
	end

	helpers.it("shares one key watcher between both buttons", function()
		Desk.run(function(Click, desk)
			Click.toggle_left_click(PARENT)
			Click.toggle_right_click(PARENT)
			helpers.assert_eq(#desk.taps, 3)
			helpers.assert_eq(desk.down, { left = true, right = true })
			helpers.assert_eq(Click.toggle_left_click(PARENT), true)
			helpers.assert_eq(desk.running(), { 1, 3 }, "the watcher stays for the button still held")
			helpers.assert_eq(Click.toggle_left_click(PARENT), true)
			helpers.assert_eq(desk.running(), { 1, 3, 4 })
			Click.toggle_right_click(PARENT)
			Click.toggle_left_click(PARENT)
			Desk.assert_released(desk, "both toggled back")
		end)
	end)
end)

helpers.describe("a press macOS refuses", function()
	for _, side in ipairs({ "left", "right" }) do
		for _, mode in ipairs({ "nil", "false", "throw" }) do
			helpers.it("is compensated by a release: " .. side .. " " .. mode, function()
				Desk.run(function(Click, desk)
					-- The refused press reached macOS all the same.
					desk.on["post:down"] = function()
						desk.down[side] = true
						return Desk.refusal(mode, "press lost")()
					end
					local toggle = Click["toggle_" .. side .. "_click"]
					helpers.assert_eq(toggle(PARENT), false)
					Desk.assert_released(desk, "the refused press")
					Desk.assert_one_line(desk, "error", { "-Click mouseDown post failed", "press lost",
						side == "left" and "Left" or "Right" }, "press")
					desk.on = {}
					helpers.assert_eq(toggle(PARENT), true, "the next attempt holds it")
					helpers.assert_eq(toggle(PARENT), true)
					Desk.assert_released(desk, "toggled twice")
				end)
			end)
		end

		for _, refusal in ipairs({
			{ at = "prepare:up:" .. side, mode = "nil" }, { at = "prepare:up:" .. side, mode = "throw" },
			{ at = "post:up", mode = "false" }, { at = "post:up", mode = "throw" },
		}) do
			helpers.it("keeps the " .. side .. " hold when its release fails too: " .. refusal.at .. " " .. refusal.mode,
				function()
					Desk.run(function(Click, desk)
						desk.on["post:down"] = function()
							desk.down[side] = true
							return { false, "press lost" }
						end
						desk.on[refusal.at] = Desk.refusal(refusal.mode, "no release")
						helpers.assert_eq(Click["toggle_" .. side .. "_click"](PARENT, "tap_3"), false)
						helpers.assert_eq(desk.held()[side], true, "the button may be down, so it stays owned")
						helpers.assert_eq(desk.running(), { 1, 2 }, "a key still releases it")
						helpers.assert_true(Click.capture_binding(PARENT, "tap_3", side .. "_click_toggle") ~= nil)
						desk.on = {}
						desk.press_key()
						Desk.assert_released(desk, "a key")
					end)
				end)
		end
	end

	helpers.it("leaves the other button's hold and its key watcher alone", function()
		Desk.run(function(Click, desk)
			Click.toggle_left_click(PARENT)
			desk.on["post:down"] = Desk.refusal("false", "press lost")
			helpers.assert_eq(Click.toggle_right_click(PARENT), false)
			helpers.assert_eq(desk.held(), { left = true, right = false })
			helpers.assert_eq(desk.running(), { 1, 2 })
			desk.press_key()
			Desk.assert_released(desk, "a key")
		end)
	end)
end)

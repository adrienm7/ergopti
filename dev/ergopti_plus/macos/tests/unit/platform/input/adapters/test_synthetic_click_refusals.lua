--- tests/unit/platform/input/adapters/test_synthetic_click_refusals.lua

--- ==============================================================================
--- MODULE: Synthetic Click Refusals
--- DESCRIPTION:
--- What a click posts, in order, when the synthetic input owner refuses one of its
--- steps: a button whose down may have reached Quartz is always released, and a
--- release that fails is reported. Also covers the owners a click uses by default.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")

local CLICK = "platform.input.synthetic_click"
local SYNTHETIC = "platform.input.synthetic_input"
local GESTURES = "gestures.engine.actions_click"

--- A synthetic input owner that writes down every step and refuses the named ones.
--- @param refused table<string, boolean> Steps such as "prepare down1" or "post cleanup".
--- @return table synthetic, string[] steps
local function recording_input(refused)
	local steps = {}
	local function step(name)
		steps[#steps + 1] = name
		return refused[name] ~= true
	end
	local function event(label, event_type, position, options)
		if not step("prepare " .. label) then return nil, "refused " .. label end
		return { label = label, text = string.format("%s %s@%s,%s phase=%s button=%s", label, event_type,
			position.x, position.y, options.phase, tostring(options.button_number)) }
	end
	return {
		mouse_event_type = function(name) return "<" .. name .. ">" end,
		prepare_mouse_event = function(_, event_type, position, options)
			return event(options.phase .. options.click_state, event_type, position, options)
		end,
		prepare_mouse_cleanup_event = function(_, event_type, position, options)
			return event("cleanup", event_type, position, options)
		end,
		post_mouse_event = function(prepared)
			assert(type(prepared) == "table", "only a prepared event can be posted")
			if step("post " .. prepared.label) then
				steps[#steps + 1] = prepared.text
				return true
			end
			return false, "refused " .. prepared.label
		end,
	}, steps
end

--- Clicks with the given refusals.
--- @return boolean clicked, string|nil detail, string[] steps, table logger
local function click(button, count, refused)
	local clicked, detail, steps, logger
	World.with_adapter(CLICK, {}, function(Click, recorder)
		local synthetic
		synthetic, steps = recording_input(refused or {})
		logger = recorder
		clicked, detail = Click.click(10, 20, button, count, { synthetic = synthetic, held = function() return false end })
	end)
	return clicked, detail, steps, logger
end

helpers.describe("synthetic click: the events of each button", function()
	for _, case in ipairs({
		{ "left", "leftMouse", "nil" },
		{ "right", "rightMouse", "nil" },
		{ "middle", "otherMouse", "2" },
	}) do
		helpers.it("posts the " .. case[1] .. " button's down then its up at the point", function()
			local clicked, detail, steps = click(case[1], 1)
			helpers.assert_eq(clicked, true)
			helpers.assert_nil(detail)
			helpers.assert_eq(steps, {
				"prepare down1", "post down1",
				"down1 <" .. case[2] .. "Down>@10,20 phase=down button=" .. case[3],
				"prepare up1", "post up1",
				"up1 <" .. case[2] .. "Up>@10,20 phase=up button=" .. case[3],
			})
		end)
	end
end)

helpers.describe("synthetic click: a refused step", function()
	for _, case in ipairs({
		{ "prepare down1", "refused down1", "a down that cannot be prepared" },
		{ "post down1", "refused down1", "a down that cannot be posted" },
		{ "prepare up1", "refused up1", "an up that cannot be prepared" },
		{ "post up1", "refused up1", "an up that cannot be posted" },
	}) do
		helpers.it("releases the button after " .. case[3] .. " and stops there", function()
			local clicked, detail, steps, logger = click("middle", 2, { [case[1]] = true })
			helpers.assert_eq(clicked, false)
			helpers.assert_eq(detail, case[2], "the refusal reaches the caller")
			local last = #steps
			helpers.assert_eq({ steps[last - 3], steps[last - 2], steps[last - 1], steps[last] }, {
				case[1], "prepare cleanup", "post cleanup",
				"cleanup <otherMouseUp>@10,20 phase=up button=2",
			}, "one release right after the refused step, and no second click")
			helpers.assert_eq(logger.count("error"), 0, "a released button is no error")
		end)
	end

	for _, case in ipairs({ "prepare cleanup", "post cleanup" }) do
		helpers.it("reports a button that may stay held when " .. case .. " is refused", function()
			local clicked, _, steps, logger = click("left", 1, { ["post up1"] = true, [case] = true })
			helpers.assert_eq(clicked, false)
			helpers.assert_eq(steps[#steps], case, "nothing is posted after the refused release")
			helpers.assert_eq(logger.count("error"), 1, "the held button is reported once")
		end)
	end
end)

helpers.describe("synthetic click: its arguments", function()
	for _, case in ipairs({
		{ "", "left", 1, "owner", "an empty owner" },
		{ nil, "left", 1, "owner", "no owner" },
		{ "unit", "side", 1, "button", "an unknown button" },
		{ "unit", "left", 0, "count", "no click at all" },
		{ "unit", "left", 1.5, "count", "half a click" },
	}) do
		helpers.it("refuses " .. case[5] .. " before touching the mouse", function()
			World.with_adapter(CLICK, {}, function(Click)
				local synthetic, steps = recording_input({})
				local refusal = helpers.assert_throws(function()
					Click.click_as(case[1], 1, 2, case[2], case[3],
						{ synthetic = synthetic, held = function() return false end })
				end)
				helpers.assert_contains(tostring(refusal), case[4], "the refusal names the argument")
				helpers.assert_eq(steps, {})
			end)
		end)
	end
end)

helpers.describe("synthetic click: its default owners", function()
	for _, case in ipairs({
		{ false, false, true }, { true, false, false }, { false, true, false },
	}) do
		local left, right, expected = case[1], case[2], case[3]
		helpers.it(string.format("answers %s while a gesture holds left=%s right=%s",
			tostring(expected), tostring(left), tostring(right)), function()
			local synthetic, steps = recording_input({})
			World.with_adapter(CLICK, { modules = {
				[SYNTHETIC] = synthetic,
				[GESTURES] = {
					is_left_click_held = function() return left end,
					is_right_click_held = function() return right end,
				},
			} }, function(Click, logger)
				local clicked, detail = Click.click(1, 2, "left", 1)
				helpers.assert_eq(clicked, expected)
				helpers.assert_eq(detail, not expected and "button_held" or nil)
				helpers.assert_eq(#steps > 0, expected, "the mouse moves only when no button is held")
				helpers.assert_eq(logger.count("warn"), expected and 0 or 1, "a refused click is reported")
			end)
		end)
	end
end)

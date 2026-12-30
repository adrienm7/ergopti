--- tests/unit/core/ui/tooltip_behaviour/surface/test_renderer_placement.lua

--- ==============================================================================
--- MODULE: Tooltip Renderer Placement
--- DESCRIPTION:
--- Proves the background colour, the anchor and the screen the tooltip renderer
--- resolves, its place under the hotstring rows, and what VoiceOver is told.
---
--- WHY:
--- A placement off by one gap covers the text being typed, and a question asked of
--- an application that does not answer holds every key back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_renderer_world")

local TAG = "tooltip_renderer"

--- A near-equality for values that went through a power or a hue.
local function rounded(color)
	local copy = {}
	for key, value in pairs(color) do copy[key] = string.format("%.6f", value) end
	return copy
end

helpers.describe("tooltip renderer surface: the background colour", function()
	local cases = {
		{ name = "a tint keeps its hue at the shared lightness", tint = { red = 1 },
			expected = { red = 0.2405, green = 0.0195, blue = 0.0195, alpha = 0.97 } },
		{ name = "an opaque panel is asked for", tint = { red = 1 }, opaque = true,
			expected = { red = 0.2405, green = 0.0195, blue = 0.0195, alpha = 1 } },
		{ name = "no tint", expected = { white = 0.25, alpha = 0.9 } },
		{ name = "colours off", tint = { red = 1 }, off = true, expected = { white = 0.25, alpha = 0.9 } },
		{ name = "colours off on an opaque panel", tint = { red = 1 }, off = true, opaque = true,
			expected = { white = 0.25, alpha = 1 } },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			World.run(nil, function(renderer, world)
				world.config.settings.colorization_enabled = not case.off
				world.opaque = case.opaque == true
				helpers.assert_eq(rounded(renderer.apply_tint(case.tint)), rounded(case.expected))
			end)
		end)
	end
end)

local CARET = { x = 1, y = 2, h = 3, type = "caret" }
local ELEMENT = { name = "field" }
local SECOND = { x = 4000, y = 0, w = 900, h = 700 }

local function window(frame, screen)
	return { frame = type(frame) == "function" and frame or function() return frame end, screen = screen }
end

local function on_second() return { frame = function() return SECOND end } end
local FRAME = { x = 100, y = 200, w = 60, h = 500 }
local FROM_WINDOW = { x = 130, y = 660, h = 0, type = "window" }

local cases = {
	{ name = "a caret on the focused window's screen", anchor = CARET, element = ELEMENT,
		window = window(FRAME, on_second), expected = CARET, screen = SECOND, asked = true, reads = 1 },
	{ name = "no caret takes the bottom of the window", window = window(FRAME, on_second),
		expected = FROM_WINDOW, screen = SECOND, asked = true, reads = 1 },
	{ name = "a window with no screen method stays on the main screen", window = window(FRAME, "screen"),
		expected = FROM_WINDOW, asked = true, reads = 1 },
	{ name = "a window whose screen raises stays on the main screen",
		window = window(FRAME, function() error("native") end), expected = FROM_WINDOW, asked = true, reads = 1 },
	{ name = "a window with no frame gives no anchor", window = window(nil, on_second), screen = SECOND,
		asked = true, reads = 1 },
	{ name = "a frame that is no table gives no anchor", window = window("frame", on_second), screen = SECOND,
		asked = true, reads = 1 },
	{ name = "a frame that raises gives no anchor", window = window(function() error({ x = 0, y = 0, w = 0, h = 0 }) end,
		on_second), screen = SECOND, asked = true, reads = 1 },
	{ name = "no window", asked = true, reads = 1 },
	{ name = "an application on its cooldown is asked nothing", anchor = CARET, askable = false,
		window = window(FRAME, on_second) },
	{ name = "an unanswered read ends the questions", unanswered = true, window = window(FRAME, on_second),
		asked = true, marked = true },
	{ name = "an unanswered read keeps the anchor already found", anchor = CARET, unanswered = true,
		window = window(FRAME, on_second), expected = CARET, asked = true, marked = true },
}

helpers.describe("tooltip renderer surface: the anchor and its screen", function()
	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			World.run(nil, function(renderer, world)
				world.anchor, world.caret_element, world.window = case.anchor, case.element, case.window
				world.unanswered, world.askable = case.unanswered, case.askable ~= false
				local results = table.pack(renderer.resolve_placement())
				helpers.assert_eq(results, table.pack(case.expected, case.screen or world.main_screen))
				helpers.assert_eq(world.asked, case.asked and { 7, 77 } or nil)
				helpers.assert_eq(world.field, { 7, case.element })
				helpers.assert_eq(world.window_reads or 0, case.reads or 0)
				helpers.assert_eq(world.unanswered_pid, case.marked and 7 or nil)
				helpers.assert_eq(world.debugs, case.marked and { { TAG, "7", 30 } } or {})
				helpers.assert_eq(table.pack(renderer.resolve_anchor()), table.pack(case.expected))
			end)
		end)
	end

	helpers.it("marks nobody when no application is in front", function()
		World.run(nil, function(renderer, world)
			world.pid, world.unanswered = nil, true
			renderer.resolve_placement()
			helpers.assert_nil(world.unanswered_pid)
			helpers.assert_eq(world.debugs, {})
			helpers.assert_eq(world.window_reads, nil)
		end)
	end)

	helpers.it("hands the four configured distances to the shared placement", function()
		World.run(nil, function(renderer)
			local screen = { x = 0, y = 0, w = 1000, h = 800 }
			local size = { w = 50, h = 20 }
			helpers.assert_eq(renderer.compute_position({ type = "caret", x = 100, y = 200, h = 10 }, size, screen),
				{ x = 115, y = 228 })
			helpers.assert_eq(renderer.compute_position({ type = "window", x = 100, y = 200 }, size, screen),
				{ x = 75, y = 209 })
			helpers.assert_eq(renderer.compute_position({ type = "caret", x = 2000, y = -90, h = 10 }, size, screen),
				{ x = 945, y = 5 })
		end)
	end)

	helpers.it("continues the hotstring rows below, above at the bottom, and always on screen", function()
		World.run(nil, function(renderer)
			local screen = { x = 10, y = 20, w = 1000, h = 800 }
			local size = { w = 50, h = 100 }
			for _, case in ipairs({
				{ { x = 300, y = 400, w = 9, h = 30 }, { x = 300, y = 433 } },
				-- 712 + 100 reaches the last line above the margin (815 - 3 = 812).
				{ { x = 300, y = 682, w = 9, h = 30 }, { x = 300, y = 715 } },
				{ { x = 300, y = 683, w = 9, h = 30 }, { x = 300, y = 580 } },
				{ { x = 0, y = 400, w = 9, h = 30 }, { x = 15, y = 433 } },
				{ { x = 990, y = 400, w = 9, h = 30 }, { x = 955, y = 433 } },
				-- Too tall for either side: kept under the top margin.
				{ { x = 300, y = 60, w = 9, h = 700 }, { x = 300, y = 25 } },
				{ { x = 300, y = 900, w = 9, h = 30 }, { x = 300, y = 715 } },
				{ { x = 300, y = -90, w = 9, h = 30 }, { x = 300, y = 25 } },
			}) do
				helpers.assert_eq(renderer.position_below_stack(case[1], size, screen), case[2])
			end
		end)
	end)
end)

helpers.describe("tooltip renderer surface: what VoiceOver is told", function()
	helpers.it("reads a prediction's plain text whatever carries it", function()
		World.run(nil, function(renderer, world)
			local text = world.styled("styled")
			for _, case in ipairs({
				{ { preds = "plain" }, "plain" }, { { preds = text }, "styled" }, { text, "styled" },
				{ {}, nil }, { "plain", nil }, { { preds = {} }, nil }, { { preds = 3 }, nil },
				{ { preds = { getString = function() return 3 end } }, nil },
				{ { preds = { getString = function() error("raised text", 0) end } }, nil },
			}) do
				helpers.assert_eq(renderer.announcement_for_blocks(case[1]), case[2])
			end
			helpers.assert_nil(renderer.announcement_for_blocks(nil))
		end)
	end)

	helpers.it("reads the rows that will be sent, each named and with its trigger", function()
		World.run(nil, function(renderer)
			for _, case in ipairs({
				{ { { text = "one" } }, "one" },
				{ { { text = "one", trigger_label = "*" }, { text = "two", trigger_label = "" } }, "one *; two" },
				{ { { text = "one", trigger_label = 3 } }, "one" },
				{ { { text = "one", dimmed = true }, { text = "two" } }, "two" },
				{ { { text = "" }, { text = 3 }, "row", { text = "two" } }, "two" },
				{ { { text = "one", glyph = "G", glyph_name_key = "cat.name", trigger_label = "*" } }, "<cat.name>, one *" },
				{ { { text = "one", glyph = "", glyph_name_key = "cat.name" } }, "one" },
				{ { { text = "one", glyph = "G" } }, "one" },
				{ { { text = "one", glyph = 3, glyph_name_key = "cat.name" } }, "one" },
				{ {}, nil }, { { { text = "one", dimmed = true } }, nil }, { "rows", nil },
			}) do
				helpers.assert_eq(renderer.announcement_for_stacked(case[1]), case[2])
			end
			helpers.assert_nil(renderer.announcement_for_stacked(nil))
		end)
	end)

	helpers.it("hands a text over only while the switch is on, and answers what VoiceOver answers", function()
		World.run(nil, function(renderer, world)
			for _, answer in ipairs({ true, false }) do
				world.events, world.announced = {}, answer
				helpers.assert_eq(renderer.announce("text"), answer)
				helpers.assert_eq(world.events, { { "announce", "text" } })
			end
			world.events, world.announced = {}, true
			world.config.settings.announcements_enabled = false
			helpers.assert_eq(renderer.announce("text"), false)
			helpers.assert_eq(world.events, {})
		end)
	end)
end)

return true

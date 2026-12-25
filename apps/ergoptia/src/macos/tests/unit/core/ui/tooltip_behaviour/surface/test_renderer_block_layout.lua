--- tests/unit/core/ui/tooltip_behaviour/surface/test_renderer_block_layout.lua

--- ==============================================================================
--- MODULE: Tooltip Renderer Block Layout
--- DESCRIPTION:
--- Proves where M.render() puts each block of the standard tooltip: the text,
--- its shortcut column, the separator, the hint and the information row side by
--- side or one under the other, and the canvas around them.
---
--- WHY:
--- A block drawn a gap too low is clipped by the canvas, and nothing but the
--- numbers says so. Texts are ten points a byte here and as tall as their font,
--- with pads of 100 and 10 and gaps of 3 (lines) and 2 (hint), so every frame
--- below is a sum the reader can redo.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_renderer_world")

local SEP = { white = 1, alpha = 0.09 }

--- A styled text of `size` points.
local function text(world, value, size)
	return world.styled(value, { font = { size = size } })
end

--- What one element shows, read as plain data; only the action when skipped.
local function element(world, index)
	local drawn = world.canvases[1][index]
	if drawn.action == "skip" then return "skip" end
	return { text = World.plain(world, drawn.text), frame = drawn.frame, action = drawn.action }
end

--- The recorded events after the last render, without the measuring ones.
local function render(world, blocks, state)
	world.events, world.canvases[1].measured = {}, {}
	return world.renderer.render(blocks, state or {}, function() world.note("started") end)
end

helpers.describe("tooltip renderer layout: the text alone", function()
	helpers.it("draws one text, places the canvas, speaks it, then starts the watchers", function()
		World.run(nil, function(_, world)
			world.anchor = { type = "caret", x = 500, y = 600, h = 20 }
			world.announced = true
			local styled = text(world, "hello", 14)
			helpers.assert_eq(render(world, { preds = styled }), true)
			local canvas = world.canvases[1]
			-- 50 wide between two pads of 100; 10 + 14 + 10 high.
			helpers.assert_eq(canvas.frames[2], { x = 515, y = 638, w = 250, h = 34 })
			helpers.assert_eq(canvas[2].frame, { x = 0, y = 0, w = 250, h = 34 })
			helpers.assert_true(rawequal(canvas[3].text, styled))
			helpers.assert_eq(canvas[3].frame, { x = 100, y = 10, w = 50, h = 14 })
			helpers.assert_eq({ element(world, 4), element(world, 5), element(world, 6), element(world, 8) },
				{ "skip", "skip", "skip", "skip" })
			helpers.assert_eq(canvas.measured, { { 3, "hello" } })
			helpers.assert_eq(world.events, {
				"standard frame", "standard show",
				{ "placed", "standard", { w = 250, h = 34 }, world.main_screen, false },
				{ "announce", "hello" }, "started",
			})
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("draws a bare styled text as the predictions block", function()
		World.run(nil, function(_, world)
			local styled = text(world, "hello", 14)
			helpers.assert_eq(render(world, styled), true)
			helpers.assert_true(rawequal(world.canvases[1][3].text, styled))
			helpers.assert_eq(world.canvases[1].frames[2].w, 250)
			helpers.assert_eq(world.canvases[1].measured, { { 3, "hello" } })
			helpers.assert_eq(world.events[4], { "announce", "hello" })
		end)
	end)

	helpers.it("needs no watcher callback, and takes a function only", function()
		World.run(nil, function(renderer)
			helpers.assert_eq(renderer.render({ preds = "text" }, {}), true)
			helpers.assert_eq(renderer.render({ preds = "text" }, {}, "start"), true)
		end)
	end)

	helpers.it("paints the background in the state's colour", function()
		World.run(nil, function(renderer, world)
			render(world, { preds = "text" }, { bg_color = { red = 1 } })
			helpers.assert_eq(world.canvases[1][1].fillColor, renderer.apply_tint({ red = 1 }))
			render(world, { preds = "text" })
			helpers.assert_eq(world.canvases[1][1].fillColor, { white = 0.25, alpha = 0.9 })
		end)
	end)

	helpers.it("keeps a fixed width whatever the text needs", function()
		World.run(nil, function(_, world)
			render(world, { preds = "hello" }, { fixed_width = 400 })
			helpers.assert_eq(world.canvases[1].frames[2].w, 600)
			helpers.assert_eq(world.canvases[1][3].frame, { x = 100, y = 10, w = 400, h = 12 })
		end)
	end)

	helpers.it("limits the lines, and hangs the shortcut column from the whole width", function()
		World.run(nil, function(_, world)
			local labels = text(world, "alt 1", 11)
			render(world, { preds = "hello", line_limit = 30, labels_st = labels }, { fixed_width = 400 })
			helpers.assert_eq(world.canvases[1][3].frame.w, 30)
			helpers.assert_eq(element(world, 8), { action = "fill", text = World.plain(world, labels),
				frame = { x = 100, y = 10, w = 400, h = 12 } })
			render(world, { preds = "hello" }, { fixed_width = 400 })
			helpers.assert_eq(element(world, 8), "skip")
		end)
	end)
end)

helpers.describe("tooltip renderer layout: the footer", function()
	helpers.it("draws a hint alone under the separator", function()
		World.run(nil, function(_, world)
			render(world, { preds = "hello", hint_st = text(world, "hint", 11) })
			-- 10 + 12 + 3 = 25 is the separator; 28 the hint; 28 + 11 + 10 the end.
			helpers.assert_eq({ world.canvases[1][4].action, world.canvases[1][4].fillColor, world.canvases[1][4].frame },
				{ "fill", SEP, { x = 0, y = 25, w = 250, h = 1 } })
			helpers.assert_eq(element(world, 5).frame, { x = 0, y = 28, w = 250, h = 11 })
			helpers.assert_eq(element(world, 5).text[1].text, "hint")
			helpers.assert_eq(element(world, 5).action, "fill")
			helpers.assert_eq(element(world, 6), "skip")
			helpers.assert_eq(world.canvases[1].frames[2].h, 49)
			helpers.assert_eq(world.canvases[1].measured, { { 3, "hello" }, { 3, "hint" } })
		end)
	end)

	helpers.it("draws an information row alone under the separator", function()
		World.run(nil, function(_, world)
			render(world, { preds = "hello", info_st = text(world, "info", 9) })
			helpers.assert_eq(world.canvases[1][4].frame, { x = 0, y = 25, w = 250, h = 1 })
			helpers.assert_eq(element(world, 5), "skip")
			helpers.assert_eq(element(world, 6).frame, { x = 0, y = 28, w = 250, h = 9 })
			helpers.assert_eq(element(world, 6).text[1].text, "info")
			helpers.assert_eq(element(world, 6).action, "fill")
			helpers.assert_eq(world.canvases[1].frames[2].h, 47)
			helpers.assert_eq(world.canvases[1].measured, { { 3, "hello" }, { 3, "info" } })
		end)
	end)

	-- "hint" + " | " + "info" is 11 bytes, so 110 points.
	helpers.it("joins the hint and the information on one centred row while they fit", function()
		World.run(nil, function(_, world)
			render(world, { preds = "hello", hint_st = text(world, "hint", 11), info_st = text(world, "info", 9) },
				{ fixed_width = 110 })
			local joined = element(world, 5)
			helpers.assert_eq(joined.frame, { x = 0, y = 28, w = 310, h = 11 })
			helpers.assert_eq(joined.text.style, { { paragraphStyle = { alignment = "center" } }, 1, 11 })
			joined.text.style = nil
			helpers.assert_eq(joined.text, {
				{ text = "" }, { text = "hint", attributes = { font = { size = 11 } } },
				{ text = " | ", attributes = { font = { name = "Main", size = 11 }, color = SEP } },
				{ text = "info", attributes = { font = { size = 9 } } },
			})
			helpers.assert_eq(joined.action, "fill")
			helpers.assert_eq(element(world, 6), "skip")
			helpers.assert_eq(world.canvases[1].frames[2], { x = 1845, y = 2942, w = 310, h = 49 })
			helpers.assert_eq(world.canvases[1].measured,
				{ { 3, "hello" }, { 3, "hint" }, { 3, "info" }, { 3, "hint | info" } })
		end)
	end)

	helpers.it("puts the information under the hint one point before they fit", function()
		World.run(nil, function(_, world)
			render(world, { preds = "hello", hint_st = text(world, "hint", 11), info_st = text(world, "info", 9) },
				{ fixed_width = 109 })
			helpers.assert_eq(element(world, 5).frame, { x = 0, y = 28, w = 309, h = 11 })
			helpers.assert_eq(element(world, 5).text[1].text, "hint")
			-- 28 + 11 + the hint gap of 2.
			helpers.assert_eq(element(world, 6).frame, { x = 0, y = 41, w = 309, h = 9 })
			helpers.assert_eq(world.canvases[1].frames[2].h, 60)
		end)
	end)

	helpers.it("separates the joined row with the blocks' own divider when they bring one", function()
		World.run(nil, function(_, world)
			render(world, { preds = "hello", SP = "__", hint_st = text(world, "hint", 11), info_st = text(world, "info", 9) },
				{ fixed_width = 900 })
			helpers.assert_eq(element(world, 5).text[3].text, "__|__")
		end)
	end)
end)

helpers.describe("tooltip renderer layout: the footer (2)", function()
	helpers.it("skips a footer the previous tooltip had", function()
		World.run(nil, function(_, world)
			render(world, { preds = "hello", hint_st = text(world, "hint", 11), info_st = text(world, "info", 9) })
			render(world, { preds = "hello" })
			helpers.assert_eq({ element(world, 4), element(world, 5), element(world, 6) }, { "skip", "skip", "skip" })
		end)
	end)
end)

helpers.describe("tooltip renderer layout: under the hotstring rows", function()
	local ROWS = { x = 300, y = 400, w = 90, h = 30 }

	local cases = {
		{ name = "the rows are shown", enabled = true, showing = true, below = true },
		{ name = "the setting was never set", showing = true, below = false },
		{ name = "the setting is off", enabled = false, showing = true, below = false },
		{ name = "a truthy setting that is no boolean", enabled = 1, showing = true, below = false },
		{ name = "the rows are hidden", enabled = true, showing = false, below = false },
		{ name = "the rows were never drawn", enabled = true, below = false },
		{ name = "the rows have no frame", enabled = true, showing = true, frame = "frame", below = false },
		{ name = "the rows' frame raises", enabled = true, showing = true, raises = true, below = false },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			World.run(nil, function(renderer, world)
				world.anchor = { type = "caret", x = 500, y = 600, h = 20 }
				if case.enabled ~= nil then renderer.set_stack_below_hotstring(case.enabled) end
				if case.showing ~= nil then
					renderer.stacked_canvas = {
						isShowing = function() return case.showing end,
						frame = function()
							-- A raised frame must not be read as an answered one.
							if case.raises then error(ROWS, 0) end
							return case.frame or ROWS
						end,
					}
				end
				helpers.assert_eq(render(world, { preds = "hello" }), true)
				local placed = world.canvases[1].frames[2]
				helpers.assert_eq({ placed.x, placed.y }, case.below and { 300, 433 } or { 515, 638 })
				helpers.assert_eq(world.events[3],
					{ "placed", "standard", { w = 250, h = 32 }, world.main_screen, case.below })
			end)
		end)
	end
end)

helpers.describe("tooltip renderer layout: a failed drawing", function()
	helpers.it("refuses a content that is no block, before touching the canvas", function()
		World.run(nil, function(renderer, world)
			for _, blocks in ipairs({ "text", 3, false }) do
				world.errors, world.events = {}, {}
				helpers.assert_eq(renderer.render(blocks, {}), false)
				helpers.assert_eq(#world.errors, 1)
				helpers.assert_eq(world.events, {})
			end
			helpers.assert_eq(renderer.render(nil, {}), false)
		end)
	end)

	helpers.it("hides the canvas and reports a drawing that raises", function()
		World.run(nil, function(_, world)
			helpers.assert_eq(render(world, { preds = "hello" }, nil), true)
			world.canvases[1].minimumTextSize = function() error("no layout") end
			helpers.assert_eq(render(world, { preds = "hello" }), false)
			helpers.assert_eq(world.canvases[1].showing, false)
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_contains(world.errors[1][2], "no layout")
			helpers.assert_eq(world.events, { "forget", { "removed", "standard" }, "standard hide" })
		end)
	end)

	helpers.it("hides a canvas whose watchers could not start", function()
		World.run(nil, function(renderer, world)
			helpers.assert_eq(renderer.render({ preds = "hello" }, {}, function() error("no watcher") end), false)
			helpers.assert_eq(world.canvases[1].showing, false)
			helpers.assert_eq(#world.errors, 1)
		end)
	end)

	helpers.it("hides a canvas that would not show", function()
		World.run(nil, function(_, world)
			world.canvases[1].show = function(canvas) canvas.showing = true; return nil end
			helpers.assert_eq(render(world, { preds = "hello" }), false)
			helpers.assert_eq(world.canvases[1].showing, false)
		end)
	end)
end)

return true
